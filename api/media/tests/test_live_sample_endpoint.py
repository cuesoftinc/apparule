"""POST /internal/live/sample: who may ask, what it takes, what it answers."""

from fastapi import FastAPI
from fastapi.testclient import TestClient

from live.endpoint import Sampling, router

STREAM = "6f1c1d52-8f0e-4a39-9d2b-1f7e2b0c5a11"
AUD = "https://apparule-api-media.example.run.app"
OK = "apparule-live-provider@p.iam.gserviceaccount.com"


class Gate:
    def __init__(self, verdicts):
        self.verdicts, self.calls = list(verdicts), 0

    async def check(self, frame: bytes) -> dict:
        self.calls += 1
        return self.verdicts.pop(0)


def app(store, gate, frames, window=1000.0):
    seen = []

    def grabber_for(manifest):
        seen.append(manifest)

        async def grab():
            return frames.pop(0) if frames else b"f"

        return grab

    sampling = Sampling(store=store, prefix="apparule/test", gate=gate, grabber_for=grabber_for, frame_seconds=0.001, silence_seconds=60, default_window=window)
    api = FastAPI()
    api.include_router(router(sampling, AUD, [OK], verify=lambda token, audience: {"email_verified": True, "email": token}))
    return TestClient(api), seen


def post(client, who=OK, **body):
    return client.post(
        "/internal/live/sample", json={"stream_id": STREAM, "manifest": "https://cdn.example/s/video.m3u8", **body}, headers={"Authorization": f"Bearer {who}"} if who else {}
    )


def test_an_unsafe_frame_answers_with_the_cut_and_the_decision(store):
    gate = Gate([{"outcome": "allowed"}, {"outcome": "refused_unsafe", "decision_id": "d-2"}])
    client, seen = app(store, gate, [b"a", b"b", b"c"])
    out = post(client)
    assert out.status_code == 200 and out.json() == {"cut": "unsafe_frame", "frame_decision_id": "d-2", "judged": 2, "grab_failures": 0, "gate_failures": 0}
    assert gate.calls == 2 and seen == ["https://cdn.example/s/video.m3u8"]
    assert len(store.objects) == 2  # both scored frames are kept for staff


def test_a_window_with_nothing_wrong_answers_no_cut(store):
    gate = Gate([{"outcome": "allowed"}] * 50)
    client, _ = app(store, gate, [], window=0.02)
    body = post(client, window_seconds=0.02).json()
    assert (body["cut"], body["frame_decision_id"]) == (None, None) and body["judged"] > 0


def test_a_window_that_judged_nothing_says_so_and_a_long_unreadable_picture_cuts(store):
    def grabber_for(manifest):
        async def grab():
            return None  # a protected or unreadable playback address

        return grab

    sampling = Sampling(store=store, prefix="apparule/test", gate=Gate([]), grabber_for=grabber_for, frame_seconds=0.001, silence_seconds=0.05, default_window=1000.0)
    api = FastAPI()
    api.include_router(router(sampling, AUD, [OK], verify=lambda token, audience: {"email_verified": True, "email": token}))
    out = post(TestClient(api))
    assert out.json()["cut"] == "frame_unreadable"
    assert out.json()["judged"] == 0 and out.json()["grab_failures"] > 0 and out.json()["gate_failures"] == 0


def test_only_the_live_provider_may_ask_and_only_for_an_http_manifest(store):
    client, _ = app(store, Gate([]), [])
    assert post(client, who=None).status_code == 401
    assert post(client, who="someone@else.example").status_code == 403
    assert post(client, manifest="file:///etc/passwd").status_code == 422
    assert post(client, manifest="rtmp://x/y/z").status_code == 422
    assert (
        client.post("/internal/live/sample", json={"stream_id": "not-an-id", "manifest": "https://x.example/a.m3u8"}, headers={"Authorization": f"Bearer {OK}"}).status_code == 422
    )
