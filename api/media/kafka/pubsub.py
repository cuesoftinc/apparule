"""Pub/Sub publisher for BUS_DRIVER=pubsub: the same validated envelope as the Kafka producer, published to
<PUBSUB_TOPIC_PREFIX>-<lane> (kafka/topics.py).

The message data is the envelope's JSON bytes, unchanged. Attributes carry what a subscription filter or a dashboard needs without
opening the body: `type`, `request_id` (left out when empty), `schema_version` and `product`. The ordering key is the Kafka key, so a
subscription with ordering sees what a partition would have kept in order (one without it ignores the key). The runtime service
account is the identity (ADC); no credential is configured here, and PUBSUB_EMULATOR_HOST, when set, points the client at the emulator.
"""

import asyncio
import contextlib
import json
import logging

from google.cloud import pubsub_v1

from app.config import Settings
from contract import Contract
from kafka import envelope
from kafka.topics import pubsub_topic_id
from storage import ObjectStore

log = logging.getLogger(__name__)

PRODUCT = "apparule"

# Longest a send waits for the publish result. The client retries a failed publish itself; this only bounds a request that is stuck.
PUBLISH_SECONDS = 45.0


class PubSubProducer:
    """Same surface as kafka.producer.Producer. send returns once Pub/Sub has acknowledged the message, so a result is never reported
    sent before it is safe (the handler's retries, the outbox and the owner's re-send cover a failure)."""

    def __init__(self, settings: Settings, contract: Contract, store: ObjectStore, client: pubsub_v1.PublisherClient | None = None):
        self._project = settings.pubsub_project_id
        self._topic_prefix = settings.pubsub_topic_prefix.strip()
        self._storage_prefix = settings.storage_prefix
        self._contract = contract
        self._store = store
        self._client = client

    async def start(self) -> None:
        """Builds the client (no network call is made until the first publish)."""
        if self._client is None:
            self._client = pubsub_v1.PublisherClient(publisher_options=pubsub_v1.types.PublisherOptions(enable_message_ordering=True))
        log.info("pubsub publisher ready", extra={"project": self._project, "topic_prefix": self._topic_prefix})

    async def stop(self) -> None:
        if self._client is not None:
            # Flushes anything still batched; blocks, so off the event loop.
            await asyncio.to_thread(self._client.stop)
            self._client = None

    async def send(self, event: str, key: str, data: dict, request_id: str | None = None) -> None:
        """`key` is the Kafka partition key and becomes the ordering key. `request_id` is the request this result answers."""
        if self._client is None:
            raise RuntimeError("pubsub publisher is not started")
        message = await envelope.wrap(event, data, self._contract, self._store, self._storage_prefix, request_id)
        body = json.dumps(message, separators=(",", ":")).encode()
        attributes = {"type": event, "schema_version": str(message["version"]), "product": PRODUCT}
        if message.get("request_id"):
            attributes["request_id"] = message["request_id"]
        topic = self._client.topic_path(self._project, pubsub_topic_id(self._topic_prefix, event))
        try:
            future = self._client.publish(topic, body, ordering_key=key, **attributes)
            await asyncio.wait_for(asyncio.wrap_future(future), PUBLISH_SECONDS)
        except Exception:
            # A failed ordered publish pauses its key: every later publish with it fails until resumed. The caller retries.
            if key:
                with contextlib.suppress(RuntimeError):
                    self._client.resume_publish(topic, key)
            raise

    async def hold(self, data: bytes, attributes: dict[str, str]) -> str:
        """Keeps a refused push on <prefix>-dead-letter (its hold subscription is never pulled) and returns the held copy's message ID
        once Pub/Sub accepted it (app.push.Hold). No ordering key: a held message is replayed one at a time."""
        if self._client is None:
            raise RuntimeError("pubsub publisher is not started")
        topic = self._client.topic_path(self._project, f"{self._topic_prefix}-dead-letter")
        future = self._client.publish(topic, data, **attributes)
        return await asyncio.wait_for(asyncio.wrap_future(future), PUBLISH_SECONDS)
