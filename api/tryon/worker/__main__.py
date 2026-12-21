"""`python -m worker`: consumes apparule.tryon.render_requested (always) and garment_requested (with a drape job or a GPU host) and answers their results.

BUS_DRIVER picks the bus: kafka (default) or pubsub (worker/pubsub_io.py: the worker pulls its subscription and publishes results; no broker, no settle or wake of common).

The heavy steps run in Cloud Run jobs (TRYON_DRAPE_JOB, TRYON_BODY_JOB, worker/remote.py); the picture is rendered here and only here. Config: worker/config.py."""

from __future__ import annotations

import asyncio
import logging
import signal
import time
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor

from . import health, logs, processor
from .blobs import open_blobs
from .caller import oidc_authorizer, oidc_checker
from .cloudrun import RunJobs
from .config import Config, ConfigError
from .contract import Contract
from .credits import check_balance
from .dispatcher import Dispatcher
from .envelope import EnvelopeProducer
from .handler import GarmentHandler
from .idle import Activity, keep_awake, leave_when_idle
from .kafka_io import Consumer, KafkaSender
from .remote import FitFront, RemoteBody
from .render_handler import RenderHandler, make_provider
from .startup import BUDGET_SECONDS, BrokerGate, connect_with_retry
from .store import from_config
from .topics import GARMENT_REQUESTED, RENDER_REQUESTED
from .wake import CommonWaker, WakingProducer

log = logging.getLogger("tryon.worker")


def _base(config: Config) -> dict:
    return {"base_clothing_dir": config.base_clothing_dir} if config.base_clothing_dir else {}


def handlers_for(config: Config, store, producer, renders) -> tuple[dict, object | None]:
    """Renders always; garments only with a drape (TRYON_DRAPE_JOB, or DRAPE_HOST for the GPU host); without one the dispatcher dead-letters garment_requested with that reason."""
    handlers = {RENDER_REQUESTED: renders}
    if not (config.drape.garmentcode_dir or config.jobs.drape):
        return handlers, None
    garments = processor.build(config)
    if garments is None:
        return handlers, None
    handlers[GARMENT_REQUESTED] = GarmentHandler(
        store,
        producer,
        garments,
        config.store,
        config.storage_prefix,
        job_timeout=config.job_timeout,
        transient_wait=config.transient_wait,
        cancel_grace=config.cancel_grace,
    )
    return handlers, garments


def settle_with(consumer, loop, activity: Activity, budget: float, poll: float = 0.5):
    """POST /internal/settle: waits up to `budget` seconds for the consumer to join and commit everything waiting, and says whether it did."""

    def settle() -> dict:
        deadline = time.monotonic() + budget
        with activity.holding():
            while True:
                try:
                    if asyncio.run_coroutine_threadsafe(consumer.caught_up(), loop).result(timeout=5):
                        return {"caught_up": True}
                except Exception:  # noqa: BLE001  a bad read is not caught up; the budget still applies
                    pass
                if time.monotonic() >= deadline:
                    return {"caught_up": False}
                time.sleep(poll)

    return settle


async def start_bus(config: Config, sender, consumer, gate: BrokerGate | None = None) -> Callable[[], None]:
    """Starts the producer and the consumer, waiting for the network instead of exiting while a new instance's first packets are dropped; returns the undo of the connect gate."""
    gate = gate or BrokerGate()
    restore = gate.install()

    async def brokers_ready(until: float) -> bool:
        return await gate.wait_for_brokers(config.kafka_broker_list, until)

    try:
        deadline = time.monotonic() + BUDGET_SECONDS
        await connect_with_retry("producer", sender.start, deadline, ready=brokers_ready)
        await connect_with_retry("consumer", consumer.start, deadline, ready=brokers_ready)
    except BaseException:
        restore()
        raise
    return restore


def settle_on_pubsub(consumer):
    """POST /internal/settle on pubsub: nothing to drain; it makes sure the pull loop runs (an old caller's doorbell) and answers caught up."""

    def settle() -> dict:
        consumer.ensure_running()
        return {"caught_up": True}

    return settle


