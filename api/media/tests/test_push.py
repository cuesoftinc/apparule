"""POST /internal/pubsub: auth, the ack/nack answer, and the app wired for BUS_DRIVER=pubsub."""

import asyncio
import base64
import json

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app import push
from kafka import topics
from kafka.consumer import Dispatcher
from kafka.envelope import wrap
from tests.conftest import example

INVOKER = "apparule-push@p.iam.gserviceaccount.com"
COMMON = "common@p.iam.gserviceaccount.com"
AUDIENCE = "https://media.example/"
AUTH = {"Authorization": "Bearer good"}


def good(token, audience):
    if token != "good":
        raise ValueError("bad token")
    return {"email_verified": True, "email": INVOKER}


def push_body(value, **fields) -> dict:
    raw = value if isinstance(value, bytes) else json.dumps(value).encode()
    inner = {"data": base64.b64encode(raw).decode(), "attributes": {"type": "x"}, "messageId": "m-1", "publishTime": "2026-12-21T00:00:00Z"}
    return {"message": inner | fields, "subscription": "projects/p/subscriptions/apparule-media-requests", "deliveryAttempt": 1}


class Pool:
    """A pool whose handler and failure recorder are recorded."""

    def __init__(self, contract, store, fail=None, record_fails=False):
        self.handled: list[tuple[dict, str | None]] = []
        self.failed: list[tuple[str, str | None]] = []
        self.fail = fail
        self.held: list[tuple[bytes, dict[str, str]]] = []
        self.hold_error: Exception | None = None

        async def hold(data, attributes):
            if self.hold_error is not None:
                raise self.hold_error
            self.held.append((data, attributes))
            return f"held-{attributes['refused_message_id']}"

        self.hold = hold

        async def handler(msg, request_id):
            if self.fail is not None:
                raise self.fail
            self.handled.append((msg, request_id))

        async def on_failure(event, msg, request_id):
            if record_fails:
                raise RuntimeError("bus away")
            self.failed.append((event, request_id))

        self.dispatcher = Dispatcher({topics.TRANSCODE_REQUESTED: handler}, contract, store, on_failure, attempts=3, backoff=0)

    def client(self, audience=AUDIENCE, invokers=(INVOKER,), verify=good, hold="default") -> TestClient:
        app = FastAPI()
        app.include_router(push.router([self.dispatcher], audience, list(invokers), verify, self.hold if hold == "default" else hold))
        return TestClient(app)


@pytest.fixture
def pool(contract, store):
    return Pool(contract, store)


def test_a_handled_message_is_acknowledged(pool):
    message = example("media.transcode_requested")
    response = pool.client().post("/internal/pubsub", json=push_body(message), headers=AUTH)
    assert response.status_code == 204
    assert [request_id for _, request_id in pool.handled] == [message["request_id"]] and pool.failed == []


def test_a_message_that_keeps_failing_is_recorded_and_acknowledged(contract, store):
    pool = Pool(contract, store, fail=RuntimeError("ffmpeg away"))
    message = example("media.transcode_requested")
    assert pool.client().post("/internal/pubsub", json=push_body(message), headers=AUTH).status_code == 204
    assert pool.failed == [(topics.TRANSCODE_REQUESTED, message["request_id"])]


def test_a_failure_the_recorder_could_not_record_is_redelivered(contract, store):
    pool = Pool(contract, store, fail=RuntimeError("away"), record_fails=True)
    assert pool.client().post("/internal/pubsub", json=push_body(example("media.transcode_requested")), headers=AUTH).status_code == 503


def test_a_failure_with_no_recorder_is_redelivered(contract, store):
    pool = Pool(contract, store, fail=RuntimeError("away"))
    pool.dispatcher._on_failure = None
    assert pool.client().post("/internal/pubsub", json=push_body(example("media.transcode_requested")), headers=AUTH).status_code == 503


def test_a_failure_the_recorder_had_nothing_to_record_for_is_redelivered(contract, store):
    pool = Pool(contract, store, fail=RuntimeError("away"))

    async def nothing_to_record(event, msg, request_id):
        return False

    pool.dispatcher._on_failure = nothing_to_record
    assert pool.client().post("/internal/pubsub", json=push_body(example("media.transcode_requested")), headers=AUTH).status_code == 503


class BrokenStore:
    bucket = "test-bucket"

    async def get(self, key: str) -> bytes:
        raise ConnectionError("storage away")


def test_a_claim_check_that_never_loads_is_redelivered_not_dropped(contract):
    pool = Pool(contract, BrokenStore())
    message = {k: v for k, v in example("media.transcode_requested").items() if k != "data"}
    message["data_ref"] = {"bucket": "test-bucket", "key": "x/compute/m.json", "size": 2, "content_type": "application/json"}
    assert pool.client().post("/internal/pubsub", json=push_body(message), headers=AUTH).status_code == 503
    assert pool.handled == [] and pool.failed == [] and pool.held == []


