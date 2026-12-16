"""Garments drape side by side: N in flight, offsets committed in order, one failure never blocks the rest, the idle exit waits, and a taken quota is waited out."""

from __future__ import annotations

import asyncio
import importlib.util
import json
import os
import sys

import pytest

if importlib.util.find_spec("jsonschema") is None and os.environ.get("WORKER_SITE"):
    sys.path.append(os.environ["WORKER_SITE"])
pytest.importorskip("jsonschema")

from test_worker_handler import Rig, contract  # noqa: E402,F401

from worker.cloudrun import QuotaBusy, RunJobs  # noqa: E402
from worker.idle import Activity, leave_when_idle  # noqa: E402
from worker.pipeline import OrderedCommits, Pipeline  # noqa: E402
from worker.remote import RemoteGarments  # noqa: E402
from worker.testing import FakeProcessor  # noqa: E402

P = ("topic", 0)


class Bench:
    """A pipeline whose records each wait on their own gate, and a log of what was committed."""

    def __init__(self, limit: int, fail: set[int] = frozenset()):
        self.gates = {i: asyncio.Event() for i in range(30)}
        self.started: list[int] = []
        self.committed: list[int] = []
        self.fail = fail
        self.activity = Activity()
        self.pipeline = Pipeline(self.handle, lambda value: True, self.commit, self.activity, limit)

    async def handle(self, topic, value):
        self.started.append(value)
        await self.gates[value].wait()
        if value in self.fail:
            raise RuntimeError("boom")

    async def commit(self, partition, offset):
        self.committed.append(offset)

    async def feed(self, count: int) -> None:
        for i in range(count):
            await self.pipeline.submit(P, i, "topic", i)

    async def settle(self) -> None:
        for _ in range(20):
            await asyncio.sleep(0)


async def test_a_record_fetched_again_while_it_runs_is_not_run_twice():
    """A rebalance rewinds the consumer to its last commit: the same offset arrives again while its first run is still going."""
    bench = Bench(2)
    await bench.pipeline.submit(P, 0, "topic", 0)
    await bench.pipeline.submit(P, 0, "topic", 0)
    await bench.settle()
    assert bench.started == [0] and bench.pipeline.in_flight == 1
    bench.gates[0].set()
    await bench.settle()
    assert bench.committed == [1]
    await bench.pipeline.submit(P, 0, "topic", 0)  # once it is done, a redelivery is a new run
    await bench.settle()
    assert bench.started == [0, 0]
    bench.gates[0].set()
    await bench.pipeline.cancel()


async def test_up_to_n_garments_are_in_flight_at_once():
    bench = Bench(3)
    feeder = asyncio.create_task(bench.feed(6))
    await bench.settle()
    assert bench.started == [0, 1, 2] and bench.pipeline.in_flight == 3 and bench.activity.busy
    bench.gates[1].set()  # one finishes: the next one starts
    await bench.settle()
    assert bench.started == [0, 1, 2, 3]
    for gate in bench.gates.values():
        gate.set()
    await feeder
    await bench.pipeline.cancel()


async def test_offsets_commit_in_order_when_garments_finish_out_of_order():
    bench = Bench(4)
    await bench.feed(4)
    bench.gates[2].set()
    bench.gates[1].set()
    await bench.settle()
    assert bench.committed == []  # 0 is unfinished: nothing is committed past it
    bench.gates[0].set()
    await bench.settle()
    assert bench.committed == [3]  # 0, 1 and 2 are done: committed up to 3, record 3 still open
    bench.gates[3].set()
    await bench.settle()
    assert bench.committed == [3, 4] and not bench.activity.busy


async def test_one_failure_among_many_blocks_nothing():
    bench = Bench(5, fail={2})
    await bench.feed(5)
    for gate in bench.gates.values():
        gate.set()
    await bench.settle()
    assert bench.committed[-1] == 5 and bench.pipeline.in_flight == 0 and not bench.activity.busy


def test_commits_never_pass_an_unfinished_offset_on_the_same_partition():
    commits = OrderedCommits()
    for offset in range(3):
        commits.begin(P, offset)
    commits.begin(("topic", 1), 7)
    assert commits.finish(P, 1) is None and commits.finish(("topic", 1), 7) == 8
    assert commits.finish(P, 0) == 2 and commits.finish(P, 2) == 3


async def test_the_worker_does_not_leave_while_a_drape_is_in_flight():
    bench = Bench(2)
    now = [0.0]
    activity = bench.activity
    activity._clock = lambda: now[0]
    stop = asyncio.Event()
    await bench.feed(2)

    async def tick(_):
        now[0] += 100
        await asyncio.sleep(0)
        if now[0] == 1000:
            for gate in bench.gates.values():
                gate.set()

    await leave_when_idle(activity, 250, stop, sleep=tick)
    assert stop.is_set() and now[0] >= 1000 and bench.pipeline.in_flight == 0  # it left only after the drapes finished and a quiet spell passed


# -- a taken quota is waited out


def test_a_quota_refusal_at_start_or_in_the_execution_is_quota_busy():
    class Reply:
        def __init__(self, body, status=200):
            self._b, self.status_code, self.text = body, status, json.dumps(body)

        def json(self):
            return self._b

    class Session:
        def __init__(self, reply):
            self.reply = reply

        def request(self, method, url, **kw):
            return Reply({"executions": []}) if "/executions?" in url else self.reply

    jobs = RunJobs("p", "r", Session(Reply({"error": {"status": "RESOURCE_EXHAUSTED"}}, 429)), poll=0, sleep=lambda s: None)
    with pytest.raises(QuotaBusy):
        jobs.start("j", {}, 60)
    ended = Reply({"completionTime": "t", "failedCount": 1, "conditions": [{"message": "Quota exceeded for GPUs"}]})
    from worker.cloudrun import Execution

    with pytest.raises(QuotaBusy):
        RunJobs("p", "r", Session(ended), poll=0, sleep=lambda s: None).wait(Execution("projects/p/locations/r/jobs/j/executions/e"), 60)


def test_a_busy_quota_is_answered_busy_by_the_remote_garment(tmp_path):
    from worker.blobs import LocalBlobs

    class Busy:
        def start(self, job, env, timeout):
            raise QuotaBusy("waiting for quota")

    remote = RemoteGarments(LocalBlobs(tmp_path / "b"), Busy(), lambda images, hint, title=None, **_: {"design": {}}, "apparule/stg", "tryon-drape", 60)
    assert remote.process({"job_id": "j1"}, [], tmp_path / "o")["status"] == "busy"


def test_a_garment_waits_out_a_taken_quota_and_is_never_failed_for_it(contract, tmp_path):  # noqa: F811
    rig = Rig(contract, tmp_path, FakeProcessor("busy", "busy", "ok"), quota_wait=(0.0,))
    rig.deliver(rig.request())
    [(_, _, result)] = rig.results()
    assert len(rig.processor.calls) == 3 and result["status"] == "ready" and rig.dead_letters() == []
