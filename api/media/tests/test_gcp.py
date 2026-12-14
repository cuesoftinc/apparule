import base64
import json

import httpx
import pytest
from fastapi import FastAPI
from pydantic import ValidationError

import transcode.gcp as gcp_module
from app.config import Settings
from kafka import topics
from storage import ObjectMissing
from tests.conftest import MemoryStore, example
from transcode.events import router
from transcode.ffmpeg import Prepared, TranscodeError
from transcode.gcp import GcpTranscoder, job_id_of
from transcode.worker import Worker

RAW, HLS = "apparule-raw", "apparule-hls"
PLAYLIST = "#EXTM3U\n#EXTINF:2.000,\nseg0.ts\n#EXT-X-ENDLIST\n"


def settings(**extra) -> Settings:
    return Settings(
        kafka_brokers="x:9092",
        storage_bucket="apparule-local",
        storage_prefix="apparule/local",
        transcoder="gcp",
        transcoder_raw_bucket=RAW,
        transcoder_hls_bucket=HLS,
        internal_audience="https://media.test",
        transcoder_push_account="push@p.iam.gserviceaccount.com",
        **extra,
    )


class Sent:
    def __init__(self):
        self.messages: list[tuple[str, str, dict, str | None]] = []

    async def send(self, event, key, data, request_id=None):
        self.messages.append((event, key, data, request_id))


class Api:
    def __init__(self, job: dict | None = None):
        self.created: list[tuple[str, str, str, dict]] = []
        self.job = job or {}

    async def create_job(self, template_id, input_uri, output_uri, labels):
        self.created.append((template_id, input_uri, output_uri, labels))
        return "projects/p/locations/l/jobs/j1"

    async def get_job(self, name):
        return self.job


class Blobs:
    def __init__(self):
        self.objects: dict[tuple[str, str], bytes] = {}
        self.copies: list[tuple[str, str, str, str]] = []

    async def get(self, bucket, key):
        return self.objects[(bucket, key)]

    async def put(self, bucket, key, data, content_type):
        self.objects[(bucket, key)] = data

    async def list(self, bucket, prefix):
        return sorted(k for b, k in self.objects if b == bucket and k.startswith(prefix))

    async def copy(self, src_bucket, src_key, dst_bucket, dst_key):
        self.copies.append((src_bucket, src_key, dst_bucket, dst_key))


class Store(MemoryStore):
    async def get(self, key):
        if key not in self.objects:
            raise ObjectMissing(key)
        return self.objects[key]


def request() -> dict:
    return example("media.transcode_requested")["data"]


def build(api=None, blobs=None, store=None, **extra):
    api, blobs, store, sent = api or Api(), blobs or Blobs(), store or Store(), Sent()
    gcp = GcpTranscoder(settings(**extra), api, blobs, store, sent)
    return gcp, api, blobs, store, sent


def finished_ladder(blobs: Blobs, job_id: str, master=True):
    base = f"apparule/local/{job_id}/"
    files = {"hls-720.m3u8": PLAYLIST.encode(), "hls-480.m3u8": b"x", "seg0.ts": b"ts"}
    if master:
        files["master.m3u8"] = b"#EXTM3U"
    for name, data in files.items():
        blobs.objects[(HLS, base + name)] = data


@pytest.fixture(autouse=True)
def still(monkeypatch):
    """What ffmpeg reads from the clip: the poster, the duration, the clip with sound and its orientation."""

    async def fake(_settings, clip, _purpose):
        return Prepared(b"\xff\xd8\xff-still", 3250, clip, None, False)

    monkeypatch.setattr(gcp_module, "prepare_clip", fake)


def test_a_push_body_names_its_job():
    data = base64.b64encode(json.dumps({"job": {"name": "projects/p/locations/l/jobs/j1", "state": "SUCCEEDED"}}).encode()).decode()
    assert job_id_of({"message": {"data": data}}) == "projects/p/locations/l/jobs/j1"
    assert job_id_of({"message": {"data": "!!"}}) is None
    assert job_id_of({}) is None


def test_gcp_needs_its_buckets_and_its_push_identity():
    with pytest.raises(ValidationError, match="TRANSCODER_RAW_BUCKET"):
        Settings(kafka_brokers="x", storage_bucket="b", storage_prefix="p", transcoder="gcp")
    assert Settings(kafka_brokers="x", storage_bucket="b", storage_prefix="p").transcoder == "ffmpeg"