def test_an_off_contract_envelope_is_kept_on_the_hold_then_acknowledged(pool):
    message = example("media.transcode_requested") | {"version": "2.0"}
    assert pool.client().post("/internal/pubsub", json=push_body(message), headers=AUTH).status_code == 204
    assert pool.handled == [] and pool.failed == []
    [(data, attributes)] = pool.held
    assert json.loads(data) == message and attributes["refused_reason"] == "invalid"
    pool.hold_error = RuntimeError("pubsub away")
    assert pool.client().post("/internal/pubsub", json=push_body(message), headers=AUTH).status_code == 503


def test_events_that_are_not_this_pools_are_kept_on_the_hold_then_acknowledged(pool):
    for value in ({"type": "expendit.import.ready", "version": "1.0", "id": "1"}, example("capture.ready")):
        assert pool.client().post("/internal/pubsub", json=push_body(value), headers=AUTH).status_code == 204
    assert pool.handled == [] and pool.failed == []
    assert len(pool.held) == 2 and all(a["refused_reason"] == "not_ours" for _, a in pool.held)


@pytest.mark.parametrize(
    ("body", "kept"),
    [
        (b"not json", 0),
        (b"[]", 0),
        (json.dumps({"subscription": "s"}).encode(), 0),
        (json.dumps({"message": {"attributes": {}}}).encode(), 0),
        (json.dumps({"message": {"data": "!!not base64!!"}}).encode(), 0),
        # Message data that is no envelope is still kept, unchanged, for a person.
        (json.dumps({"message": {"data": base64.b64encode(b"not json").decode()}}).encode(), 1),
        (json.dumps({"message": {"data": base64.b64encode(b"[1]").decode()}}).encode(), 1),
    ],
)
def test_a_push_body_redelivery_cannot_fix_is_acknowledged_and_any_data_kept(pool, body, kept):
    response = pool.client().post("/internal/pubsub", content=body, headers=AUTH | {"Content-Type": "application/json"})
    assert response.status_code == 204
    assert pool.handled == [] and pool.failed == []
    assert len(pool.held) == kept
    if kept:
        assert pool.held[0][1]["refused_reason"] == "not_ours"


def test_cancelled_work_is_not_acknowledged(contract, store):
    pool = Pool(contract, store, fail=asyncio.CancelledError())
    response = pool.client().post("/internal/pubsub", json=push_body(example("media.transcode_requested")), headers=AUTH)
    assert response.status_code == 503
    assert pool.failed == []  # no failed result: the message comes again


def test_no_token_is_refused_with_401(pool):
    response = pool.client().post("/internal/pubsub", json=push_body(example("media.transcode_requested")))
    assert response.status_code == 401 and pool.handled == []


def test_a_token_google_does_not_vouch_for_is_refused_with_401(pool):
    response = pool.client().post("/internal/pubsub", json=push_body(example("media.transcode_requested")), headers={"Authorization": "Bearer forged"})
    assert response.status_code == 401 and pool.handled == []


@pytest.mark.parametrize("claims", [{"email_verified": True, "email": COMMON}, {"email_verified": False, "email": INVOKER}])
def test_another_account_is_refused_with_403(pool, claims):
    response = pool.client(verify=lambda token, audience: claims).post("/internal/pubsub", json=push_body(example("media.transcode_requested")), headers=AUTH)
    assert response.status_code == 403 and pool.handled == []


def test_the_token_is_checked_for_this_services_url(pool):
    audiences = []

    def verify(token, audience):
        audiences.append(audience)
        return good(token, audience)

    pool.client(verify=verify).post("/internal/pubsub", json=push_body(example("media.transcode_requested")), headers=AUTH)
    assert audiences == ["https://media.example"]


def test_without_auth_settings_every_push_is_refused(pool):
    assert pool.client(audience="").post("/internal/pubsub", json=push_body(example("media.transcode_requested")), headers=AUTH).status_code == 503
    assert pool.client(invokers=()).post("/internal/pubsub", json=push_body(example("media.transcode_requested")), headers=AUTH).status_code == 503


# -- the app wired for BUS_DRIVER=pubsub ---------------------------------------------------------


