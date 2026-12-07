import shutil
import subprocess

import pytest

from app.config import Settings
from kafka import topics
from tests.conftest import example
from transcode.ffmpeg import FAILED, Ladder, TranscodeError
from transcode.worker import Worker

needs_ffmpeg = pytest.mark.skipif(shutil.which("ffmpeg") is None, reason="ffmpeg is not installed")


class Sent:
    def __init__(self):
        self.messages: list[tuple[str, str, dict, str | None]] = []

    async def send(self, event, key, data, request_id=None):
        self.messages.append((event, key, data, request_id))


def settings() -> Settings:
    return Settings(kafka_brokers="x:9092", storage_bucket="apparule-local", storage_prefix="apparule/local")


def request() -> dict:
    return example("media.transcode_requested")["data"]


async def ladder_of(_settings, _clip, _purpose) -> Ladder:
    files = {"master.m3u8": (b"#EXTM3U", "application/vnd.apple.mpegurl"), "poster.jpg": (b"\xff\xd8", "image/jpeg"), "v0_000.ts": (b"ts", "video/mp2t")}
    return Ladder(files, [720, 480, 360], 3000, "run-1")


async def test_a_ready_job_writes_the_ladder_and_answers_ready(contract, store):
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    sent = Sent()
    await Worker(settings(), store, sent, ladder_of).on_request(msg, "req-1")
    prefix = msg["output_prefix"]
    assert sorted(k.removeprefix(prefix) for k in store.objects if k.startswith(prefix)) == ["master.m3u8", "poster.jpg", "v0_000.ts"]
    assert store.types[prefix + "master.m3u8"] == "application/vnd.apple.mpegurl"
    [(event, key, data, request_id)] = sent.messages
    assert (event, key, request_id) == (topics.TRANSCODE_RESULT, msg["job_id"], "req-1")
    contract.validate_data(topics.TRANSCODE_RESULT, data)
    assert data["state"] == "ready" and data["hls_prefix"] == prefix and data["poster"]["key"] == prefix + "poster.jpg"
    assert data["duration_ms"] == 3000


async def test_an_upload_in_tmp_of_a_clip_kind_is_a_source(contract, store):
    msg = request()
    msg["source"]["object"]["key"] = "apparule/local/tmp/reel/t/ticket/0.mp4"
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    sent = Sent()
    await Worker(settings(), store, sent, ladder_of).on_request(msg, None)
    assert sent.messages[0][2]["state"] == "ready"


async def test_a_replay_reads_its_live_recording_and_a_reel_may_not(contract, store):
    msg = request()
    msg["purpose"] = "replay"
    msg["source"]["object"]["key"] = "apparule/local/live/00000000-0000-4000-8000-000000000009/recording.mp4"
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    sent = Sent()
    await Worker(settings(), store, sent, ladder_of).on_request(msg, None)
    assert sent.messages[0][2]["state"] == "ready"
    msg["purpose"] = "reel"
    await Worker(settings(), store, sent, ladder_of).on_request(msg, None)
    assert sent.messages[1][2]["state"] == "failed"


async def test_the_output_prefix_defaults_under_the_environment(contract, store):
    msg = request()
    del msg["output_prefix"]
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    sent = Sent()
    await Worker(settings(), store, sent, ladder_of).on_request(msg, None)
    assert sent.messages[0][2]["hls_prefix"] == f"apparule/local/media/video/{msg['post_id']}/"


async def test_a_clip_that_cannot_be_transcoded_answers_failed_with_its_code(contract, store):
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = b"clip"

    async def broken(*_):
        raise TranscodeError(FAILED, "no")

    sent = Sent()
    await Worker(settings(), store, sent, broken).on_request(msg, "req-1")
    data = sent.messages[0][2]
    contract.validate_data(topics.TRANSCODE_RESULT, data)
    assert data["state"] == "failed" and data["error_code"] == "transcode_failed"
    assert not [k for k in store.objects if "/media/video/" in k]


