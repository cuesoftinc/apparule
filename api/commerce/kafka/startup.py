"""Startup connects that wait for the network instead of exiting."""

import asyncio
import logging
import time
from collections.abc import Awaitable, Callable

from aiokafka.errors import KafkaError

log = logging.getLogger(__name__)

# A new Cloud Run revision on Direct VPC egress has no outbound route for its first 40 to 55 s; the startup
# probe allows 240 s, and one attempt can run 40 s past the deadline.
RETRY_SECONDS = 5.0
BUDGET_SECONDS = 150.0


async def connect_with_retry(
    name: str,
    start: Callable[[], Awaitable[None]],
    deadline: float,
    interval: float = RETRY_SECONDS,
) -> None:
    """Calls `start` until it lands; re-raises the last error once `deadline` (monotonic) has passed."""
    while True:
        try:
            await start()
            return
        except (KafkaError, OSError) as exc:
            if time.monotonic() + interval >= deadline:
                raise
            log.warning("kafka not reachable yet", extra={"client": name, "error": type(exc).__name__})
            await asyncio.sleep(interval)