def test_on_pubsub_the_app_has_no_consumer_and_no_wake_and_settle_only_answers(monkeypatch):
    import app.main as main
    import kafka.pubsub as pubsub_module
    from app.config import Settings
    from tests.conftest import CONTRACT_DIR

    monkeypatch.delenv("KAFKA_BROKERS", raising=False)
    monkeypatch.setenv("BUS_DRIVER", "pubsub")
    monkeypatch.setenv("PUBSUB_PROJECT", "apparule-test")
    settings = Settings(_env_file=None, contract_dir=str(CONTRACT_DIR), internal_audience=AUDIENCE, internal_invokers=COMMON, pubsub_push_invokers=INVOKER)
    events = []

    class Producer:
        def __init__(self, *args, **kwargs):
            pass

        async def start(self):
            events.append("started")

        async def stop(self):
            events.append("stopped")

    class Worker:
        def __init__(self, settings, store, results, gcp=None):
            assert isinstance(results, Producer)  # no SettlingProducer: nothing to wake

        async def on_request(self, msg, request_id):
            events.append(("request", request_id))

        async def on_failure(self, event, msg, request_id):
            events.append(("failure", request_id))

    def never(*args, **kwargs):
        raise AssertionError("a Kafka client or a wake was built on BUS_DRIVER=pubsub")

    monkeypatch.setattr(main, "get_settings", lambda: settings)
    monkeypatch.setattr(main, "configure_logging", lambda level, service=None: None)
    monkeypatch.setattr(main, "from_settings", lambda s: object())
    for name in ("Consumer", "BrokerGate", "Producer", "CommonWaker"):
        monkeypatch.setattr(main, name, never)
    monkeypatch.setattr(main, "Worker", Worker)
    monkeypatch.setattr(pubsub_module, "PubSubProducer", Producer)

    def verify(token, request, audience):
        return {"email_verified": True, "email": {"push": INVOKER, "common": COMMON}[token]}

    import google.oauth2.id_token

    monkeypatch.setattr(google.oauth2.id_token, "verify_oauth2_token", verify)
    message = example("media.transcode_requested")
    with TestClient(main.app) as client:
        assert client.get("/ready").status_code == 200
        assert client.post("/internal/pubsub").status_code == 401
        assert client.post("/internal/pubsub", json=push_body(message), headers={"Authorization": "Bearer common"}).status_code == 403
        assert client.post("/internal/pubsub", json=push_body(message), headers={"Authorization": "Bearer push"}).status_code == 204
        settled = client.post("/internal/settle", headers={"Authorization": "Bearer common"})
        assert settled.status_code == 200 and settled.json()["caught_up"] is True
    assert events == ["started", ("request", message["request_id"]), "stopped"]


def test_a_refused_message_is_kept_unchanged_with_why_and_where(pool, caplog):
    value = {"type": "expendit.import.ready", "version": "1.0", "id": "1", "secret": "apr_do_not_log"}
    raw = json.dumps(value).encode()
    response = pool.client().post("/internal/pubsub", json=push_body(raw), headers=AUTH)
    assert response.status_code == 204
    [(data, attributes)] = pool.held
    assert data == raw
    assert attributes["type"] == "x" and attributes["refused_reason"] == "not_ours" and attributes["refused_route"] == "/internal/pubsub"
    assert attributes["refused_message_id"] == "m-1" and attributes["refused_subscription"].startswith("projects/p/subscriptions/")
    kept = [r for r in caplog.records if r.getMessage() == "refused message kept for replay"]
    assert len(kept) == 1 and kept[0].held_id == "held-m-1" and kept[0].message_id == "m-1"
    assert "apr_do_not_log" not in caplog.text


@pytest.mark.parametrize("setup", ["no hold", "hold fails"])
def test_a_refused_message_that_cannot_be_kept_is_redelivered(pool, caplog, setup):
    hold = None if setup == "no hold" else "default"
    pool.hold_error = RuntimeError("pubsub away") if setup == "hold fails" else None
    response = pool.client(hold=hold).post("/internal/pubsub", json=push_body({"type": "expendit.import.ready", "version": "1.0", "id": "1"}), headers=AUTH)
    assert response.status_code == 503
    assert pool.held == []
    assert [r.levelname for r in caplog.records if r.getMessage() == "refused message not kept; redelivering"] == ["ERROR"]
    assert "refused message kept for replay" not in caplog.text


def test_a_refused_real_message_is_held_for_the_sweep_to_copy_its_claim_check(pool, contract, store, caplog):
    # As every producer sends it (kafka.envelope.wrap): the data is a claim check under compute/, the message only the pointer.

    value = asyncio.run(wrap("apparule.payments.outcome", example("payments.outcome")["data"], contract, store, "apparule/stg", "r-1"))
    assert "data" not in value and value["data_ref"]["key"].startswith("apparule/stg/compute/")
    response = pool.client().post("/internal/pubsub", json=push_body(value), headers=AUTH)
    assert response.status_code == 204
    [(data, attributes)] = pool.held
    assert json.loads(data) == value and attributes["held_data"] == "pending"
    kept = [r for r in caplog.records if r.getMessage() == "refused message kept for replay"]
    assert len(kept) == 1 and kept[0].held_data == "pending"


def test_a_refused_message_with_its_data_inside_is_held_inline(pool):
    raw = json.dumps({"type": "expendit.import.ready", "version": "1.0", "id": "1", "data": {"a": 1}}).encode()
    assert pool.client().post("/internal/pubsub", json=push_body(raw), headers=AUTH).status_code == 204
    assert pool.held[0][1]["held_data"] == "inline"
