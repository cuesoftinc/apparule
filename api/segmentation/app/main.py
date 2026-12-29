"""api/segmentation: pose QC and measurements (system-design.md §4).

No public ingress. HTTP serves /health, /ready, POST /internal/settle and POST /internal/pubsub. BUS_DRIVER picks how the work
arrives: Kafka (default; compose, Helm, self-host) or Pub/Sub push (GCP: no consumer, no drain, no broker, no settle of common;
every push is handled inside its request, on one path for capture.ready and body.mesh_requested). Over Kafka the work arrives
as capture.ready and leaves as capture.measured; a body build arrives as
body.mesh_requested and leaves as body.mesh_result. In cloud the service
scales to zero on request-based CPU (S-14): common settles it after publishing
for it and at the end of every captures pass, and it handles what is waiting
inside POST /internal/settle (shared-messaging.md, "Scale to zero") and, on a
cold start, before it opens its port; after each result it settles common in
turn (WAKE_COMMON_URL, wake.py).
"""

import asyncio
import logging
import time
from contextlib import asynccontextmanager

from fastapi import FastAPI

import settle
from anny_fit.mesh import BodyMesher
from app import push
from app.config import QC, get_settings
from body_build import BodyBuilds
from contract import Contract
from estimators import build_pipeline
from health import router as health_router
from kafka import topics
from kafka.consumer import Consumer, Dispatcher
from kafka.producer import Producer
from kafka.startup import BUDGET_SECONDS, BrokerGate, connect_with_retry
from pose.detector import PoseAnalyzer
from storage import from_settings
from telemetry import FlushBeforeResponseEnd
from telemetry import configure as configure_logging
from wake import CommonWaker

log = logging.getLogger("segmentation")

# What a cold start handles before it opens its port: the captures waiting for it, a few fits at 1 vCPU, inside the start-up probe's 600 s.
START_DRAIN_SECONDS = 60.0
# A body build is fitted for minutes inside one handler: the body consumer may go this long between polls.
BODY_POLL_INTERVAL_MS = 15 * 60 * 1000


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Runs the service, then drops the routes it added (push, settle), so a second start never serves the first one's closures."""
    base = len(app.router.routes)
    try:
        async with _serve(app):
            yield
    finally:
        del app.router.routes[base:]