async def test_a_request_copies_the_clip_to_raw_and_starts_a_job_from_the_template(store):
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    gcp, api, blobs, _, sent = build(store=store)
    worker = Worker(settings(), store, sent, gcp=gcp)
    await worker.on_request(msg, "req-1")
    [(template, input_uri, output_uri, labels)] = api.created
    job = msg["job_id"]
    assert template == "apparule-hls"
    assert input_uri == f"gs://{RAW}/apparule/local/{job}/source" and output_uri == f"gs://{HLS}/apparule/local/{job}/"
    assert labels == {"job_id": job, "post_id": msg["post_id"], "purpose": msg["purpose"], "duration_ms": "3250", "request_id": "req-1"}
    assert blobs.objects[(RAW, f"apparule/local/{job}/source")] == b"clip"
    assert store.objects[f"apparule/local/media/video/{msg['post_id']}/poster.jpg"] == b"\xff\xd8\xff-still"
    assert sent.messages == []


async def test_the_chosen_cover_is_the_poster(store):
    msg = request()
    out = f"apparule/local/media/video/{msg['post_id']}/"
    msg["source"]["poster"] = {"bucket": store.bucket, "key": out + "upload-poster.jpg", "content_type": "image/jpeg"}
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    store.objects[out + "upload-poster.jpg"] = b"\xff\xd8\xff-cover"
    gcp, *_ = build(store=store)
    await Worker(settings(), store, Sent(), gcp=gcp).on_request(msg, None)
    assert store.objects[out + "poster.jpg"] == b"\xff\xd8\xff-cover"


async def test_an_unreadable_clip_answers_failed_and_starts_no_job(store, monkeypatch):
    async def broken(*_):
        raise TranscodeError("unsupported_codec", "no video stream")

    monkeypatch.setattr(gcp_module, "prepare_clip", broken)
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    gcp, api, _, _, _ = build()
    sent = Sent()
    await Worker(settings(), store, sent, gcp=gcp).on_request(msg, None)
    assert api.created == [] and sent.messages[0][2]["error_code"] == "unsupported_codec"


async def test_a_source_outside_the_environment_never_reaches_the_transcoder(store):
    msg = request()
    msg["source"]["object"]["key"] = "other/tmp/reel/x"
    gcp, api, _, _, _ = build()
    sent = Sent()
    await Worker(settings(), store, sent, gcp=gcp).on_request(msg, None)
    assert api.created == [] and sent.messages[0][2]["state"] == "failed"


async def test_a_succeeded_job_copies_the_ladder_and_answers_ready(contract):
    msg = request()
    job, post = msg["job_id"], msg["post_id"]
    blobs = Blobs()
    finished_ladder(blobs, job)
    api = Api({"state": "SUCCEEDED", "labels": {"job_id": job, "post_id": post, "request_id": "req-1", "duration_ms": "3250"}})
    gcp, _, _, store, sent = build(api, blobs)
    await gcp.on_job("projects/p/locations/l/jobs/j1")
    out = f"apparule/local/media/video/{post}/"
    copied = {dst_key.removeprefix(out) for _, _, bucket, dst_key in blobs.copies if bucket == "apparule-local"}
    assert copied == {"master.m3u8", "hls-720.m3u8", "hls-480.m3u8", "seg0.ts"}
    [(event, key, data, request_id)] = sent.messages
    assert (event, key, request_id) == (topics.TRANSCODE_RESULT, job, "req-1")
    contract.validate_data(topics.TRANSCODE_RESULT, data)
    assert data["state"] == "ready" and data["hls_prefix"] == out and data["duration_ms"] == 3250
    assert data["poster"] == {"bucket": "apparule-local", "key": out + "poster.jpg", "content_type": "image/jpeg"}


async def test_a_running_job_answers_nothing():
    gcp, _, _, _, sent = build(Api({"state": "RUNNING", "labels": {"job_id": "a", "post_id": "b"}}))
    await gcp.on_job("n")
    assert sent.messages == []


async def test_a_ladder_without_a_master_answers_failed():
    msg = request()
    blobs = Blobs()
    finished_ladder(blobs, msg["job_id"], master=False)
    gcp, _, _, _, sent = build(Api({"state": "SUCCEEDED", "labels": {"job_id": msg["job_id"], "post_id": msg["post_id"], "duration_ms": "1000"}}), blobs)
    await gcp.on_job("n")
    assert sent.messages[0][2] == {"job_id": msg["job_id"], "post_id": msg["post_id"], "state": "failed", "error_code": "transcode_failed"}


