"""One blocking call in a worker thread under a wall-clock limit, with a cancel hook."""

from __future__ import annotations

import asyncio
from collections.abc import Callable


class JobTimeout(Exception):
    pass


async def run_bounded(call: Callable[..., object], args: tuple, limit: float, cancel: Callable[[], None] | None, grace: float):
    """Runs call(*args) in a thread; past `limit` seconds it calls `cancel`, waits up to `grace` for the thread, and raises JobTimeout."""
    if limit <= 0:
        raise JobTimeout
    future = asyncio.get_running_loop().run_in_executor(None, call, *args)
    done, _ = await asyncio.wait({future}, timeout=limit)
    if not done:
        if cancel is not None:
            cancel()
        await asyncio.wait({future}, timeout=grace)
        future.add_done_callback(lambda f: f.cancelled() or f.exception())  # never reported as unretrieved
        raise JobTimeout
    return future.result()
