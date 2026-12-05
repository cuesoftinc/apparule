"""Startup connects that wait for the network instead of exiting."""

import asyncio
import logging
import time
from collections.abc import Awaitable, Callable, Sequence

from aiokafka.errors import KafkaError

log = logging.getLogger(__name__)

# Direct VPC egress can delay a new instance's first connections by a minute or more (Cloud Run docs): a
# dropped SYN is resent after 1, 3, 7, 15, 31 s, and aiokafka waits request_timeout_ms (40 s) for one connect.
# The startup probe allows 240 s; one attempt can run 40 s past the deadline.
RETRY_SECONDS = 2.0
BUDGET_SECONDS = 150.0
# A probe connect is abandoned after PROBE_TIMEOUT_SECONDS and a fresh SYN follows PROBE_INTERVAL_SECONDS later.
PROBE_TIMEOUT_SECONDS = 1.0
PROBE_INTERVAL_SECONDS = 0.5


async def _dial(host: str, port: int) -> None:
    _, writer = await asyncio.open_connection(host, port)
    writer.close()


async def wait_for_brokers(
    hosts: Sequence[str],
    deadline: float,
    dial: Callable[[str, int], Awaitable[None]] = _dial,
    timeout: float = PROBE_TIMEOUT_SECONDS,
    interval: float = PROBE_INTERVAL_SECONDS,
) -> bool:
    """Probes every `host:port` with short TCP connects until one answers or `deadline` (monotonic) passes.

    A fresh connect each round: a dropped SYN is never waited out. Answers whether a broker was reached;
    False lets the client's own connect run (and fail with its own error)."""
    targets = []
    for entry in hosts:
        host, _, port = entry.rpartition(":")
        targets.append((host, int(port)) if host and port.isdigit() else (entry, 9092))
    started = time.monotonic()
    rounds = 0
    while True:
        rounds += 1
        results = await asyncio.gather(*(asyncio.wait_for(dial(h, p), timeout) for h, p in targets), return_exceptions=True)
        if any(r is None for r in results):
            waited = time.monotonic() - started
            log.log(logging.INFO if rounds == 1 else logging.WARNING, "kafka network ready", extra={"rounds": rounds, "waited_s": round(waited, 1)})
            return True
        if time.monotonic() + interval >= deadline:
            log.warning("kafka network still unreachable", extra={"rounds": rounds, "waited_s": round(time.monotonic() - started, 1)})
            return False
        await asyncio.sleep(interval)


async def connect_with_retry(
    name: str,
    start: Callable[[], Awaitable[None]],
    deadline: float,
    interval: float = RETRY_SECONDS,
    ready: Callable[[float], Awaitable[bool]] | None = None,
) -> None:
    """Calls `start` until it lands; re-raises the last error once `deadline` (monotonic) has passed.
    `ready(deadline)` runs before every attempt and waits for the network."""
    while True:
        if ready is not None:
            await ready(deadline)
        try:
            await start()
            return
        except (KafkaError, OSError) as exc:
            if time.monotonic() + interval >= deadline:
                raise
            log.warning("kafka not reachable yet", extra={"client": name, "error": type(exc).__name__})
            await asyncio.sleep(interval)