async def run(config: Config) -> None:
    pubsub = config.bus_driver == "pubsub"
    contract = Contract(config.contract_dir)
    store = from_config(config)
    if pubsub:
        from .pubsub_io import PubSubConsumer, PubSubProducer  # keeps the Pub/Sub client out of Kafka runs

        sender = waker = None
        producer = PubSubProducer(config, contract, store)
    else:
        sender = KafkaSender(config)
        waker = CommonWaker(config.wake_common_url, bool(config.k_service))
        producer = WakingProducer(EnvelopeProducer(sender, contract, store, config.storage_prefix, config.dlq_topic), waker)
    blobs, jobs = (None, None)
    if config.jobs.drape or config.jobs.body:
        blobs = open_blobs(config.storage_driver, config.storage_bucket, config.storage_local_dir)
        jobs = RunJobs(config.jobs.project, config.jobs.region)
    person = {"person_body": RemoteBody(blobs, jobs, config.storage_prefix, config.jobs.body, config.jobs.body_timeout)} if config.jobs.body else {}
    provider = make_provider(config)
    renders = RenderHandler(store, producer, provider, config.store, config.storage_prefix, config.render_timeout, cancel_grace=config.cancel_grace, **person, **_base(config))
    handlers, garments = handlers_for(config, store, producer, renders)
    dispatcher = Dispatcher(handlers, contract, store, producer, config.storage_prefix, config.attempts, config.backoff, config.max_data_bytes)
    activity = Activity()
    concurrency = config.jobs.drape_concurrency if config.jobs.drape else 1  # the GPU host over ssh runs one garment at a time
    loop = asyncio.get_running_loop()
    loop.set_default_executor(ThreadPoolExecutor(max_workers=concurrency + 16, thread_name_prefix="tryon"))  # one thread waits on each drape
    consumer = PubSubConsumer(config, dispatcher, activity, concurrency) if pubsub else Consumer(config, dispatcher, activity, concurrency)
    settle = settle_on_pubsub(consumer) if pubsub else settle_with(consumer, loop, activity, config.settle_budget)
    stop = asyncio.Event()
    for sig in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(sig, stop.set)
    doorbell = doorbell_check = None
    if pubsub:

        def doorbell() -> None:
            """A push means work was published: restart the pull loop if it is not running and count the push as activity, so the worker does not leave first."""
            if stop.is_set():  # leaving (idle exit or SIGTERM): 503, so Pub/Sub rings again and a fresh instance pulls
                raise RuntimeError("worker is stopping")
            with activity.holding():
                consumer.ensure_running()

        doorbell_check = oidc_checker(config.jobs.fit_audience, config.pubsub_push_invoker_list)
        if not (config.jobs.fit_audience and config.pubsub_push_invoker_list):
            log.error("TRYON_FIT_AUDIENCE and PUBSUB_PUSH_INVOKERS must be set: every doorbell will be refused")
    fit = FitFront(blobs, jobs, config).fit if config.jobs.body else None
    authorize = oidc_authorizer(config.jobs.fit_audience, config.jobs.fit_callers.split(","))
    server = health.serve(config.port, lambda: consumer.running, fit, authorize, settle, lambda: check_balance(provider), doorbell, doorbell_check)
    if pubsub:
        # No broker to wait for, no keepalive settles to common (results reach it by push) and no wake of it.
        await producer.start()
        await consumer.start()
        restore_connects = lambda: None  # noqa: E731
        log.info("tryon worker started", extra={"bus": "pubsub", "subscription": config.pubsub_subscription_id, "port": config.port})
    else:
        restore_connects = await start_bus(config, sender, consumer)
        log.info("tryon worker started", extra={"group": config.kafka_group, "port": config.port})
    leaver = asyncio.create_task(leave_when_idle(activity, config.idle_exit, stop, lagging=consumer.has_lag))
    keeper = None if pubsub else asyncio.create_task(keep_awake(activity, lambda: waker.settle("keepalive"), stop, config.keepalive if config.idle_exit > 0 else 0.0))
    try:
        await stop.wait()
    finally:
        leaver.cancel()
        if keeper is not None:
            keeper.cancel()
        if garments is not None:
            garments.cancel()
        await consumer.stop()
        await (producer if pubsub else sender).stop()
        restore_connects()
        server.shutdown()


def main() -> None:
    try:
        config = Config.from_env()
    except ConfigError as exc:
        raise SystemExit(f"tryon worker: {exc}") from None
    logs.configure(config.log_level, "apparule-api-tryon")
    asyncio.run(run(config))


if __name__ == "__main__":
    main()
