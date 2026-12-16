"""The consumer's drain inside POST /internal/settle (S-14): what is waiting is handled and committed, other products' records are
skipped in batches, and a drain that runs out leaves what it did not handle for the next."""

import asyncio
from types import SimpleNamespace

from aiokafka import TopicPartition

from kafka import consumer as consumer_module
from kafka.consumer import Consumer, Passes

TP = TopicPartition("cuelabs.requests", 0)


class FakeKafka:
    """Records waiting on one partition; committed trails what was handled. Every broker call costs `rtt` seconds, as on the shared
    bus; `foreign` records ahead of ours are other products' events on the lane."""

    def __init__(self, count: int, foreign: int = 0, rtt: float = 0.0):
        self.count = count + foreign
        self.foreign = foreign
        self.rtt = rtt
        self.delivered = 0
        self.committed_to = 0
        self.commits = 0
        self.fail_commit = False

    async def _trip(self):
        if self.rtt:
            await asyncio.sleep(self.rtt)

    def partitions_for_topic(self, topic):
        return {0}

    async def end_offsets(self, tps):
        await self._trip()
        return {tp: self.count for tp in tps}

    async def beginning_offsets(self, tps):
        await self._trip()
        return {tp: 0 for tp in tps}

    async def committed(self, tp):
        await self._trip()
        return self.committed_to or None

    async def getmany(self, timeout_ms, max_records):
        if self.delivered >= self.count:
            await asyncio.sleep(timeout_ms / 1000)
            return {}
        await self._trip()
        first, self.delivered = self.delivered, min(self.count, self.delivered + max_records)
        return {TP: [self._record(offset) for offset in range(first, self.delivered)]}

    def _record(self, offset):
        if offset < self.foreign:
            return SimpleNamespace(topic="cuelabs.requests", value={"type": "expendit.receipt.ready"}, offset=offset)
        return SimpleNamespace(topic="cuelabs.requests", value={"n": offset - self.foreign + 1}, offset=offset)

    def seek(self, tp, offset):
        self.delivered = offset

    async def commit(self, offsets):
        await self._trip()
        if self.fail_commit:
            raise RuntimeError("commit failed")
        self.commits += 1
        self.committed_to = offsets[TP]


class Handled:
    def __init__(self, seconds: float = 0.0):
        self.values = []
        self.seconds = seconds

    def handles(self, value):
        return "n" in value

    async def handle(self, topic, value):
        if self.seconds:
            await asyncio.sleep(self.seconds)
        self.values.append(value["n"])


def consumer_over(fake, background=False):
    c = Consumer.__new__(Consumer)
    c.group = "segmentation"
    c._topics = ["cuelabs.requests"]
    c._consumer = fake
    c._dispatcher = Handled()
    c._background = background
    c._passes = Passes(c._pass)
    c._task = None
    c.running = False
    return c


async def test_drain_handles_what_is_waiting_commits_each_and_reports_caught_up():
    fake = FakeKafka(3)
    c = consumer_over(fake)
    assert await c.drain(5.0) is True
    assert c._dispatcher.values == [1, 2, 3] and fake.committed_to == 3 and fake.commits == 3


async def test_drain_says_it_is_behind_when_the_budget_ends_first():
    fake = FakeKafka(3)
    fake.fail_commit = True  # nothing ever commits, so the lag never closes
    c = consumer_over(fake)
    assert await c.drain(0.2) is False
    assert c._dispatcher.values == [1, 2, 3]  # a failed commit means redelivery, not a stop


async def test_a_backlog_of_other_products_records_is_skipped_in_batches_and_the_waiting_capture_is_reached():
    # Thousands of other products' records on the shared lane, a group that never committed, every broker call 2 ms: one round
    # trip per record would spend 3000 x 5 calls x 2 ms = 30 s and miss the capture inside a 3 s budget.
    fake = FakeKafka(1, foreign=3000, rtt=0.002)
    c = consumer_over(fake)
    assert await c.drain(3.0) is True
    assert c._dispatcher.values == [1] and fake.committed_to == 3001
    assert fake.commits <= 3000 // consumer_module.DRAIN_BATCH + 2


async def test_a_drain_that_runs_out_mid_batch_leaves_its_unhandled_captures_for_the_next():
    fake = FakeKafka(3)
    c = consumer_over(fake)
    c._dispatcher.seconds = 0.3  # each capture outlasts the budget
    assert await c.drain(0.1) is False
    assert c._dispatcher.values == [1] and fake.committed_to == 1 and fake.delivered == 1
    c._dispatcher.seconds = 0.0
    assert await c.drain(5.0) is True
    assert c._dispatcher.values == [1, 2, 3] and fake.committed_to == 3


async def test_drain_with_nothing_waiting_returns_at_once():
    c = consumer_over(FakeKafka(0))
    assert await asyncio.wait_for(c.drain(5.0), timeout=1.0) is True
