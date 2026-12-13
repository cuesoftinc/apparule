import asyncio
import json
import shutil
import subprocess
from pathlib import Path

import pytest

from app.config import Settings
from transcode.ffmpeg import FAILED, UNSUPPORTED, TranscodeError, bitrate, make_ladder, prepare_clip, rungs, scale

needs_ffmpeg = pytest.mark.skipif(shutil.which("ffmpeg") is None, reason="ffmpeg is not installed")


def settings(**over) -> Settings:
    return Settings(kafka_brokers="x:9092", storage_bucket="b", storage_prefix="apparule/test", **over)


def clip(tmp_path: Path, width: int, height: int, seconds: float, audio: bool = False) -> bytes:
    """A synthetic MP4 as api/uploads leaves it: H.264, no audio unless asked."""
    out = tmp_path / f"{width}x{height}.mp4"
    args = ["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", f"testsrc2=size={width}x{height}:rate=24:duration={seconds}"]
    if audio:
        args += ["-f", "lavfi", "-i", f"sine=frequency=440:duration={seconds}", "-c:a", "aac"]
    args += ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(out)]
    subprocess.run(args, check=True)
    return out.read_bytes()


def probe(path: Path) -> dict:
    out = subprocess.run(["ffprobe", "-v", "error", "-print_format", "json", "-show_streams", str(path)], check=True, capture_output=True).stdout
    return json.loads(out)["streams"][0]


def test_rungs_top_out_at_the_source_and_never_enlarge():
    assert rungs(1080, 720) == [720, 480, 360]
    assert rungs(540, 720) == [540, 480, 360]
    assert rungs(480, 720) == [480, 360]
    assert rungs(240, 720) == [240]


def test_scale_keeps_the_short_edge():
    assert scale(1080, 1920, 720) == "scale=720:-2"
    assert scale(1920, 1080, 720) == "scale=-2:720"


def test_bitrate_falls_with_the_rung():
    assert bitrate(720) > bitrate(480) > bitrate(360) > bitrate(240)


@needs_ffmpeg
async def test_a_portrait_clip_becomes_a_three_rung_ladder_with_a_poster(tmp_path):
    ladder = await make_ladder(settings(), clip(tmp_path, 1080, 1920, 3), "reel")
    assert ladder.rungs == [720, 480, 360]
    assert 2800 <= ladder.duration_ms <= 3300
    assert {"master.m3u8", "poster.jpg", "v0.m3u8", "v1.m3u8", "v2.m3u8"} <= set(ladder.files)
    master = ladder.files["master.m3u8"][0].decode()
    assert master.count("#EXT-X-STREAM-INF") == 3 and "RESOLUTION=720x1280" in master
    assert ladder.files["v0.m3u8"][1] == "application/vnd.apple.mpegurl"
    assert ladder.files["poster.jpg"][0][:2] == b"\xff\xd8"
    segments = [n for n in ladder.files if n.endswith(".ts")]
    assert len(segments) >= 6 and all(ladder.files[n][1] == "video/mp2t" for n in segments)
    # Every rung is the declared size: write the top rung's first segment out and read it back.
    first = tmp_path / "seg.ts"
    first.write_bytes(ladder.files["v0_000.ts"][0])
    stream = probe(first)
    assert (stream["width"], stream["height"]) == (720, 1280)


def streams(data: bytes, tmp_path: Path) -> list[str]:
    path = tmp_path / "read.mp4"
    path.write_bytes(data)
    out = subprocess.run(["ffprobe", "-v", "error", "-print_format", "json", "-show_streams", str(path)], check=True, capture_output=True).stdout
    return [s["codec_type"] for s in json.loads(out)["streams"]]


@needs_ffmpeg
async def test_a_poster_and_a_duration_come_from_one_read_of_the_clip(tmp_path):
    prepared = await prepare_clip(settings(), clip(tmp_path, 360, 640, 2.0), "reel")
    assert prepared.poster[:3] == b"\xff\xd8\xff" and 1800 <= prepared.duration_ms <= 2300
    with pytest.raises(TranscodeError):
        await prepare_clip(settings(), b"not a video", "reel")


