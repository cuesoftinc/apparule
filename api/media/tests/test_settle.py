"""R75: POST /internal/settle drains the consumer for common's call, and every result settles common."""

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from pydantic import ValidationError

from app.config import Settings
from app.main import SettlingProducer
from kafka import topics
from settle import router

COMMON = "apparule-common@p.iam.gserviceaccount.com"
AUDIENCE = "https://apparule-api-media-1.us-central1.run.app"


def claims(email=COMMON, verified=True):
    return lambda token, audience: {"email": email, "email_verified": verified} if token == "good" and audience == AUDIENCE else (_ for _ in ()).throw(ValueError("bad"))


def client(run, invokers=(COMMON,), audience=AUDIENCE, verify=None):
    app = FastAPI()
    app.include_router(router(run, audience, list(invokers), verify=verify or claims()))
    return TestClient(app)


async def caught_up(_budget):
    return {"caught_up": True}


def test_common_with_its_token_settles_and_the_consumer_drains():
    seen = []

    async def run(budget):
        seen.append(budget)
        return {"caught_up": True}

    res = client(run).post("/internal/settle", headers={"authorization": "Bearer good"})
    assert res.status_code == 200 and res.json()["caught_up"] is True and seen == [20.0]


@pytest.mark.parametrize(
    ("headers", "status"),
    [({}, 401), ({"authorization": "Bearer bad"}, 401), ({"authorization": "Bearer good"}, 403)],
)
def test_anyone_else_is_refused(headers, status):
    c = client(caught_up, invokers=("other@p.iam.gserviceaccount.com",)) if status == 403 else client(caught_up)
    assert c.post("/internal/settle", headers=headers).status_code == status


def test_without_an_audience_and_invokers_every_call_is_refused():
    assert client(caught_up, invokers=()).post("/internal/settle", headers={"authorization": "Bearer good"}).status_code == 503


async def test_a_result_settles_common_after_it_is_published():
    calls = []

    class Inner:
        async def send(self, event, key, data, request_id=None):
            calls.append(("send", event))

    class Waker:
        async def settle(self, reason):
            calls.append(("settle", reason))

    await SettlingProducer(Inner(), Waker()).send(topics.TRANSCODE_RESULT, "k", {}, None)
    assert calls == [("send", topics.TRANSCODE_RESULT), ("settle", topics.TRANSCODE_RESULT)]


def test_cloud_run_is_known_by_k_service_and_gcp_needs_the_push_account():
    base = dict(kafka_brokers="x", storage_bucket="b", storage_prefix="p")
    assert not Settings(**base).on_cloud_run and Settings(**base, k_service="apparule-api-media").on_cloud_run
    with pytest.raises(ValidationError, match="TRANSCODER_PUSH_ACCOUNT"):
        Settings(**base, transcoder="gcp", transcoder_raw_bucket="r", transcoder_hls_bucket="h", internal_audience="https://x")