@asynccontextmanager
async def _serve(app: FastAPI):
    settings = get_settings()
    configure_logging(settings.log_level, "apparule-api-segmentation")
    log.info(
        "starting",
        extra={"method": settings.measure_method, "thresholds_version": QC.version, "pose_model": settings.pose_model_path, "segmentation_model": settings.segmentation_model_path},
    )

    contract = Contract(settings.contract_dir)
    store = from_settings(settings)
    pubsub = settings.bus_driver == "pubsub"
    if pubsub:
        from kafka.pubsub import PubSubProducer  # keeps the Pub/Sub client out of Kafka runs

        producer = PubSubProducer(settings, contract, store)
    else:
        producer = Producer(settings, contract, store)
    analyzer = PoseAnalyzer(settings.pose_model_path, settings.segmentation_model_path)
    pipeline = build_pipeline(settings.measure_method, store, analyzer, threads=settings.model_threads, loose_clothes_check=settings.loose_clothes_check)
    # On pubsub common reads results by push: no URL, so settle() never calls it.
    waker = CommonWaker("" if pubsub else settings.wake_common_url, settings.on_cloud_run)
    await asyncio.to_thread(pipeline.warm)  # a missing model or body asset stops the start, not the first capture

    def request_of(msg: dict, request_id: str | None) -> str:
        # The result carries its request's id; older requests had none.
        return request_id or f"{msg['session_id']}:{msg['attempt']}"

    async def on_capture_ready(msg: dict, request_id: str | None) -> None:
        start = time.monotonic()
        log.info("capture received", extra={"step": "capture.ready", "session_id": msg["session_id"], "attempt": msg["attempt"], "template": msg["template"]})
        result = await pipeline.run(msg)
        await producer.send(topics.CAPTURE_MEASURED, msg["session_id"], result, request_of(msg, request_id))
        await waker.settle(topics.CAPTURE_MEASURED)
        log.info(
            "capture measured; result sent",
            extra={
                "step": "capture.measured",
                "session_id": msg["session_id"],
                "status": result["status"],
                "qc_code": result.get("qc", {}).get("code"),
                "qc_pose": result.get("qc", {}).get("pose"),
                "measures": len(result.get("measurements", [])),
                "ms": round((time.monotonic() - start) * 1000),
            },
        )

    async def on_failure(event: str, msg: dict, request_id: str | None) -> None:
        await producer.send(topics.CAPTURE_MEASURED, msg["session_id"], pipeline.failed(msg), request_of(msg, request_id))
        await waker.settle(topics.CAPTURE_MEASURED)
        log.info("capture failed; result sent", extra={"step": "capture.measured", "session_id": msg["session_id"], "status": "failed", "error_code": "pipeline_error"})

    # Body builds run for minutes: their own group and consumer, so a build never holds the capture pool's lane (a capture keeps its capacity).
    bodies = BodyBuilds(BodyMesher(), producer, waker, store, settings.storage_prefix)
    if pubsub:
        # No consumer and nothing to drain: Pub/Sub pushes each message to /internal/pubsub (capture.ready and body.mesh_requested
        # are two subscriptions on the one route), and /internal/settle stays as a route that answers at once.
        async def run_settle(budget: float) -> dict:
            return {"caught_up": True}

        if not settings.internal_audience or not settings.pubsub_push_invoker_list:
            log.error("INTERNAL_AUDIENCE and PUBSUB_PUSH_INVOKERS must be set: every push will be refused")
        dispatchers = [
            Dispatcher({topics.CAPTURE_READY: on_capture_ready}, contract, store, on_failure),
            Dispatcher({topics.BODY_MESH_REQUESTED: bodies.on_requested}, contract, store, bodies.on_failure),
        ]
        app.include_router(push.router(dispatchers, settings.internal_audience, settings.pubsub_push_invoker_list, hold=getattr(producer, "hold", None)))
        app.include_router(settle.router(run_settle, settings.internal_audience, settings.internal_invoker_list))
        await producer.start()
        app.state.ready = lambda: True
        try:
            yield
        finally:
            await producer.stop()
            analyzer.close()
        return

    consumer = Consumer("capture", {topics.CAPTURE_READY: on_capture_ready}, settings, contract, store, on_failure, background=not settings.on_cloud_run)
    body_consumer = Consumer(
        "body",
        {topics.BODY_MESH_REQUESTED: bodies.on_requested},
        settings,
        contract,
        store,
        bodies.on_failure,
        background=not settings.on_cloud_run,
        group_id=f"{settings.kafka_group}-body",
        max_poll_interval_ms=BODY_POLL_INTERVAL_MS,
    )

    async def run_settle(budget: float) -> dict:
        # A build already running in another settle request is not waited for: this one answers for the captures.
        captures, builds = await asyncio.gather(consumer.drain(budget), body_consumer.drain_unless_busy(budget))
        return {"caught_up": captures and builds}

    app.include_router(settle.router(run_settle, settings.internal_audience, settings.internal_invoker_list))

    gate = BrokerGate()
    restore_connects = gate.install()

    async def brokers_ready(until: float) -> bool:
        return await gate.wait_for_brokers(settings.kafka_broker_list, until)

    try:
        deadline = time.monotonic() + BUDGET_SECONDS
        await connect_with_retry("producer", producer.start, deadline, ready=brokers_ready)
        await connect_with_retry("consumer", consumer.start, deadline, ready=brokers_ready)
        await connect_with_retry("body consumer", body_consumer.start, deadline, ready=brokers_ready)
        app.state.consumers = [consumer, body_consumer]
        if settings.on_cloud_run:
            # A cold start has CPU until the port opens; the settle that started it may already have been given up by common.
            started = time.monotonic()
            caught_up = await consumer.drain(START_DRAIN_SECONDS)
            log.info("drained at start", extra={"step": "settle", "caught_up": caught_up, "ms": round((time.monotonic() - started) * 1000)})
        try:
            yield
        finally:
            await body_consumer.stop()
            await consumer.stop()
            await producer.stop()
            analyzer.close()
    finally:
        restore_connects()


app = FastAPI(title="apparule-api-segmentation", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
app.include_router(health_router)

# What uvicorn serves: the app inside the wrapper that ships the request's spans before its last byte (request-based CPU).
asgi = FlushBeforeResponseEnd(app)
