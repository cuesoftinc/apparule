"""Runs records side by side and commits their offsets in order, so an offset is committed only once every record before it on its partition is finished (at-least-once)."""

from __future__ import annotations

import asyncio
import logging
from collections import deque
from collections.abc import Awaitable, Callable, Hashable

from .idle import Activity

log = logging.getLogger("tryon.worker")

Partition = Hashable


class OrderedCommits:
    """Per partition: the offsets fetched and not yet committed. `finish` returns the offset to commit once the oldest ones are finished."""

    def __init__(self) -> None:
        self._open: dict[Partition, deque[int]] = {}
        self._finished: dict[Partition, set[int]] = {}

    def begin(self, partition: Partition, offset: int) -> None:
        self._open.setdefault(partition, deque()).append(offset)

    def finish(self, partition: Partition, offset: int) -> int | None:
        """The next offset to commit (the last contiguous finished offset + 1), or None when an older record is still open."""
        queue, finished = self._open[partition], self._finished.setdefault(partition, set())
        finished.add(offset)
        commit = None
        while queue and queue[0] in finished:
            head = queue.popleft()
            finished.discard(head)
            commit = head + 1
        return commit


class Pipeline:
    """Hands each record to `handle`; a record `concurrent` says so runs beside others, up to `limit` at once, the rest one by one in the loop.

    `handle` never raises (the dispatcher answers every failure); a record that does raise anyway is logged and counted as finished, so it never blocks the rest.
    `commit(partition, offset)` is called one at a time with increasing offsets.
    """

    def __init__(
        self,
        handle: Callable[[object, object], Awaitable[None]],
        concurrent: Callable[[object], bool],
        commit: Callable[[Partition, int], Awaitable[None]],
        activity: Activity,
        limit: int = 1,
    ):
        self._handle, self._concurrent, self._commit, self._activity = handle, concurrent, commit, activity
        self._limit = max(1, limit)
        self._slots = asyncio.Semaphore(self._limit)
        self._commits = OrderedCommits()
        self._lock = asyncio.Lock()
        self._tasks: set[asyncio.Task] = set()
        self._flying: set[tuple[Partition, int]] = set()  # records being handled now

    @property
    def in_flight(self) -> int:
        return len(self._tasks)

    async def submit(self, partition: Partition, offset: int, topic: object, value: object) -> None:
        """Returns once the record is running (a slot was free) or, for a record that runs in the loop, finished.

        A record already being handled is not run again: a rebalance rewinds the consumer to the last commit and fetches it a second time."""
        if (partition, offset) in self._flying:
            log.info("record already being handled; skipped", extra={"offset": offset})
            return
        self._flying.add((partition, offset))
        self._activity.start()
        try:
            self._commits.begin(partition, offset)
            if self._limit > 1 and self._concurrent(value):
                await self._slots.acquire()
                task = asyncio.create_task(self._run(partition, offset, topic, value, True))
                self._tasks.add(task)
                task.add_done_callback(self._tasks.discard)
            else:
                await self._run(partition, offset, topic, value, False)
        except BaseException:
            self._flying.discard((partition, offset))
            self._activity.finish()
            raise

    async def _run(self, partition: Partition, offset: int, topic: object, value: object, slot: bool) -> None:
        try:
            try:
                await self._handle(topic, value)
            except asyncio.CancelledError:
                raise
            except Exception:  # noqa: BLE001  the dispatcher answers its own failures; this one is not worth stalling the partition for
                log.exception("record failed; moving on", extra={"offset": offset})
            async with self._lock:
                upto = self._commits.finish(partition, offset)
                if upto is not None:
                    try:
                        await self._commit(partition, upto)
                    except Exception:  # noqa: BLE001
                        log.warning("commit failed; the message may be redelivered", extra={"offset": offset})
        finally:
            self._flying.discard((partition, offset))
            if slot:
                self._slots.release()
            self._activity.finish()

    async def cancel(self) -> None:
        for task in list(self._tasks):
            task.cancel()
        await asyncio.gather(*self._tasks, return_exceptions=True)
        self._tasks.clear()


__all__ = ["OrderedCommits", "Pipeline"]
