"""api/media: transcoding (system-design.md §4). No public ingress: HTTP
serves /health, /ready and, with TRANSCODER=gcp, the Pub/Sub push /internal/transcoder/events; the work arrives over Kafka on the shared
bus's `cuelabs.requests` lane (consumer group `apparule-media`). It keeps no
store: a job carries a pointer to the uploaded clip, and the answer
(`apparule.media.transcode_result`) carries a pointer to the ladder. Live
channels are not built yet."""

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI

from app.config import get_settings
from contract import Contract
from health import router as health_router
from kafka import topics
from kafka.consumer import Consumer
from kafka.producer import Producer
from storage import from_settings
from telemetry import configure as configure_logging
from transcode import Worker
from transcode.events import oidc_verifier
from transcode.events import router as events_router
from transcode.gcp import GcpTranscoder, GcsBlobs, RestTranscoderApi

log = logging.getLogger("media")


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings = get_settings()
    configure_logging(settings.log_level)
    contract = Contract(settings.contract_dir)
    store = from_settings(settings)
    producer = Producer(settings, contract, store)
    gcp = None
    if settings.transcoder == "gcp":
        gcp = GcpTranscoder(settings, RestTranscoderApi(settings.transcoder_project, settings.transcoder_location), GcsBlobs(), store, producer)
        app.state.gcp = gcp
        app.state.verify_push = oidc_verifier(settings.internal_audience, settings.invokers)
    worker = Worker(settings, store, producer, gcp=gcp)
    log.info("starting", extra={"transcoder": settings.transcoder, "top_rung": settings.top_rung, "reel_max_seconds": settings.reel_max_seconds})

    consumer = Consumer("media", {topics.TRANSCODE_REQUESTED: worker.on_request}, settings, contract, store, worker.on_failure)
    await producer.start()
    await consumer.start()
    app.state.consumers = [consumer]
    try:
        yield
    finally:
        await consumer.stop()
        await producer.stop()


app = FastAPI(title="apparule-api-media", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
app.include_router(health_router)
app.include_router(events_router)