@pytest.mark.parametrize(("error", "code"), [({"message": "Unsupported video codec"}, "unsupported_codec"), ({"message": "internal"}, "transcode_failed")])
async def test_a_failed_job_answers_failed_with_a_code(error, code):
    gcp, _, _, _, sent = build(Api({"state": "FAILED", "error": error, "labels": {"job_id": "a", "post_id": "b", "request_id": "r"}}))
    await gcp.on_job("n")
    [(_, _, data, request_id)] = sent.messages
    assert data["state"] == "failed" and data["error_code"] == code and request_id == "r"


def app_with(gcp, verify) -> FastAPI:
    app = FastAPI()
    app.include_router(router)
    app.state.gcp = gcp
    app.state.verify_push = verify
    return app


async def push(app, token: str | None, body: dict) -> httpx.Response:
    headers = {"authorization": f"Bearer {token}"} if token else {}
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        return await client.post("/internal/transcoder/events", json=body, headers=headers)


class Spy:
    def __init__(self):
        self.names: list[str] = []

    async def on_job(self, name):
        self.names.append(name)


def body(name="projects/p/locations/l/jobs/j1") -> dict:
    return {"message": {"data": base64.b64encode(json.dumps({"job": {"name": name}}).encode()).decode()}}


async def test_a_push_without_a_valid_token_is_refused():
    spy = Spy()
    app = app_with(spy, lambda token: token == "good")
    assert (await push(app, None, body())).status_code == 403
    assert (await push(app, "bad", body())).status_code == 403
    assert spy.names == []


async def test_a_push_with_the_right_token_reaches_the_job():
    spy = Spy()
    app = app_with(spy, lambda token: token == "good")
    assert (await push(app, "good", body())).status_code == 204
    assert spy.names == ["projects/p/locations/l/jobs/j1"]
    assert (await push(app, "good", {"message": {}})).status_code == 204
    assert len(spy.names) == 1


async def test_the_route_is_absent_without_the_gcp_adapter():
    app = FastAPI()
    app.include_router(router)
    assert (await push(app, "good", body())).status_code == 404


async def test_a_portrait_clip_starts_its_job_from_the_portrait_template(store, monkeypatch):
    async def portrait(_settings, clip, _purpose):
        return Prepared(b"\xff\xd8\xff-still", 3250, clip, None, True)

    monkeypatch.setattr(gcp_module, "prepare_clip", portrait)
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    gcp, api, *_ = build(store=store, transcoder_template_portrait="apparule-hls-portrait")
    await Worker(settings(transcoder_template_portrait="apparule-hls-portrait"), store, Sent(), gcp=gcp).on_request(msg, None)
    assert api.created[0][0] == "apparule-hls-portrait"


async def test_a_portrait_clip_keeps_the_landscape_template_until_a_portrait_one_is_named(store, monkeypatch):
    async def portrait(_settings, clip, _purpose):
        return Prepared(b"\xff\xd8\xff-still", 3250, clip, None, True)

    monkeypatch.setattr(gcp_module, "prepare_clip", portrait)
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    gcp, api, *_ = build(store=store)
    await Worker(settings(), store, Sent(), gcp=gcp).on_request(msg, None)
    assert api.created[0][0] == "apparule-hls"


async def test_the_clip_with_a_silent_track_is_the_one_copied_to_raw(store, monkeypatch):
    async def silent(_settings, _clip, _purpose):
        return Prepared(b"\xff\xd8\xff-still", 3250, b"clip-with-silence", "video/mp4", False)

    monkeypatch.setattr(gcp_module, "prepare_clip", silent)
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    gcp, api, blobs, *_ = build(store=store)
    await Worker(settings(), store, Sent(), gcp=gcp).on_request(msg, None)
    assert blobs.objects[(RAW, f"apparule/local/{msg['job_id']}/source")] == b"clip-with-silence"