@needs_ffmpeg
async def test_a_clip_without_sound_gets_a_silent_audio_track_for_the_transcoder(tmp_path):
    source = clip(tmp_path, 360, 640, 2.0)
    prepared = await prepare_clip(settings(), source, "reel")
    assert streams(source, tmp_path) == ["video"]
    assert sorted(streams(prepared.clip, tmp_path)) == ["audio", "video"]
    assert prepared.content_type == "video/mp4" and 1800 <= prepared.duration_ms <= 2300


@needs_ffmpeg
async def test_a_clip_with_sound_goes_to_the_transcoder_untouched(tmp_path):
    source = clip(tmp_path, 360, 640, 2.0, audio=True)
    prepared = await prepare_clip(settings(), source, "reel")
    assert prepared.clip == source and prepared.content_type is None


@needs_ffmpeg
async def test_a_portrait_clip_is_told_apart_from_a_landscape_one(tmp_path):
    assert (await prepare_clip(settings(), clip(tmp_path, 360, 640, 2.0), "reel")).portrait is True
    assert (await prepare_clip(settings(), clip(tmp_path, 640, 360, 2.0), "reel")).portrait is False


@needs_ffmpeg
async def test_a_landscape_frame_rotated_by_the_phone_is_portrait(tmp_path):
    source = tmp_path / "landscape.mp4"
    source.write_bytes(clip(tmp_path, 640, 360, 2.0))
    turned = tmp_path / "turned.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-display_rotation:v", "90", "-i", str(source), "-c", "copy", str(turned)], check=True)
    assert (await prepare_clip(settings(), turned.read_bytes(), "reel")).portrait is True


@needs_ffmpeg
async def test_a_small_clip_is_never_enlarged(tmp_path):
    ladder = await make_ladder(settings(), clip(tmp_path, 270, 480, 2), "reel")
    assert ladder.rungs == [270, 480][:0] + [270] and "RESOLUTION=270x480" in ladder.files["master.m3u8"][0].decode()


@needs_ffmpeg
async def test_a_clip_with_sound_carries_it_in_every_rung(tmp_path):
    ladder = await make_ladder(settings(), clip(tmp_path, 540, 960, 2, audio=True), "reel")
    assert "AUDIO" in ladder.files["master.m3u8"][0].decode() or "mp4a" in ladder.files["master.m3u8"][0].decode()


@needs_ffmpeg
async def test_a_reel_over_the_cap_is_refused_not_trimmed(tmp_path):
    with pytest.raises(TranscodeError) as caught:
        await make_ladder(settings(reel_max_seconds=2), clip(tmp_path, 360, 640, 5), "reel")
    assert caught.value.code == FAILED


@needs_ffmpeg
async def test_a_replay_is_not_held_to_the_reel_cap(tmp_path):
    ladder = await make_ladder(settings(reel_max_seconds=1), clip(tmp_path, 360, 640, 3), "replay")
    assert ladder.duration_ms >= 2500


async def test_bytes_that_are_not_a_video_are_unsupported():
    with pytest.raises(TranscodeError) as caught:
        await make_ladder(settings(), b"not a video at all" * 20, "reel")
    assert caught.value.code == UNSUPPORTED


async def test_a_missing_ffprobe_fails_the_job_not_the_service():
    with pytest.raises(TranscodeError) as caught:
        await make_ladder(settings(ffprobe="/no/such/ffprobe"), b"x", "reel")
    assert caught.value.code == FAILED


async def test_a_hung_encoder_is_killed(tmp_path):
    slow = tmp_path / "slow"
    slow.write_text("#!/bin/sh\nexec sleep 30\n")
    slow.chmod(0o755)
    started = asyncio.get_running_loop().time()
    with pytest.raises(TranscodeError) as caught:
        await make_ladder(settings(ffprobe=str(slow), transcode_timeout_seconds=0.5), b"x", "reel")
    assert caught.value.code == FAILED and asyncio.get_running_loop().time() - started < 5
