"""BUS_DRIVER=pubsub for the worker: config, the doorbell route, the producer, and the pull consumer (fake client; the emulator when PUBSUB_EMULATOR_HOST is set).

Run like the other worker tests: `pytest --noconftest tests/test_worker_pubsub.py`."""

from __future__ import annotations

import asyncio
import json
import os
import urllib.error
import urllib.request
import uuid
from concurrent.futures import Future
from pathlib import Path
from types import SimpleNamespace

import pytest

pytest.importorskip("jsonschema")
pytest.importorskip("google.cloud.pubsub_v1")

from google.api_core.exceptions import DeadlineExceeded  # noqa: E402
from google.cloud import pubsub_v1  # noqa: E402

from worker import health  # noqa: E402
from worker.caller import oidc_checker  # noqa: E402
from worker.config import Config, ConfigError  # noqa: E402
from worker.contract import Contract  # noqa: E402
from worker.dispatcher import NO_HANDLER, Dispatcher  # noqa: E402
from worker.idle import Activity  # noqa: E402
from worker.pubsub_io import PubSubConsumer, PubSubProducer  # noqa: E402
from worker.testing import MemoryStore  # noqa: E402
from worker.topics import GARMENT_REQUESTED, GARMENT_RESULT  # noqa: E402

CONTRACT_DIR = Path(__file__).resolve().parents[2] / "common" / "contract"
PROJECT = "apparule-test"
BASE = {"STORAGE_BUCKET": "b", "STORAGE_PREFIX": "apparule/stg"}
PUSH = {**BASE, "BUS_DRIVER": "pubsub", "PUBSUB_PROJECT": PROJECT}
emulator = pytest.mark.skipif(not os.environ.get("PUBSUB_EMULATOR_HOST"), reason="PUBSUB_EMULATOR_HOST is not set")


