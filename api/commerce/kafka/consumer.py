"""One consumer group per service (apparule-<service>). It subscribes to the topics its
events travel on and routes each message on the envelope's type. Offsets are
committed after the handler finishes, so a crash mid-message redelivers it
(at-least-once); every handler is idempotent by key (system-design.md §9.2).
A handler that keeps failing is retried with backoff, answered with a failed
result where the event is a request, and committed: the lanes are shared, so
a stuck partition would stall every product on them (shared-messaging.md
rule 10)."""

import asyncio
import contextlib
import json
import logging
import time
from collections.abc import Awaitable, Callable

from aiokafka import AIOKafkaConsumer, TopicPartition

from app.config import Settings
from contract import Contract, ContractError
from kafka import envelope
from kafka.client import connection_kwargs
from kafka.topics import TOPIC_FOR
from storage import ObjectStore

log = logging.getLogger(__name__)

# What Dispatcher.handle did with a message, for the Pub/Sub push route (the Kafka consumer commits after any of them).
DONE = "done"  # handled, or its failure recorded
INVALID = "invalid"  # off-contract: can never succeed; push keeps it on the dead-letter hold
UNRECORDED = "unrecorded"  # failed and nothing was recorded: push answers 503 so Pub/Sub redelivers, then dead-letters it

# A handler gets the payload and the request_id its results must carry.
Handler = Callable[[dict, str | None], Awaitable[None]]
# Called with (event, data, request_id) once a handler has kept failing.
# Answers a message whose handler kept failing; returns False when it had nothing to record (then the message is UNRECORDED).
FailureHandler = Callable[[str, dict, str | None], Awaitable[bool | None]]

ATTEMPTS = 3
BACKOFF_SECONDS = 1.0
# drain waits this long for a record before it looks at the lag again.
IDLE_SECONDS = 1.0
# drain fetches up to this many records at once: the lanes are shared, so most of a backlog is other products' records, skipped and
# committed together instead of one broker round trip each.
DRAIN_BATCH = 500


def _decode(value: bytes) -> object:
    """JSON, or None for anything else on the shared lanes."""
    try:
        return json.loads(value.decode())
    except (UnicodeDecodeError, ValueError):
        return None


class Passes:
    """Runs `work(deadline)` for callers so that each caller is answered by a pass that began after it arrived, and callers that
    arrive while one pass runs share the one after it: any number of simultaneous callers cost at most two passes. A caller always
    waits for its pass to end, so nothing runs after its response (S-14); the pass keeps the earliest deadline of its callers."""

    def __init__(self, work: Callable[[float], Awaitable[bool]]):
        self._work = work
        self._waiting: asyncio.Future | None = None  # the pass that has not started yet
        self._deadlines: list[float] = []  # of the callers waiting for it
        self._runner: asyncio.Task | None = None

    async def run(self, budget: float) -> bool:
        deadline = time.monotonic() + budget
        if self._waiting is None:
            self._waiting = asyncio.get_running_loop().create_future()
            self._deadlines = []
        waiting = self._waiting
        self._deadlines.append(deadline)
        if self._runner is None:
            self._runner = asyncio.create_task(self._loop())
        return await asyncio.shield(waiting)

    async def _loop(self) -> None:
        try:
            while self._waiting is not None:
                done, deadlines = self._waiting, self._deadlines
                self._waiting, self._deadlines = None, []  # a caller from now on needs the pass after this one
                try:
                    result = await self._work(min(deadlines))
                except Exception as exc:
                    if not done.cancelled():
                        done.set_exception(exc)
                    done.exception()  # read: nobody may be waiting any more
                    continue
                if not done.cancelled():
                    done.set_result(result)
        finally:
            self._runner = None