def test_a_clip_of_1080_or_more_takes_the_template_with_the_1080_rung():
    from transcode.gcp import template_for

    named = settings(
        transcoder_template="r2-landscape",
        transcoder_template_portrait="r2-portrait",
        transcoder_template_hd="r2-landscape-1080",
        transcoder_template_portrait_hd="r2-portrait-1080",
    )

    def clip(portrait: bool, short: int) -> Prepared:
        return Prepared(b"", 1000, b"", None, portrait, short)

    assert template_for(named, clip(True, 1080)) == "r2-portrait-1080"
    assert template_for(named, clip(True, 720)) == "r2-portrait"
    assert template_for(named, clip(False, 2160)) == "r2-landscape-1080"
    assert template_for(named, clip(False, 1079)) == "r2-landscape"
    # Without HD templates every clip keeps its shape's template.
    assert template_for(settings(transcoder_template_portrait="p"), clip(True, 1080)) == "p"


class MissingTemplates(Api):
    """The Transcoder before cuesoft-iac applies the r2 templates: a job from any of `missing` is NOT_FOUND."""

    def __init__(self, missing: set[str]):
        super().__init__()
        self.missing = missing
        self.tried: list[str] = []

    async def create_job(self, template_id, input_uri, output_uri, labels):
        self.tried.append(template_id)
        if template_id in self.missing:
            raise gcp_module.TemplateMissing(template_id)
        return await super().create_job(template_id, input_uri, output_uri, labels)


R2 = {
    "transcoder_template": "apparule-hls-r2-landscape",
    "transcoder_template_portrait": "apparule-hls-r2-portrait",
    "transcoder_template_hd": "apparule-hls-r2-landscape-1080",
    "transcoder_template_portrait_hd": "apparule-hls-r2-portrait-1080",
}


async def submit_with(store, monkeypatch, api, portrait: bool, short_edge: int):
    async def prepared(_settings, clip, _purpose):
        return Prepared(b"\xff\xd8\xff-still", 3250, clip, None, portrait, short_edge)

    monkeypatch.setattr(gcp_module, "prepare_clip", prepared)
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    gcp, *_ = build(api=api, store=store, **R2)
    sent = Sent()
    await Worker(settings(**R2), store, sent, gcp=gcp).on_request(msg, None)
    return sent


@pytest.mark.parametrize(
    ("portrait", "short_edge", "expected"),
    [(True, 1080, "apparule-hls-portrait"), (False, 1080, "apparule-hls-landscape"), (True, 720, "apparule-hls-portrait")],
)
async def test_a_job_falls_back_to_the_production_template_while_the_r2_ones_are_missing(store, monkeypatch, caplog, portrait, short_edge, expected):
    api = MissingTemplates(set(R2.values()))
    sent = await submit_with(store, monkeypatch, api, portrait, short_edge)
    assert [c[0] for c in api.created] == [expected]
    assert not [m for m in sent.messages if m[2].get("state") == "failed"]
    assert "transcode template missing" in caplog.text


async def test_a_missing_1080_template_falls_back_to_the_r2_one_of_the_same_shape(store, monkeypatch):
    api = MissingTemplates({"apparule-hls-r2-portrait-1080"})
    await submit_with(store, monkeypatch, api, True, 1080)
    assert api.tried == ["apparule-hls-r2-portrait-1080", "apparule-hls-r2-portrait"]
    assert api.created[0][0] == "apparule-hls-r2-portrait"


def test_the_rest_api_reads_not_found_as_a_missing_template():
    class Response:
        def __init__(self, status: int, body: dict):
            self.status_code, self._body = status, body

        def json(self):
            return self._body

        def raise_for_status(self):
            if self.status_code >= 400:
                raise RuntimeError(self.status_code)

    class Session:
        def __init__(self, response):
            self.response = response

        def post(self, *_args, **_kwargs):
            return self.response

    async def create(response):
        api = gcp_module.RestTranscoderApi("p", "l", session=Session(response))
        return await api.create_job("apparule-hls-r2-landscape", "gs://a/b", "gs://c/d/", {})

    import asyncio

    for missing in (
        Response(404, {"error": {"status": "NOT_FOUND", "message": "Job template not found"}}),
        Response(400, {"error": {"status": "INVALID_ARGUMENT", "message": "The job template apparule-hls-r2-landscape does not exist"}}),
    ):
        with pytest.raises(gcp_module.TemplateMissing):
            asyncio.run(create(missing))
    with pytest.raises(RuntimeError):
        asyncio.run(create(Response(403, {"error": {"status": "PERMISSION_DENIED"}})))
    assert asyncio.run(create(Response(200, {"name": "projects/p/locations/l/jobs/j"}))) == "projects/p/locations/l/jobs/j"
