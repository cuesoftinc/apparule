"""POST /internal/settle (S-14): who may call it, and the consumer draining inside it."""

import asyncio
import time
from types import SimpleNamespace

import pytest
from aiokafka import TopicPartition
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.config import Settings
from kafka import consumer as consumer_module
from kafka.consumer import Consumer, Passes
from settle import BUDGET_SECONDS, router

COMMON = "apparule-common@p.iam.gserviceaccount.com"
AUDIENCE = "https://apparule-api-commerce-1.us-central1.run.app"


def app_with(run, audience=AUDIENCE, invokers=(COMMON,), verify=None):
    app = FastAPI()
    kwargs = {"verify": verify} if verify else {}
    app.include_router(router(run, audience, list(invokers), **kwargs))
    return app


def token_for(email: str, verified: bool = True):
    def verify(token, audience):
        if token != "good":
            raise ValueError("bad token")
        return {"email": email, "email_verified": verified}

    return verify


async def caught_up(budget):
    return {"caught_up": True}


def post(client, token="good"):
    return client.post("/internal/settle", headers={"Authorization": f"Bearer {token}"} if token else {})


def test_settle_runs_inside_the_request_and_answers_whether_it_caught_up():
    seen = []

    async def run(budget):
        seen.append(budget)
        return {"caught_up": False}

    response = post(TestClient(app_with(run, verify=token_for(COMMON))))
    assert response.status_code == 200
    assert response.json()["caught_up"] is False and response.json()["ms"] >= 0
    assert seen == [BUDGET_SECONDS]


def test_settle_verifies_the_token_against_this_services_url():
    audiences = []

    def verify(token, audience):
        audiences.append(audience)
        return {"email": COMMON, "email_verified": True}

    post(TestClient(app_with(caught_up, audience=AUDIENCE + "/", verify=verify)))
    assert audiences == [AUDIENCE]


@pytest.mark.parametrize(("audience", "invokers"), [("", [COMMON]), (AUDIENCE, []), ("", [])])
def test_settle_is_refused_when_auth_is_not_configured(audience, invokers):
    assert post(TestClient(app_with(caught_up, audience=audience, invokers=invokers, verify=token_for(COMMON)))).status_code == 503


def test_settle_needs_a_valid_token():
    client = TestClient(app_with(caught_up, verify=token_for(COMMON)))
    assert post(client, token=None).status_code == 401
    assert client.post("/internal/settle", headers={"Authorization": "Basic good"}).status_code == 401
    assert post(client, token="forged").status_code == 401


def test_settle_refuses_another_account_and_an_unverified_email():
    assert post(TestClient(app_with(caught_up, verify=token_for("someone@else.iam.gserviceaccount.com")))).status_code == 403
    assert post(TestClient(app_with(caught_up, verify=token_for(COMMON, verified=False)))).status_code == 403


def test_a_failing_settle_is_a_500():
    async def run(budget):
        raise RuntimeError("boom")

    assert post(TestClient(app_with(run, verify=token_for(COMMON)))).status_code == 500


def test_settings_tell_cloud_run_and_list_the_invokers():
    settings = Settings(_env_file=None, k_service="apparule-api-commerce", internal_invokers=f" {COMMON} , other@p.iam.gserviceaccount.com ,")
    assert settings.on_cloud_run and settings.internal_invoker_list == [COMMON, "other@p.iam.gserviceaccount.com"]
    assert not Settings(_env_file=None, k_service="").on_cloud_run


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
    c.group = "commerce"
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


async def test_two_settles_do_not_fetch_at_the_same_time():
    fake = FakeKafka(2)
    c = consumer_over(fake)
    first, second = await asyncio.gather(c.drain(5.0), c.drain(5.0))
    assert first and second and c._dispatcher.values == [1, 2]


async def test_ten_settles_at_once_cost_two_passes_not_ten():
    # Staging p95 was the settle queue (N302): ten writes at once each waited for ten passes of a lag check and a fetch.
    fake = FakeKafka(10, rtt=0.05)
    c = consumer_over(fake)
    started = time.monotonic()
    answers = await asyncio.gather(*(c.drain(5.0) for _ in range(10)))
    took = time.monotonic() - started
    assert all(answers) and c._dispatcher.values == list(range(1, 11))
    # one pass is a lag check, a fetch, a commit and a last lag check: about five round trips; ten of them end after ~2.5 s
    assert took < 10 * 0.05 * 2, f"ten simultaneous settles took {took:.2f}s: they are queueing one behind another"


async def test_without_the_background_loop_start_creates_no_task():
    class Started:
        async def start(self):
            pass

    c = consumer_over(Started())
    before = asyncio.all_tasks()
    await c.start()
    assert c._task is None and c.running and asyncio.all_tasks() == before


async def test_with_the_background_loop_drain_only_waits_for_it():
    fake = FakeKafka(2)
    c = consumer_over(fake, background=True)
    c._task = object()  # the loop is consuming; drain must not fetch beside it
    fake.committed_to = 2
    assert await c.drain(1.0) is True
    assert c._dispatcher.values == [] and fake.delivered == 0
