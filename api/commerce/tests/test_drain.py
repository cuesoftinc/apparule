"""A settle is a pass over the lanes: its cost is broker round trips, and callers that arrive together must not each pay for one."""

import asyncio
import time

import pytest

from kafka.consumer import Consumer, Passes

pytestmark = pytest.mark.asyncio

RTT = 0.05  # every broker call is one cross-region round trip


class Broker:
    """The calls caught_up makes, each costing one round trip."""

    def __init__(self, partitions: int = 4, committed: bool = True):
        self.tps = partitions
        self.calls: list[str] = []
        self.has_commits = committed

    def partitions_for_topic(self, topic):
        return set(range(self.tps // 2))

    async def end_offsets(self, tps):
        self.calls.append("end")
        await asyncio.sleep(RTT)
        return {tp: 10 for tp in tps}

    async def beginning_offsets(self, tps):
        self.calls.append("begin")
        await asyncio.sleep(RTT)
        return {tp: 0 for tp in tps}

    async def committed(self, tp):
        self.calls.append("committed")
        await asyncio.sleep(RTT)
        return 10 if self.has_commits else None


def consumer(broker: Broker) -> Consumer:
    c = Consumer.__new__(Consumer)
    c._consumer = broker
    c._topics = ["a", "b"]
    return c


async def test_the_lag_check_costs_one_round_trip_not_one_for_each_partition():
    broker = Broker()
    started = time.monotonic()
    assert await consumer(broker).caught_up() is True
    took = time.monotonic() - started
    assert sorted(set(broker.calls)) == ["committed", "end"]  # the first offsets are asked only without a commit
    assert took < RTT * 2.5, f"the lag check took {took:.2f}s; its calls must run together (one round trip is {RTT}s)"


async def test_a_group_without_commits_asks_the_first_offsets_once():
    broker = Broker(committed=False)
    assert await consumer(broker).caught_up() is False
    assert broker.calls.count("begin") == 1


async def test_a_lag_behind_the_end_is_not_caught_up():
    broker = Broker()

    async def end(tps):
        return {tp: 11 for tp in tps}

    broker.end_offsets = end
    assert await consumer(broker).caught_up() is False


async def test_callers_that_arrive_together_share_two_passes_at_most():
    passes_run = 0

    async def work(deadline: float) -> bool:
        nonlocal passes_run
        passes_run += 1
        await asyncio.sleep(0.1)
        return True

    p = Passes(work)
    started = time.monotonic()
    answers = await asyncio.gather(*(p.run(5) for _ in range(10)))
    took = time.monotonic() - started
    assert answers == [True] * 10
    assert passes_run == 1  # all ten arrived before the first pass began: one pass answers them all
    assert took < 0.3


async def test_a_caller_during_a_pass_gets_the_next_one_so_its_records_are_seen():
    seen_at: list[float] = []
    release = asyncio.Event()

    async def work(deadline: float) -> bool:
        seen_at.append(time.monotonic())
        if len(seen_at) == 1:
            await release.wait()
        return True

    p = Passes(work)
    first = asyncio.create_task(p.run(5))
    await asyncio.sleep(0.01)  # the first pass is running
    late = [asyncio.create_task(p.run(5)) for _ in range(5)]
    await asyncio.sleep(0.01)
    release.set()
    assert await first is True
    assert [await t for t in late] == [True] * 5
    assert len(seen_at) == 2, "five late callers share the one pass that starts after them"
    assert seen_at[1] >= seen_at[0]


async def test_a_pass_that_fails_fails_its_callers_and_the_next_caller_runs_a_new_one():
    calls = 0

    async def work(deadline: float) -> bool:
        nonlocal calls
        calls += 1
        if calls == 1:
            raise RuntimeError("broker gone")
        return True

    p = Passes(work)
    with pytest.raises(RuntimeError):
        await p.run(5)
    assert await p.run(5) is True


async def test_a_pass_ends_at_the_earliest_deadline_of_its_callers_and_all_wait_for_it():
    seen: list[float] = []

    async def work(deadline: float) -> bool:
        seen.append(deadline)
        await asyncio.sleep(0.05)
        return False

    p = Passes(work)
    started = time.monotonic()
    answers = await asyncio.gather(p.run(0.5), p.run(5))
    assert answers == [False, False]
    assert len(seen) == 1 and seen[0] - started < 1.0  # the shorter budget bounds the shared pass
