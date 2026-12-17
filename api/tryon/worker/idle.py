"""Scale to zero: tracks whether the worker is working, so it can leave when it has been idle for a while and a request can tell whether it caught up.

The worker sleeps between requests (Cloud Run, no minimum instance). api/common wakes it with POST /internal/settle after it publishes a try on request; while it is up
the consumer drains Kafka on its own, and with nothing to do for `TRYON_IDLE_EXIT` seconds the process ends and the instance goes.
"""

from __future__ import annotations

import threading
import time
from collections.abc import Awaitable, Callable
from contextlib import contextmanager


class Activity:
    def __init__(self, clock: Callable[[], float] = time.monotonic):
        self._clock = clock
        self._lock = threading.Lock()
        self._busy = 0
        self._holds = 0
        self._last = clock()

    def start(self) -> None:
        with self._lock:
            self._busy += 1

    def finish(self) -> None:
        with self._lock:
            self._busy -= 1
            self._last = self._clock()

    @contextmanager
    def working(self):
        """A record is being handled; any number may be, side by side."""
        self.start()
        try:
            yield
        finally:
            self.finish()

    @contextmanager
    def holding(self):
        """A request is open (it keeps the worker from leaving) but nothing is being handled."""
        with self._lock:
            self._holds += 1
        try:
            yield
        finally:
            with self._lock:
                self._holds -= 1
                self._last = self._clock()

    @property
    def busy(self) -> bool:
        with self._lock:
            return self._busy > 0

    def idle_for(self) -> float:
        """Seconds since the last piece of work or request ended; 0 while one is running."""
        with self._lock:
            return 0.0 if self._busy or self._holds else self._clock() - self._last


async def committed_everything(consumer, activity: Activity) -> bool:
    """True when the group has joined, nothing is being handled and every assigned partition is committed to its end."""
    if activity.busy:
        return False
    assigned = consumer.assignment()
    if not assigned:
        return False
    ends = await consumer.end_offsets(assigned)
    for partition in assigned:
        done = await consumer.committed(partition)
        if done is None or done < ends[partition]:
            return False
    return True


async def has_lag(consumer) -> bool:
    """True when any assigned partition has records past its committed offset; a failed read counts as lag so the worker keeps consuming."""
    try:
        assigned = consumer.assignment()
        if not assigned:
            return False
        ends = await consumer.end_offsets(assigned)
        starts = None
        for partition in assigned:
            done = await consumer.committed(partition)
            if done is None:
                starts = starts or await consumer.beginning_offsets(assigned)
                done = starts[partition]
            if done < ends[partition]:
                return True
        return False
    except Exception:  # noqa: BLE001  an unreadable group is not known to be empty
        return True


async def leave_when_idle(
    activity: Activity,
    idle_exit: float,
    stop,
    poll: float = 5.0,
    sleep: Callable[[float], Awaitable[None]] | None = None,
    lagging: Callable[[], Awaitable[bool]] | None = None,
) -> None:
    """Sets `stop` once the worker has had nothing to do for `idle_exit` seconds and the group has no lag left; 0 never leaves."""
    import asyncio

    if idle_exit <= 0:
        return
    pause = sleep or asyncio.sleep
    while not stop.is_set():
        if activity.idle_for() >= idle_exit and not (lagging and await lagging()):
            stop.set()
            return
        await pause(poll)


async def keep_awake(
    activity: Activity,
    ping: Callable[[], Awaitable[object]],
    stop,
    interval: float,
    sleep: Callable[[float], Awaitable[None]] | None = None,
) -> None:
    """While a record is being handled (a drape runs for many minutes), calls `ping` every `interval` seconds; 0 never does.

    Cloud Run retires an instance about 15 minutes after its last request, and a drape outlives that after any restart. The ping is a settle of api/common,
    whose pass settles this worker again for every published row it has not confirmed (the drape's row stays unconfirmed while the worker is busy), so the
    request reaches this instance, or wakes it if it was retired meanwhile."""
    import asyncio

    if interval <= 0:
        return
    pause = sleep or asyncio.sleep
    while not stop.is_set():
        await pause(interval)
        if activity.busy and not stop.is_set():
            await ping()
