"""The bus: an idempotent acks=all producer and the consumer group `apparule-tryon`. Offsets are committed after the dispatcher returns (at-least-once)."""

from __future__ import annotations

import asyncio
import contextlib
import json
import logging

from aiokafka import AIOKafkaConsumer, AIOKafkaProducer, TopicPartition

from .client import connection_kwargs
from .config import Config
from .dispatcher import Dispatcher
from .idle import Activity, committed_everything, has_lag

log = logging.getLogger("tryon.worker")

RESUME_SECONDS = 1.0


class KafkaSender:
    """Sender for EnvelopeProducer: acks=all and idempotence, so a result is never lost or doubled by a retry inside the client."""

    def __init__(self, config: Config):
        self._producer = AIOKafkaProducer(
            acks="all",
            enable_idempotence=True,
            value_serializer=lambda v: json.dumps(v, separators=(",", ":")).encode(),
            key_serializer=lambda k: k.encode(),
            **connection_kwargs(config),
        )

    async def start(self) -> None:
        await self._producer.start()

    async def stop(self) -> None:
        await self._producer.stop()

    async def send(self, topic: str, key: str, value: dict) -> None:
        await self._producer.send_and_wait(topic, value, key=key)


def _decode(value: bytes) -> object:
    """JSON, or None for anything else on the shared lanes."""
    try:
        return json.loads(value.decode())
    except (UnicodeDecodeError, ValueError):
        return None


class Consumer:
    def __init__(self, config: Config, dispatcher: Dispatcher, activity: Activity | None = None):
        self._dispatcher = dispatcher
        self.activity = activity or Activity()
        self._config = config
        self._consumer = AIOKafkaConsumer(
            config.request_topic,
            group_id=config.kafka_group,
            enable_auto_commit=False,
            auto_offset_reset="earliest",
            max_poll_records=1,
            # A job holds the loop for up to its wall-clock limit; the group must not count that as a dead member.
            max_poll_interval_ms=config.max_poll_interval_ms,
            value_deserializer=_decode,
            **connection_kwargs(config),
        )
        self._task: asyncio.Task | None = None
        self.running = False

    async def start(self) -> None:
        await self._consumer.start()
        self._task = asyncio.create_task(self._run(), name=f"consumer-{self._config.kafka_group}")
        self.running = True
        log.info("consumer started", extra={"group": self._config.kafka_group, "topic": self._config.request_topic})

    async def stop(self) -> None:
        self.running = False
        if self._task:
            self._task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._task
        await self._consumer.stop()

    async def caught_up(self) -> bool:
        return await committed_everything(self._consumer, self.activity)

    async def has_lag(self) -> bool:
        return await has_lag(self._consumer)

    async def _run(self) -> None:
        # Runs until stop(): no message or broker error ends it.
        while True:
            try:
                async for record in self._consumer:
                    with self.activity.working():
                        await self._dispatcher.handle(record.topic, record.value)
                        try:
                            await self._consumer.commit({TopicPartition(record.topic, record.partition): record.offset + 1})
                        except Exception:
                            log.warning("commit failed; the message may be redelivered", extra={"offset": record.offset})
                return
            except asyncio.CancelledError:
                raise
            except Exception:
                log.exception("consumer error; resuming", extra={"group": self._config.kafka_group})
                await asyncio.sleep(RESUME_SECONDS)