class Dispatcher:
    """Routes one record to its handler; never raises, so the consumer
    always commits and moves on."""

    def __init__(
        self,
        handlers: dict[str, Handler],
        contract: Contract,
        store: ObjectStore,
        on_failure: FailureHandler | None = None,
        attempts: int = ATTEMPTS,
        backoff: float = BACKOFF_SECONDS,
    ):
        self.handlers = handlers
        self._contract = contract
        self._store = store
        self._on_failure = on_failure
        self._attempts = attempts
        self._backoff = backoff

    def handles(self, value: object) -> bool:
        """Whether a record is one of this pool's events, read before any validation."""
        return envelope.event_of(value) in self.handlers

    async def handle(self, topic: str, value: object) -> str:
        event = envelope.event_of(value)
        if event not in self.handlers:
            # The lanes are shared: another product's event, or one another
            # pool handles. Skip it without a word.
            return DONE
        request_id = value.get("request_id") if isinstance(value, dict) else None
        data: dict | None = None
        error: Exception | None = None
        for attempt in range(1, self._attempts + 1):
            try:
                event, data, request_id = await envelope.unwrap(topic, value, self._contract, self._store)
            except (ContractError, ValueError, KeyError) as exc:
                # Can never succeed. Never log the payload (never-log list): the error type and
                # the schema path only, no traceback and no value. On Pub/Sub it is kept on the hold.
                log.warning(
                    "dropping invalid message", extra={"topic": topic, "request_id": request_id, "error": type(exc).__name__, "schema_path": getattr(exc, "schema_path", None)}
                )
                return INVALID
            except Exception as exc:  # storage: worth another try
                error = exc
            else:
                try:
                    await self.handlers[event](data, request_id)
                    return DONE
                except Exception as exc:
                    error = exc
            if attempt < self._attempts:
                log.warning("handler failed; retrying", extra={"topic": topic, "event": event, "request_id": request_id, "attempt": attempt, "error": type(error).__name__})
                await asyncio.sleep(self._backoff * 2 ** (attempt - 1))
        log.error("handler kept failing; recorded and skipped", exc_info=error, extra={"topic": topic, "event": event, "request_id": request_id, "attempts": self._attempts})
        if self._on_failure is None or data is None:
            # Nothing can be recorded (no recorder, or the claim check never loaded): on Pub/Sub it must come again.
            return UNRECORDED
        try:
            recorded = await self._on_failure(event, data, request_id)
        except Exception:
            log.exception("recording the failure failed", extra={"event": event, "request_id": request_id})
            return UNRECORDED
        return UNRECORDED if recorded is False else DONE


