import asyncio

import pytest
from fastapi.testclient import TestClient

from app.config import get_settings
from app.limits import BodyLimit
from app.main import app
from tests.conftest import example
from tests.images import image, video


@pytest.fixture
def client():
    with TestClient(app) as c:
        yield c


def post(client, kind, *files, **kwargs):
    return client.post("/v1/moderate", data={"kind": kind}, files=[("items", (f"f{i}.bin", data, "application/octet-stream")) for i, data in enumerate(files)], **kwargs)


def test_health_and_ready(client):
    assert client.get("/health").json() == {"status": "healthy"}
    assert client.get("/ready").json() == {"status": "ready"}


def test_ready_is_503_before_the_model_is_loaded():
    from fastapi import FastAPI

    from health import router

    bare = FastAPI()
    bare.include_router(router)
    assert TestClient(bare).get("/ready").status_code == 503


def test_allowed_and_refused_over_http(client):
    ok = post(client, "post", image("fashion"))
    assert ok.status_code == 200 and ok.json()["outcome"] == "allowed"
    refused = post(client, "post", image("unsure"), image("fashion"))
    assert refused.status_code == 200
    body = refused.json()
    assert (body["outcome"], body["index"], body["reason"]) == ("refused_unsure", 0, "unsure")


def test_the_documented_examples_are_valid_verdicts(contract):
    for name in ("moderation.verdict", "moderation.verdict.allowed"):
        contract.validate_data("apparule.moderation.verdict", example(name))


def test_an_invalid_verdict_is_a_server_error_never_sent(client, monkeypatch):
    monkeypatch.setattr(client.app.state.gate.classifier, "version", "")
    with pytest.raises(Exception, match="moderation.verdict"):
        post(client, "post", image("fashion"))


def test_error_envelopes(client):
    cases = {
        "missing fields": (client.post("/v1/moderate", data={"kind": "post"}), 422, "validation_failed"),
        "unknown kind": (post(client, "nonsense", image("fashion")), 422, "validation_failed"),
        "not an image": (post(client, "post", b"hello"), 415, "unsupported_type"),
        "video as post": (post(client, "post", video(["fashion"])), 415, "unsupported_type"),
    }
    for name, (res, status, code) in cases.items():
        assert (res.status_code, res.json()["error"]["code"]) == (status, code), name
        assert set(res.json()["error"]) == {"code", "message", "details"}


def test_busy_when_the_classifier_is_taken(client, monkeypatch):
    monkeypatch.setenv("CLASSIFY_QUEUE_SECONDS", "0.05")
    get_settings.cache_clear()
    slots = client.app.state.slots
    asyncio.run(slots.acquire())  # hold the only slot
    try:
        res = post(client, "post", image("fashion"))
    finally:
        slots.release()
    assert res.status_code == 503 and res.json()["error"]["code"] == "busy" and res.headers["retry-after"] == "5"


def test_a_body_that_declares_more_than_the_request_cap_is_refused_before_it_is_read(client, monkeypatch):
    monkeypatch.setenv("MAX_REQUEST_BYTES", "2000")
    get_settings.cache_clear()
    monkeypatch.setattr(client.app.state.gate, "moderate", lambda *a: pytest.fail("the gate must not run"))
    res = post(client, "post", image("fashion"), image("fashion"), image("fashion"))
    assert (res.status_code, res.json()["error"]["code"], res.json()["error"]["details"]) == (413, "file_too_large", {"max_bytes": 2000})
    assert int(res.request.headers["content-length"]) > 2000


def test_a_declared_length_over_the_cap_is_answered_without_reading_a_byte(monkeypatch):
    monkeypatch.setenv("MAX_REQUEST_BYTES", "2000")
    get_settings.cache_clear()
    sent = []

    async def nothing(*_):
        pytest.fail("nothing may be read or run")

    async def send(message):
        sent.append(message)

    scope = {"type": "http", "path": "/v1/moderate", "method": "POST", "headers": [(b"content-length", b"5000")]}
    asyncio.run(BodyLimit(nothing)(scope, nothing, send))
    assert sent[0]["status"] == 413 and b"file_too_large" in sent[1]["body"]


def test_a_body_that_sends_more_than_the_request_cap_without_a_length_is_stopped(client, monkeypatch):
    monkeypatch.setenv("MAX_REQUEST_BYTES", "2000")
    get_settings.cache_clear()
    monkeypatch.setattr(client.app.state.gate, "moderate", lambda *a: pytest.fail("the gate must not run"))
    sent = []

    def chunks():
        for _ in range(100):  # 100 x 100 bytes, no Content-Length: chunked
            sent.append(1)
            yield b"x" * 100

    res = client.post("/v1/moderate", content=chunks(), headers={"Content-Type": "multipart/form-data; boundary=x"})
    assert res.request.headers.get("content-length") is None
    assert (res.status_code, res.json()["error"]["code"]) == (413, "file_too_large")


def test_a_body_under_the_request_cap_is_judged(client, monkeypatch):
    monkeypatch.setenv("MAX_REQUEST_BYTES", str(1 << 20))
    get_settings.cache_clear()
    assert post(client, "post", image("fashion")).status_code == 200


class TestCloudRunAuth:
    @pytest.fixture(autouse=True)
    def cloud(self, monkeypatch):
        monkeypatch.setenv("K_SERVICE", "apparule-api-moderation")
        get_settings.cache_clear()

    def test_unconfigured_refuses_every_call(self, client):
        res = post(client, "post", image("fashion"))
        assert (res.status_code, res.json()["error"]["code"]) == (503, "unavailable")

    def configure(self, monkeypatch, client, claims=None, fail=False):
        monkeypatch.setenv("INTERNAL_AUDIENCE", "https://moderation.example")
        monkeypatch.setenv("INTERNAL_INVOKERS", "uploads@example.iam")
        get_settings.cache_clear()

        def verify(token, audience):
            assert audience == "https://moderation.example"
            if fail:
                raise ValueError("bad")
            return claims or {"email": "uploads@example.iam", "email_verified": True}

        client.app.state.verify = verify

    def test_token_rules(self, client, monkeypatch):
        self.configure(monkeypatch, client)
        assert post(client, "post", image("fashion")).status_code == 401
        assert post(client, "post", image("fashion"), headers={"Authorization": "Bearer t"}).status_code == 200

    def test_wrong_caller_and_bad_token(self, client, monkeypatch):
        self.configure(monkeypatch, client, claims={"email": "someone@else", "email_verified": True})
        assert post(client, "post", image("fashion"), headers={"Authorization": "Bearer t"}).status_code == 403
        self.configure(monkeypatch, client, fail=True)
        assert post(client, "post", image("fashion"), headers={"Authorization": "Bearer t"}).status_code == 401
        self.configure(monkeypatch, client, claims={"email": "uploads@example.iam", "email_verified": False})
        assert post(client, "post", image("fashion"), headers={"Authorization": "Bearer t"}).status_code == 403
