"""api/media: transcoding (system-design.md §4). No public ingress: HTTP
serves /health, /ready, POST /internal/settle (common), POST /internal/pubsub and, with TRANSCODER=gcp, the Transcoder's Pub/Sub push
/internal/transcoder/events;
in cloud it scales to zero (R75): common settles it after publishing a request and the consumer drains inside that call. The work arrives over Kafka on the shared
bus's `cuelabs.requests` lane (consumer group `apparule-media`); with BUS_DRIVER=pubsub (GCP) there is no consumer, no drain and no
wake of common: a Pub/Sub push subscription posts each request to /internal/pubsub and results publish to apparule-results. It keeps no
store: a job carries a pointer to the uploaded clip, and the answer
(`apparule.media.transcode_result`) carries a pointer to the ladder. Live
frames are sampled for the live provider (POST /internal/live/sample)."""

import logging
import time
from contextlib import asynccontextmanager

from fastapi import FastAPI

import settle
from app import push
from app.config import get_settings
from contract import Contract
from health import router as health_router
from kafka import topics
from kafka.consumer import Consumer, Dispatcher
from kafka.producer import Producer
from kafka.startup import BUDGET_SECONDS, BrokerGate, connect_all
from live.endpoint import Sampling
from live.endpoint import router as live_router
from live.gate import GateClient
from live.grab import FrameGrabber
from storage import from_settings
from telemetry import FlushBeforeResponseEnd
from telemetry import configure as configure_logging
from transcode import Worker
from transcode.events import oidc_verifier
from transcode.events import router as events_router
from transcode.gcp import GcpTranscoder, GcsBlobs, RestTranscoderApi
from wake import CommonWaker

log = logging.getLogger("media")

# What a cold start handles before it opens its port: the requests waiting for it.
START_DRAIN_SECONDS = 20.0


class SettlingProducer:
    """Publishes, then settles api/common so it reads the result while the app still waits (R75)."""

    def __init__(self, producer: Producer, waker: CommonWaker):
        self._producer, self._waker = producer, waker

    async def send(self, event: str, key: str, data: dict, request_id: str | None = None) -> None:
        await self._producer.send(event, key, data, request_id)
        await self._waker.settle(event)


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
    configure_logging(settings.log_level, "apparule-api-media")
    contract = Contract(settings.contract_dir)
    store = from_settings(settings)
    pubsub = settings.bus_driver == "pubsub"
    if pubsub:
        from kafka.pubsub import PubSubProducer  # keeps the Pub/Sub client out of Kafka runs

        producer = PubSubProducer(settings, contract, store)
        results = producer  # common reads results by push: nothing to settle
    else:
        producer = Producer(settings, contract, store)
        results = SettlingProducer(producer, CommonWaker(settings.wake_common_url, settings.on_cloud_run))
    gcp = None
    if settings.transcoder == "gcp":
        gcp = GcpTranscoder(settings, RestTranscoderApi(settings.transcoder_project, settings.transcoder_location), GcsBlobs(), store, results)
        app.state.gcp = gcp
        app.state.verify_push = oidc_verifier(settings.internal_audience, [settings.transcoder_push_account])
    worker = Worker(settings, store, results, gcp=gcp)
    log.info("starting", extra={"transcoder": settings.transcoder, "top_rung": settings.top_rung, "reel_max_seconds": settings.reel_max_seconds})

    if pubsub:
        # No consumer and nothing to drain: Pub/Sub pushes each request to /internal/pubsub; /internal/settle stays as a route.
        async def run_settle(budget: float) -> dict:
            return {"caught_up": True}

        consumer = None
        if not settings.internal_audience or not settings.pubsub_push_invoker_list:
            log.error("INTERNAL_AUDIENCE and PUBSUB_PUSH_INVOKERS must be set: every push will be refused")
        dispatcher = Dispatcher({topics.TRANSCODE_REQUESTED: worker.on_request}, contract, store, worker.on_failure)
        app.include_router(push.router([dispatcher], settings.internal_audience, settings.pubsub_push_invoker_list, hold=getattr(producer, "hold", None)))
    else:
        consumer = Consumer("media", {topics.TRANSCODE_REQUESTED: worker.on_request}, settings, contract, store, worker.on_failure, background=not settings.on_cloud_run)

        async def run_settle(budget: float) -> dict:
            return {"caught_up": await consumer.drain(budget)}

    app.include_router(settle.router(run_settle, settings.internal_audience, settings.invokers))
    # The live provider asks for one window of frame sampling at a time (live/endpoint.py).
    sampling = Sampling(
        store=store,
        prefix=settings.storage_prefix,
        gate=GateClient(settings.moderation_url, settings.on_cloud_run, contract),
        grabber_for=lambda manifest: FrameGrabber(manifest, settings.ffmpeg).grab,
        frame_seconds=settings.live_frame_seconds,
        silence_seconds=settings.live_gate_silence_seconds,
        default_window=settings.live_sample_window_seconds,
    )
    app.include_router(live_router(sampling, settings.internal_audience, settings.invokers))
    if pubsub:
        await producer.start()
        app.state.ready = lambda: True
        restore_connects = None
    else:
        # A powered-off or slow-to-answer broker (the free Aiven plan sleeps) holds the start instead of failing it.
        gate = BrokerGate()
        restore_connects = gate.install()

        async def brokers_ready(until: float) -> bool:
            return await gate.wait_for_brokers(settings.kafka_broker_list, until)

    try:
        if consumer is not None:
            deadline = time.monotonic() + BUDGET_SECONDS
            await connect_all([("producer", producer.start), ("consumer", consumer.start)], deadline, ready=brokers_ready)
            app.state.consumers = [consumer]
            if settings.on_cloud_run:
                # A cold start has CPU until the port opens; the settle that started it may already have been given up by common.
                started = time.monotonic()
                caught_up = await consumer.drain(START_DRAIN_SECONDS)
                log.info("drained at start", extra={"step": "settle", "caught_up": caught_up, "ms": round((time.monotonic() - started) * 1000)})
        try:
            yield
        finally:
            if consumer is not None:
                await consumer.stop()
            await producer.stop()
    finally:
        if restore_connects is not None:
            restore_connects()


app = FastAPI(title="apparule-api-media", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
# On request-based CPU a span written after the response waits for the next request: send them before the last byte.
app.include_router(health_router)
app.include_router(events_router)

# What uvicorn serves: the app inside the wrapper that ships the request's spans before its last byte (request-based CPU).
asgi = FlushBeforeResponseEnd(app)
