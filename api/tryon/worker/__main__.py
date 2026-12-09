"""`python -m worker`: consumes apparule.tryon.render_requested (always) and garment_requested (with a drape job or a GPU host) and answers their results.

The heavy steps run in Cloud Run jobs (TRYON_DRAPE_JOB, TRYON_BODY_JOB, worker/remote.py); the picture is rendered here and only here. Config: worker/config.py."""

from __future__ import annotations

import asyncio
import logging
import signal

from . import health, logs, processor
from .blobs import open_blobs
from .caller import oidc_authorizer
from .cloudrun import RunJobs
from .config import Config, ConfigError
from .contract import Contract
from .dispatcher import Dispatcher
from .envelope import EnvelopeProducer
from .handler import GarmentHandler
from .kafka_io import Consumer, KafkaSender
from .remote import FitFront, RemoteBody
from .render_handler import RenderHandler, make_provider
from .store import from_config
from .topics import GARMENT_REQUESTED, RENDER_REQUESTED

log = logging.getLogger("tryon.worker")


def _base(config: Config) -> dict:
    return {"base_clothing_dir": config.base_clothing_dir} if config.base_clothing_dir else {}


def handlers_for(config: Config, store, producer, renders) -> tuple[dict, object | None]:
    """Renders always; garments only with a drape (TRYON_DRAPE_JOB, or GARMENTCODE_DIR for the GPU host); without one garment_requested is skipped."""
    handlers = {RENDER_REQUESTED: renders}
    if not (config.drape.garmentcode_dir or config.jobs.drape):
        return handlers, None
    garments = processor.build(config)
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


async def run(config: Config) -> None:
    contract = Contract(config.contract_dir)
    store = from_config(config)
    sender = KafkaSender(config)
    producer = EnvelopeProducer(sender, contract, store, config.storage_prefix, config.dlq_topic)
    blobs, jobs = (None, None)
    if config.jobs.drape or config.jobs.body:
        blobs = open_blobs(config.storage_driver, config.storage_bucket, config.storage_local_dir)
        jobs = RunJobs(config.jobs.project, config.jobs.region)
    person = {"person_body": RemoteBody(blobs, jobs, config.storage_prefix, config.jobs.body, config.jobs.body_timeout)} if config.jobs.body else {}
    renders = RenderHandler(
        store, producer, make_provider(config), config.store, config.storage_prefix, config.render_timeout, cancel_grace=config.cancel_grace, **person, **_base(config)
    )
    handlers, garments = handlers_for(config, store, producer, renders)
    dispatcher = Dispatcher(handlers, contract, store, producer, config.storage_prefix, config.attempts, config.backoff, config.max_data_bytes)
    consumer = Consumer(config, dispatcher)
    fit = FitFront(blobs, jobs, config).fit if config.jobs.body else None
    authorize = oidc_authorizer(config.jobs.fit_audience, config.jobs.fit_callers.split(","))
    server = health.serve(config.port, lambda: consumer.running, fit, authorize)
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(sig, stop.set)
    await sender.start()
    await consumer.start()
    log.info("tryon worker started", extra={"group": config.kafka_group, "port": config.port})
    try:
        await stop.wait()
    finally:
        if garments is not None:
            garments.cancel()
        await consumer.stop()
        await sender.stop()
        server.shutdown()


def main() -> None:
    try:
        config = Config.from_env()
    except ConfigError as exc:
        raise SystemExit(f"tryon worker: {exc}") from None
    logs.configure(config.log_level)
    asyncio.run(run(config))


if __name__ == "__main__":
    main()