class Consumer:
    """`handlers` maps each event this pool handles to its handler;
    `on_failure` answers a request whose handler kept failing.

    Where CPU is always allocated (compose, Helm) `background` runs a loop
    that consumes between requests. On request-based CPU (S-14) nothing runs
    between requests: drain() consumes inside the settle request instead."""

    def __init__(
        self,
        group: str,
        handlers: dict[str, Handler],
        settings: Settings,
        contract: Contract,
        store: ObjectStore,
        on_failure: FailureHandler | None = None,
        background: bool = True,
    ):
        self.group = group
        self._dispatcher = Dispatcher(handlers, contract, store, on_failure)
        self._topics = sorted({TOPIC_FOR[event] for event in handlers})
        self._consumer = AIOKafkaConsumer(
            *self._topics,
            group_id=settings.kafka_group,
            enable_auto_commit=False,
            auto_offset_reset="earliest",
            value_deserializer=_decode,
            **connection_kwargs(settings),
        )
        self._background = background
        self._passes = Passes(self._pass)
        self._task: asyncio.Task | None = None
        self.running = False

    async def start(self) -> None:
        await self._consumer.start()
        if self._background:
            self._task = asyncio.create_task(self._run(), name=f"consumer-{self.group}")
        self.running = True
        log.info("consumer started", extra={"group": self.group, "topics": self._topics})

    async def stop(self) -> None:
        self.running = False
        if self._task:
            self._task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._task
        await self._consumer.stop()

    async def caught_up(self) -> bool:
        """Whether the group has committed every message now on its topics,
        across all partitions and whichever instance holds them. Every broker is
        one round trip away across regions, so the end offsets and each partition's
        committed offset are asked together, not one after the other; the first
        offsets are asked only for a partition that has no commit yet."""
        partitions = []
        for topic in self._topics:
            ids = self._consumer.partitions_for_topic(topic)
            if not ids:
                return False  # metadata not fetched yet: still joining
            partitions += [TopicPartition(topic, p) for p in ids]
        ends, *committed = await asyncio.gather(self._consumer.end_offsets(partitions), *(self._consumer.committed(tp) for tp in partitions))
        firsts: dict[TopicPartition, int] = {}
        if any(c is None for c in committed):
            firsts = await self._consumer.beginning_offsets([tp for tp, c in zip(partitions, committed, strict=True) if c is None])
        for tp, c in zip(partitions, committed, strict=True):
            if c is None:
                c = firsts[tp]  # never committed: the group starts at the first offset
            if c < ends[tp]:
                return False
        return True

    async def _is_caught_up(self) -> bool:
        try:
            return await self.caught_up()
        except Exception as exc:
            log.warning("lag check failed", extra={"group": self.group, "error": type(exc).__name__})
            return False

    async def wait_caught_up(self, budget: float) -> bool:
        """Polls caught_up until it holds or budget seconds pass."""
        deadline = time.monotonic() + budget
        while True:
            if await self._is_caught_up():
                return True
            if time.monotonic() >= deadline:
                return False
            await asyncio.sleep(0.25)

    async def drain(self, budget: float) -> bool:
        """Handles what is waiting, inside the caller's request, until the
        group has committed everything or budget seconds pass; answers
        whether it caught up. While the background loop consumes, only
        waits for it.

        Callers that arrive together share one pass (see _Passes): a write on staging
        calls settle once, ten writes at once called it ten times, and each pass is
        a lag check and a fetch away from the broker, so the last of them waited ten
        passes. A caller needs a pass that starts after it arrived, so its own
        records are on the lanes when the pass looks; it gets the next one, shared
        with every caller that arrives before that pass starts."""
        if self._task is not None:
            return await self.wait_caught_up(budget)
        return await self._passes.run(budget)

    async def _pass(self, deadline: float) -> bool:
        """One pass: handles what is waiting until the group has caught up or the deadline."""
        while True:
            if await self._is_caught_up():
                return True
            left = deadline - time.monotonic()
            if left <= 0:
                return False
            batches = await self._consumer.getmany(timeout_ms=int(min(left, IDLE_SECONDS) * 1000), max_records=DRAIN_BATCH)
            fetched = list(batches.items())
            for i, (tp, records) in enumerate(fetched):
                if not await self._drain_batch(tp, records, deadline):
                    for later, rest in fetched[i + 1 :]:
                        if rest:
                            self._consumer.seek(later, rest[0].offset)  # fetched, not handled: the next drain reads them again
                    return False

    async def _drain_batch(self, tp: TopicPartition, records: list, deadline: float) -> bool:
        """Handles one partition's fetched records in order, committing after each of this pool's events (at-least-once) and once
        for a run of other products' records. Past the deadline it handles no more of its own: it seeks back to the first one left,
        so the next drain fetches it again, and answers False."""
        skipped_to: int | None = None
        for record in records:
            if not self._dispatcher.handles(record.value):
                skipped_to = record.offset + 1
                continue
            if time.monotonic() >= deadline:
                self._consumer.seek(tp, record.offset)
                await self._commit(tp, skipped_to)
                return False
            await self._dispatcher.handle(record.topic, record.value)
            await self._commit(tp, record.offset + 1)
            skipped_to = None
        await self._commit(tp, skipped_to)
        return True

    async def _commit(self, tp: TopicPartition, offset: int | None) -> None:
        if offset is None:
            return
        try:
            await self._consumer.commit({tp: offset})
        except Exception:
            log.warning("commit failed; the message may be redelivered", extra={"topic": tp.topic, "offset": offset - 1})

    async def _run(self) -> None:
        # Runs until stop(): no message or broker error ends it.
        while True:
            try:
                async for record in self._consumer:
                    await self._dispatcher.handle(record.topic, record.value)
                    try:
                        await self._consumer.commit()
                    except Exception:
                        log.warning("commit failed; the message may be redelivered", extra={"topic": record.topic, "offset": record.offset})
                return
            except Exception:
                log.exception("consumer error; resuming", extra={"group": self.group})
                await asyncio.sleep(BACKOFF_SECONDS)