@pytest.mark.parametrize(
    "edit",
    [
        lambda m: m["source"]["object"].update(bucket="someone-elses"),
        lambda m: m["source"]["object"].update(key="other/env/tmp/x.mp4"),
        lambda m: m["source"]["object"].update(key="apparule/local/../secret.mp4"),
        lambda m: m.update(output_prefix="apparule/local/tmp/"),
        lambda m: m.update(output_prefix="apparule/local/media/video/../x/"),
        lambda m: m["source"]["object"].update(key="apparule/local/tmp/attachment/t/0.mp4"),
        lambda m: m["source"]["object"].update(key="apparule/local/media/source/00000000-0000-4000-8000-000000000001/0.mp4"),
        lambda m: m["source"]["object"].update(key="apparule/local/media/video/someone/0.mp4"),
        lambda m: m.update(output_prefix="apparule/local/media/video/00000000-0000-4000-8000-000000000001/"),
        lambda m: m.update(post_id="not-a-uuid"),
    ],
)
async def test_a_request_outside_this_environment_is_refused_unread(contract, store, edit):
    msg = request()
    edit(msg)
    sent = Sent()
    await Worker(settings(), store, sent, ladder_of).on_request(msg, None)
    assert sent.messages[0][2]["state"] == "failed"
    assert store.objects == {}


async def test_a_job_that_keeps_failing_on_storage_answers_provider_unavailable(contract, store):
    sent = Sent()
    await Worker(settings(), store, sent, ladder_of).on_failure(topics.TRANSCODE_REQUESTED, request(), "req-1")
    data = sent.messages[0][2]
    contract.validate_data(topics.TRANSCODE_RESULT, data)
    assert data["error_code"] == "provider_unavailable"


@needs_ffmpeg
async def test_a_real_clip_goes_through_the_whole_worker(contract, store, tmp_path):
    from transcode.ffmpeg import make_ladder

    src = tmp_path / "c.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=360x640:rate=24:duration=2", "-c:v", "libx264", "-pix_fmt", "yuv420p", str(src)], check=True)
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = src.read_bytes()
    sent = Sent()
    await Worker(settings(), store, sent, make_ladder).on_request(msg, "req-1")
    data = sent.messages[0][2]
    contract.validate_data(topics.TRANSCODE_RESULT, data)
    assert data["state"] == "ready" and data["poster"]["key"] in store.objects


async def test_the_chosen_cover_replaces_the_ladders_own_poster(contract, store):
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    store.objects[msg["source"]["poster"]["key"]] = b"\xff\xd8\xffchosen"
    sent = Sent()
    await Worker(settings(), store, sent, ladder_of).on_request(msg, None)
    assert store.objects[msg["output_prefix"] + "poster.jpg"] == b"\xff\xd8\xffchosen"
    assert sent.messages[0][2]["state"] == "ready"


@pytest.mark.parametrize(
    "poster",
    [
        {"bucket": "apparule-local", "key": "apparule/local/tmp/reel/t/ticket/poster.jpg", "content_type": "image/jpeg"},
        {"bucket": "someone-elses", "key": "apparule/local/media/video/0d1e2f3a-4b5c-4d6e-8f70-81a2b3c4d5e6/upload-poster.jpg", "content_type": "image/jpeg"},
    ],
)
async def test_a_cover_outside_the_jobs_own_prefix_is_never_read(contract, store, poster):
    msg = request()
    msg["source"]["poster"] = poster
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    store.objects[poster["key"]] = b"\xff\xd8\xffother"
    sent = Sent()
    await Worker(settings(), store, sent, ladder_of).on_request(msg, None)
    assert store.objects[msg["output_prefix"] + "poster.jpg"] == b"\xff\xd8"


async def test_a_cover_that_is_not_a_jpeg_is_ignored(contract, store):
    msg = request()
    store.objects[msg["source"]["object"]["key"]] = b"clip"
    store.objects[msg["source"]["poster"]["key"]] = b"<html>"
    sent = Sent()
    await Worker(settings(), store, sent, ladder_of).on_request(msg, None)
    assert store.objects[msg["output_prefix"] + "poster.jpg"] == b"\xff\xd8"
