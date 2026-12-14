"""Routes one record to its handler and never raises, so the consumer always commits and moves on (the lanes are shared: a stuck partition stalls every product).

An invalid record (schema, unsupported major, wrong lane, a data_ref outside our prefix or too big) is dead-lettered at once. A store or bus fault is retried
with exponential backoff; a record that keeps failing is dead-lettered after `attempts`. A request that dead-letters is also answered `failed` with a fixed
sentence (never the exception's text), so common's row does not stay queued.
A request of ours that this worker has no handler for (a garment with no drape configured) is dead-lettered with that reason, never committed unseen:
its row stays queued and the record waits on the dead-letter topic to be replayed.
"""

from __future__ import annotations

import asyncio
import logging
from collections.abc import Awaitable, Callable, Mapping
from datetime import UTC, datetime
from typing import Protocol

from .contract import Contract
from .envelope import DEFAULT_MAX_DATA_BYTES, InvalidMessage, event_of, open_envelope
from .handler import GAVE_UP
from .ports import ObjectStore, Producer
from .topics import GARMENT_REQUESTED, RENDER_REQUESTED

log = logging.getLogger("tryon.worker")

ATTEMPTS = 3
BACKOFF_SECONDS = 1.0
NOT_VALID = "The request was not valid."
OWN_REQUESTS = frozenset({GARMENT_REQUESTED, RENDER_REQUESTED})
NO_HANDLER = "NoHandler"


class RequestHandler(Protocol):
    result_event: str

    async def handle(self, data: dict, request_id: str | None) -> None: ...

    async def fail(self, data: dict, request_id: str | None, reason: str = ...) -> None: ...

    def invalid_result(self, data: dict, reason: str) -> dict | None: ...


class Dispatcher:
    def __init__(
        self,
        handlers: Mapping[str, RequestHandler],
        contract: Contract,
        store: ObjectStore,
        producer: Producer,
        prefix: str,
        attempts: int = ATTEMPTS,
        backoff: float = BACKOFF_SECONDS,
        max_data_bytes: int = DEFAULT_MAX_DATA_BYTES,
        sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
    ):
        self._handlers = dict(handlers)
        self._contract = contract
        self._store = store
        self._producer = producer
        self._prefix = prefix
        self._attempts = attempts
        self._backoff = backoff
        self._max_data_bytes = max_data_bytes
        self._sleep = sleep

    def handles(self, value: object) -> bool:
        """Whether a record is a request of ours, read before any validation."""
        return event_of(value) in self._handlers

    def concurrent(self, value: object) -> bool:
        """Whether a request of ours may run beside others: its handler says so with `concurrent = True`."""
        return self.handles(value) and bool(getattr(self._handlers[value["type"]], "concurrent", False))  # type: ignore[index]

    async def handle(self, topic: str, value: object) -> None:
        if not self.handles(value):
            if event_of(value) in OWN_REQUESTS:
                await self._unhandled(value)
            return  # another product's record, or an event we only send: skipped without a word
        assert isinstance(value, dict)
        handler = self._handlers[value["type"]]
        request_id = value.get("request_id") if isinstance(value.get("request_id"), str) else None
        data: dict | None = None
        error: Exception | None = None
        for attempt in range(1, self._attempts + 1):
            try:
                data, request_id = await open_envelope(topic, value, self._contract, self._store, self._prefix, self._max_data_bytes)
                await handler.handle(data, request_id)
                return
            except InvalidMessage as exc:
                await self._reject(handler, value, exc, request_id)
                return
            except Exception as exc:  # store or bus: worth another try
                error = exc
            if attempt < self._attempts:
                log.warning("handler failed; retrying", extra={"request_id": request_id, "attempt": attempt, "error": type(error).__name__})
                await self._sleep(self._backoff * 2 ** (attempt - 1))
        log.error("handler kept failing; dead-lettered", extra={"request_id": request_id, "attempts": self._attempts, "error": type(error).__name__})
        await self._dead_letter(value, type(error).__name__, str(self._attempts), self._attempts, data)
        if data is not None:
            await self._answer(lambda: handler.fail(data, request_id, GAVE_UP), request_id)

    async def _unhandled(self, value: dict) -> None:
        event = value["type"]
        request_id = value.get("request_id") if isinstance(value.get("request_id"), str) else None
        # ERROR: the request's row stays queued until someone configures the handler and requeues it (the garment3d.open_age_seconds monitor).
        log.error("no handler for a request of ours; dead-lettered", extra={"request_id": request_id, "event": event})
        await self._dead_letter(value, NO_HANDLER, f"no handler for {event} on this worker", 0, None)

    async def _reject(self, handler: RequestHandler, value: dict, exc: InvalidMessage, request_id: str | None) -> None:
        # Never log the payload: the kind and the schema path only.
        log.warning("dropping invalid message", extra={"request_id": request_id, "kind": exc.kind, "schema_path": exc.schema_path})
        await self._dead_letter(value, "InvalidMessage", exc.schema_path or exc.kind, 1, exc.data)
        result = handler.invalid_result(exc.data, NOT_VALID) if exc.data is not None else None
        if result is not None:
            await self._answer(lambda: self._producer.send(handler.result_event, result["job_id"], result, request_id), request_id)

    async def _dead_letter(self, value: dict, error_type: str, detail: str, attempts: int, data: dict | None) -> None:
        record = {"original": value, "error_type": error_type, "detail": detail, "attempts": attempts, "at": datetime.now(UTC).isoformat().replace("+00:00", "Z")}
        key = (data or {}).get("job_id") or value.get("request_id") or value.get("id") or "unknown"
        try:
            await self._producer.dead_letter(str(key), record)
        except Exception as exc:
            log.error("dead letter not sent", extra={"request_id": value.get("request_id"), "error": type(exc).__name__})

    async def _answer(self, send: Callable[[], Awaitable[None]], request_id: str | None) -> None:
        try:
            await send()
        except Exception as exc:
            log.error("failed result not sent", extra={"request_id": request_id, "error": type(exc).__name__})