def example(name: str) -> dict:
    return json.loads((CONTRACT_DIR / "examples" / f"{name}.json").read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def contract() -> Contract:
    return Contract(CONTRACT_DIR)


# ---- config ----


def test_kafka_is_the_default_and_needs_its_brokers():
    assert Config.from_env({**BASE, "KAFKA_BROKERS": "k:9092"}).bus_driver == "kafka"
    with pytest.raises(ConfigError, match="KAFKA_BROKERS"):
        Config.from_env(BASE)


def test_an_unknown_driver_fails_at_startup():
    with pytest.raises(ConfigError, match="BUS_DRIVER"):
        Config.from_env({**BASE, "BUS_DRIVER": "rabbit", "KAFKA_BROKERS": "k:9092"})


def test_pubsub_needs_a_project_and_no_brokers():
    config = Config.from_env(PUSH)
    assert (config.bus_driver, config.pubsub_project, config.pubsub_topic_prefix) == ("pubsub", PROJECT, "apparule")
    assert config.pubsub_subscription_id == "apparule-tryon-requests"
    with pytest.raises(ConfigError, match="PUBSUB_PROJECT"):
        Config.from_env({**BASE, "BUS_DRIVER": "pubsub"})
    assert Config.from_env({**BASE, "BUS_DRIVER": "pubsub", "GOOGLE_CLOUD_PROJECT": "gcp-1"}).pubsub_project == "gcp-1"
    assert Config.from_env({**BASE, "BUS_DRIVER": "pubsub", "GOOGLE_CLOUD_PROJECT": "gcp-1", "PUBSUB_PROJECT": "mine"}).pubsub_project == "mine"


def test_pubsub_settings_are_read():
    config = Config.from_env({**PUSH, "PUBSUB_TOPIC_PREFIX": "x", "TRYON_PUBSUB_SUBSCRIPTION": "sub-9", "PUBSUB_PUSH_INVOKERS": " a@x.io, b@x.io ,"})
    assert (config.pubsub_topic_prefix, config.pubsub_subscription_id) == ("x", "sub-9")
    assert config.pubsub_push_invoker_list == ["a@x.io", "b@x.io"]
    assert Config.from_env({**PUSH, "PUBSUB_TOPIC_PREFIX": "x"}).pubsub_subscription_id == "x-tryon-requests"


def test_the_lease_outlasts_the_longest_job():
    config = Config.from_env(PUSH)
    assert config.max_lease_seconds >= config.job_timeout * 2


# ---- the doorbell ----


def serve(check, rung):
    return health.serve(0, lambda: True, doorbell=lambda: rung.append(1), doorbell_check=check)


def post(server, token: str | None):
    request = urllib.request.Request(f"http://127.0.0.1:{server.server_address[1]}/internal/pubsub/doorbell", data=b"{}", method="POST")
    if token:
        request.add_header("Authorization", f"Bearer {token}")
    try:
        return urllib.request.urlopen(request, timeout=5).status
    except urllib.error.HTTPError as err:
        return err.code


def verifier(token: str, audience: str) -> dict:
    assert audience == "https://tryon.example"
    if token == "bad":
        raise ValueError("not a token")
    return {"email_verified": token != "unverified", "email": {"push": "push@x.io", "other": "other@x.io", "unverified": "push@x.io"}[token]}


def test_the_doorbell_answers_204_for_the_push_account_and_rings_the_loop():
    rung: list[int] = []
    server = serve(oidc_checker("https://tryon.example", ["push@x.io"], verifier), rung)
    try:
        assert post(server, "push") == 204
        assert rung == [1]
    finally:
        server.shutdown()


@pytest.mark.parametrize(("token", "code"), [(None, 401), ("bad", 401), ("other", 403), ("unverified", 403)])
def test_the_doorbell_refuses_what_is_not_the_push_account(token, code):
    rung: list[int] = []
    server = serve(oidc_checker("https://tryon.example", ["push@x.io"], verifier), rung)
    try:
        assert post(server, token) == code
        assert rung == []
    finally:
        server.shutdown()


def test_the_doorbell_fails_closed_without_audience_or_invokers_and_is_absent_on_kafka():
    rung: list[int] = []
    server = serve(oidc_checker("", ["push@x.io"], verifier), rung)
    try:
        assert post(server, "push") == 401
    finally:
        server.shutdown()
    server = health.serve(0, lambda: True)  # no doorbell wired: BUS_DRIVER=kafka
    try:
        assert post(server, "push") == 404
    finally:
        server.shutdown()


def test_a_failing_ring_is_a_5xx_so_pubsub_rings_again():
    def boom():
        raise RuntimeError("no subscription")

    server = health.serve(0, lambda: True, doorbell=boom, doorbell_check=lambda _h: "ok")
    try:
        assert post(server, "x") == 503
    finally:
        server.shutdown()


# ---- the producer ----


def settled(error: Exception | None = None) -> Future:
    future: Future = Future()
    if error:
        future.set_exception(error)
    else:
        future.set_result("id")
    return future


class FakePublisher:
    def __init__(self, fail: int = 0):
        self.published: list[tuple[str, bytes, str, dict]] = []
        self.resumed: list[tuple[str, str]] = []
        self.fail = fail

    def topic_path(self, project, topic):
        return f"projects/{project}/topics/{topic}"

    def publish(self, topic, data, ordering_key="", **attributes):
        if self.fail:
            self.fail -= 1
            return settled(ConnectionError("away"))
        self.published.append((topic, data, ordering_key, attributes))
        return settled()

    def resume_publish(self, topic, key):
        self.resumed.append((topic, key))

    def stop(self):
        pass


def producer_for(client, contract, store=None):
    return PubSubProducer(Config.from_env(PUSH), contract, store or MemoryStore(), client=client)


async def test_a_result_goes_to_the_results_topic_with_attributes_and_the_kafka_key(contract):
    client = FakePublisher()
    store = MemoryStore()
    producer = producer_for(client, contract, store)
    data = example("tryon.garment_result")["data"]
    await producer.send(GARMENT_RESULT, data["job_id"], data, "req-1")
    ((topic, body, key, attributes),) = client.published
    sent = json.loads(body)
    assert topic == f"projects/{PROJECT}/topics/apparule-results" and key == data["job_id"]
    assert attributes == {"type": GARMENT_RESULT, "schema_version": sent["version"], "product": "apparule", "request_id": "req-1"}
    contract.validate_envelope(sent)
    assert sent["type"] == GARMENT_RESULT


async def test_the_request_id_attribute_is_left_out_when_there_is_none(contract):
    client = FakePublisher()
    data = example("tryon.garment_result")["data"]
    await producer_for(client, contract).send(GARMENT_RESULT, "k", data)
    assert "request_id" not in client.published[0][3]


async def test_a_dead_letter_goes_to_the_dead_letter_topic_with_its_reason(contract):
    client = FakePublisher()
    record = {"original": {"type": GARMENT_REQUESTED, "request_id": "req-2"}, "error_type": "InvalidMessage", "detail": "x", "attempts": 1, "at": "2026-12-21T00:00:00Z"}
    await producer_for(client, contract).dead_letter("job-1", record)
    ((topic, body, key, attributes),) = client.published
    assert topic.endswith("/topics/apparule-dead-letter") and key == "job-1" and json.loads(body) == record
    assert attributes == {"reason": "InvalidMessage", "product": "apparule", "original_type": GARMENT_REQUESTED, "request_id": "req-2"}


async def test_a_failed_publish_raises_and_resumes_the_key(contract):
    client = FakePublisher(fail=1)
    producer = producer_for(client, contract)
    data = example("tryon.garment_result")["data"]
    with pytest.raises(ConnectionError):
        await producer.send(GARMENT_RESULT, "job-1", data)
    assert client.resumed == [(f"projects/{PROJECT}/topics/apparule-results", "job-1")]
    await producer.send(GARMENT_RESULT, "job-1", data)  # the key is usable again
    assert len(client.published) == 1


async def test_send_before_start_is_an_error(contract):
    with pytest.raises(RuntimeError, match="not started"):
        await producer_for(None, contract).send(GARMENT_RESULT, "k", example("tryon.garment_result")["data"])


# ---- the pull consumer: ack where Kafka commits, nack on a crash ----


class FakeMessage:
    def __init__(self, value: object, raw: bytes | None = None):
        self.data = raw if raw is not None else json.dumps(value).encode()
        self.message_id = uuid.uuid4().hex
        self.outcome: str | None = None

    def ack(self):
        self.outcome = "ack"

    def nack(self):
        self.outcome = "nack"


class Spy:
    """A dispatcher stand-in: records what it was given, raises on demand."""

    def __init__(self, error: BaseException | None = None, concurrent: bool = False, hold: asyncio.Event | None = None):
        self.calls: list[tuple[str, object]] = []
        self.error, self._concurrent, self.hold = error, concurrent, hold

    def concurrent(self, value):
        return self._concurrent

    async def handle(self, topic, value):
        self.calls.append((topic, value))
        if self.hold is not None:
            await self.hold.wait()
        if self.error:
            raise self.error


def consumer_for(dispatcher, activity=None):
    consumer = PubSubConsumer(Config.from_env(PUSH), dispatcher, activity, subscriber=SimpleNamespace())
    consumer._loop = asyncio.get_running_loop()
    return consumer


async def deliver(consumer, message):
    """What the client's pull thread does, off the event loop."""
    await asyncio.to_thread(consumer._callback, message)


async def test_a_handled_request_is_acked_and_gets_the_kafka_topic_for_its_event():
    spy = Spy()
    consumer = consumer_for(spy)
    request = example("tryon.garment_requested")
    message = FakeMessage(request)
    await deliver(consumer, message)
    assert message.outcome == "ack"
    assert spy.calls == [("cuelabs.requests", request)]


async def test_what_kafka_would_commit_is_acked_too():
    spy = Spy()
    consumer = consumer_for(spy)
    for message in (FakeMessage(None, raw=b"not json"), FakeMessage({"type": "someone.else.event"})):
        await deliver(consumer, message)
        assert message.outcome == "ack"
    assert [value for _, value in spy.calls] == [None, {"type": "someone.else.event"}]


async def test_a_crash_is_nacked():
    consumer = consumer_for(Spy(error=RuntimeError("boom")))
    message = FakeMessage(example("tryon.render_requested"))
    await deliver(consumer, message)
    assert message.outcome == "nack"


async def test_a_message_cut_off_by_shutdown_is_nacked_not_acked():
    hold = asyncio.Event()
    activity = Activity()
    consumer = consumer_for(Spy(hold=hold), activity)
    message = FakeMessage(example("tryon.garment_requested"))
    pending = asyncio.create_task(deliver(consumer, message))
    for _ in range(100):
        if activity.busy:
            break
        await asyncio.sleep(0.01)
    assert activity.busy
    for task in list(consumer._tasks):
        task.cancel()
    await pending
    assert message.outcome == "nack"
    assert not activity.busy


async def test_requests_that_may_not_run_side_by_side_take_turns():
    running = {"now": 0, "max": 0}

    class Slow(Spy):
        async def handle(self, topic, value):
            running["now"] += 1
            running["max"] = max(running["max"], running["now"])
            await asyncio.sleep(0.05)
            running["now"] -= 1

    consumer = consumer_for(Slow())
    messages = [FakeMessage(example("tryon.render_requested")) for _ in range(3)]
    await asyncio.gather(*(deliver(consumer, m) for m in messages))
    assert [m.outcome for m in messages] == ["ack"] * 3
    assert running["max"] == 1


async def test_the_real_dispatcher_answers_a_request_it_has_no_handler_for_with_a_dead_letter(contract):
    client = FakePublisher()
    store = MemoryStore()
    producer = producer_for(client, contract, store)
    dispatcher = Dispatcher({}, contract, store, producer, "apparule/stg", attempts=1, backoff=0)
    consumer = consumer_for(dispatcher)
    message = FakeMessage(example("tryon.garment_requested"))
    await deliver(consumer, message)
    assert message.outcome == "ack"
    ((topic, _body, _key, attributes),) = client.published
    assert topic.endswith("/topics/apparule-dead-letter") and attributes["reason"] == NO_HANDLER


def test_a_doorbell_before_the_loop_starts_does_nothing():
    consumer = PubSubConsumer(Config.from_env(PUSH), Spy(), subscriber=SimpleNamespace())
    assert consumer.ensure_running() is False


# ---- the emulator ----


class Lane:
    """Results, dead-letter and requests topics with their subscriptions, removed afterwards."""

    def __init__(self):
        self.prefix = f"apparule-t{uuid.uuid4().hex[:8]}"
        self.topics = {name: f"projects/{PROJECT}/topics/{self.prefix}-{name}" for name in ("results", "dead-letter", "requests")}
        self.subs = {name: f"projects/{PROJECT}/subscriptions/{self.prefix}-{name}" for name in ("results", "dead-letter", "tryon-requests")}
        self.admin = pubsub_v1.PublisherClient(publisher_options=pubsub_v1.types.PublisherOptions(enable_message_ordering=True))
        self.subscriber = pubsub_v1.SubscriberClient()

    def __enter__(self):
        for topic in self.topics.values():
            self.admin.create_topic(request={"name": topic})
        for sub, topic in (("results", "results"), ("dead-letter", "dead-letter"), ("tryon-requests", "requests")):
            self.subscriber.create_subscription(request={"name": self.subs[sub], "topic": self.topics[topic], "enable_message_ordering": True})
        return self

    def __exit__(self, *exc):
        for sub in self.subs.values():
            self.subscriber.delete_subscription(request={"subscription": sub})
        for topic in self.topics.values():
            self.admin.delete_topic(request={"topic": topic})
        self.subscriber.close()
        self.admin.stop()

    def config(self) -> Config:
        return Config.from_env({**PUSH, "PUBSUB_TOPIC_PREFIX": self.prefix})

    def pull_one(self, sub: str):
        for _ in range(10):
            try:
                response = self.subscriber.pull(request={"subscription": self.subs[sub], "max_messages": 1}, timeout=10)
            except DeadlineExceeded:  # the emulator holds an empty pull open until its deadline
                continue
            if response.received_messages:
                self.subscriber.acknowledge(request={"subscription": self.subs[sub], "ack_ids": [response.received_messages[0].ack_id]})
                return response.received_messages[0].message
        raise AssertionError(f"nothing arrived on {sub}")


@emulator
async def test_results_and_dead_letters_reach_their_topics(contract):
    data = example("tryon.garment_result")["data"]
    with Lane() as lane:
        producer = PubSubProducer(lane.config(), contract, MemoryStore())
        await producer.start()
        try:
            await producer.send(GARMENT_RESULT, "job-7", data, "req-9")
            await producer.dead_letter("job-7", {"original": {"type": GARMENT_REQUESTED}, "error_type": "InvalidMessage", "detail": "d", "attempts": 1, "at": "t"})
        finally:
            await producer.stop()
        result = lane.pull_one("results")
        dead = lane.pull_one("dead-letter")
    assert result.ordering_key == "job-7" and dict(result.attributes)["request_id"] == "req-9" and dict(result.attributes)["product"] == "apparule"
    assert json.loads(result.data)["type"] == GARMENT_RESULT
    assert dict(dead.attributes)["reason"] == "InvalidMessage" and json.loads(dead.data)["error_type"] == "InvalidMessage"


@emulator
async def test_the_pull_loop_handles_a_published_request_and_acks_it(contract):
    request = example("tryon.render_requested")
    handled: list[object] = []
    done = asyncio.Event()
    loop = asyncio.get_running_loop()

    class Record(Spy):
        async def handle(self, topic, value):
            handled.append((topic, value))
            loop.call_soon(done.set)

    with Lane() as lane:
        consumer = PubSubConsumer(lane.config(), Record(), Activity())
        await consumer.start()
        try:
            assert consumer.running
            lane.admin.publish(lane.topics["requests"], json.dumps(request).encode(), ordering_key="k").result(timeout=10)
            await asyncio.wait_for(done.wait(), 30)
            assert consumer.ensure_running() is False  # already running: a doorbell changes nothing
        finally:
            await consumer.stop()
        assert not consumer.running
        # acked: nothing is left to pull
        with pytest.raises(DeadlineExceeded):
            lane.subscriber.pull(request={"subscription": lane.subs["tryon-requests"], "max_messages": 1}, timeout=3)
    assert handled == [("cuelabs.requests", request)]


@emulator
async def test_the_pull_loop_restarts_on_the_doorbell_after_it_ended():
    with Lane() as lane:
        consumer = PubSubConsumer(lane.config(), Spy(), Activity())
        await consumer.start()
        try:
            consumer._future.cancel()
            for _ in range(100):
                if not consumer.running:
                    break
                await asyncio.sleep(0.05)
            assert not consumer.running
            assert await asyncio.to_thread(consumer.ensure_running) is True
            assert consumer.running
        finally:
            await consumer.stop()


def test_a_doorbell_while_the_worker_is_leaving_is_refused_so_pubsub_rings_again():
    """Idle exit or SIGTERM has begun: a 204 here would ack the doorbell while the instance goes, stranding the request."""
    consumer = PubSubConsumer(Config.from_env(PUSH), Spy(), subscriber=SimpleNamespace())
    consumer.begin_stop()
    with pytest.raises(RuntimeError, match="stopping"):
        consumer.ensure_running()


class _Clock:
    def __init__(self):
        self.now = 0.0

    def __call__(self):
        return self.now


class _Loop:
    def __init__(self):
        self.rings = 0

    def ensure_running(self):
        self.rings += 1


def _ring(activity, clock, events, stop=None, hold=540.0, holders=None):
    """Runs ring() on a fake clock; events maps a second to a callable run when the clock reaches it."""
    from worker.pubsub_io import _Holders, ring

    stop = stop or asyncio.Event()

    def sleep(seconds):
        for _ in range(int(seconds)):
            clock.now += 1
            if clock.now in events:
                events.pop(clock.now)()

    ring(_Loop(), activity, stop, hold=hold, clock=clock, sleep=sleep, holders=holders or _Holders(2))
    return clock.now


def test_a_doorbell_stays_open_through_a_drape_and_answers_once_settled_idle():
    from worker.idle import Activity

    clock = _Clock()
    activity = Activity(clock=clock)
    activity.start()
    assert _ring(activity, clock, {30: activity.finish}) >= 45  # 30 s drape, then 15 s settled idle


def test_a_drape_that_starts_after_the_ring_is_still_held():
    """A cold stream leases the first message seconds after the doorbell: not busy yet must not mean done."""
    from worker.idle import Activity

    clock = _Clock()
    activity = Activity(clock=clock)
    assert _ring(activity, clock, {8: activity.start, 100: activity.finish}) >= 115


def test_the_gap_between_two_drapes_does_not_end_the_hold():
    from worker.idle import Activity

    clock = _Clock()
    activity = Activity(clock=clock)
    activity.start()
    assert _ring(activity, clock, {20: activity.finish, 23: activity.start, 200: activity.finish}) >= 215


def test_a_doorbell_not_settled_after_its_hold_is_refused_so_pubsub_rings_again():
    from worker.idle import Activity

    clock = _Clock()
    activity = Activity(clock=clock)
    activity.start()
    with pytest.raises(RuntimeError, match="ring again"):
        _ring(activity, clock, {})
    assert clock.now >= 540


def test_a_sigterm_that_ends_the_drape_is_a_503_not_a_204():
    from worker.idle import Activity

    clock, stop = _Clock(), asyncio.Event()
    activity = Activity(clock=clock)
    activity.start()

    def sigterm():
        stop.set()
        activity.finish()  # the cancelled drape leaves working() and its message is nacked

    with pytest.raises(RuntimeError, match="stopping"):
        _ring(activity, clock, {10: sigterm}, stop=stop)


def test_a_doorbell_while_leaving_is_refused_without_ringing():
    from worker.idle import Activity
    from worker.pubsub_io import _Holders, ring

    loop, stop = _Loop(), asyncio.Event()
    stop.set()
    with pytest.raises(RuntimeError, match="stopping"):
        ring(loop, Activity(), stop, hold=540, sleep=lambda s: None, holders=_Holders(2))
    assert loop.rings == 0


def test_only_two_doorbells_hold_and_the_rest_ring_and_answer_at_once():
    from worker.idle import Activity
    from worker.pubsub_io import _Holders, ring

    holders, loop = _Holders(2), _Loop()
    with holders.take(), holders.take():
        ring(loop, Activity(), asyncio.Event(), hold=540, sleep=lambda s: pytest.fail("a third doorbell held"), holders=holders)
    assert loop.rings == 1


def test_a_doorbell_answered_by_the_holders_restarts_their_settle():
    """A third doorbell answers at once while two hold; the holders must then stay open 15 s past it, as its message may not be leased yet."""
    from worker.idle import Activity
    from worker.pubsub_io import _Holders

    clock, holders = _Clock(), _Holders(2)
    activity = Activity(clock=clock)
    holders.take().__enter__()  # the other holder
    assert _ring(activity, clock, {14: holders.ring}, holders=holders) >= 29
