"""Video decoding fails closed: nothing a header says is believed, and a clip is judged whole or not at all."""

import json
import struct
import subprocess
import sys
import time
from fractions import Fraction
from pathlib import Path
from types import SimpleNamespace

import cv2
import numpy as np
import pytest

from app.config import Settings, policy_of
from classifier.fake import FakeClassifier
from gate import decode_worker, media
from gate.service import Gate, GateError
from tests.budgets import FAST, LARGE
from tests.images import claim, frame_chunks, h264_lie, image, mp4_at, pad_mdat, png_claiming, video


def asdict_limits() -> dict:
    return {
        "max_seconds": 120,
        "max_frames": 240,
        "sample_fps": 2.0,
        "max_cuts": 120,
        "max_lookalikes": 120,
        "cut_threshold": 2.0,
        "cut_adapt": 3.0,
        "cut_ceiling": 8.0,
        "cut_distinct": 3.0,
        "frame_edge": 512,
        "max_pixels": 2_073_600,
        "max_decoded_pixels": 6_000_000_000,
        "fps_jitter": 0.2,
    }


def gate_for(**overrides) -> Gate:
    settings = Settings(**overrides)
    return Gate(FakeClassifier(), policy_of(settings), settings)


def refused(clip: bytes, **overrides) -> GateError:
    with pytest.raises(GateError) as caught:
        gate_for(**overrides).moderate("video", [clip])
    return caught.value


def undecodable(clip: bytes, **overrides) -> None:
    error = refused(clip, **overrides)
    assert (error.status, error.code) == (422, "undecodable_image")


def decode(clip: bytes, **overrides) -> media.Frames:
    return media.decode_video(clip, policy_of(Settings(**overrides)))


def by_time(found: media.Frames) -> list:
    """The frames sampled by time: the cuts come after them and are extra."""
    return found.frames[: len(found.frames) - found.cuts]


# 10 s at 10 fps (100 frames); unsafe only in the second half.
HIDDEN = video(["fashion"] * 5 + ["nudity"] * 5)


def test_a_whole_clip_decodes_and_is_judged():
    verdict = gate_for().moderate("video", [HIDDEN])
    assert (verdict["outcome"], verdict["items"][0]["frames"]) == ("refused_unsafe", 20)


# Frame count: known, and exactly what decodes.


@pytest.mark.parametrize("claimed", [5, 99, 101, 1000])
def test_a_header_frame_count_that_is_not_the_decoded_count_is_refused(claimed):
    # Fewer would hide the tail from a sampler that believed it; one more or many more is a lie.
    clip = claim(HIDDEN, claimed)
    assert clip != HIDDEN
    undecodable(clip)


def test_a_clip_one_frame_short_of_what_its_header_says_names_the_counts():
    with pytest.raises(media.UnreadableMedia, match="says 101 frames and 100 decode"):
        decode(claim(HIDDEN, 101))


def test_a_header_claiming_more_frames_than_the_length_limit_allows_is_too_long():
    assert refused(claim(HIDDEN, 100_000)).code == "video_too_long"


def test_a_clip_that_does_not_say_how_many_frames_it_holds_is_refused():
    with pytest.raises(media.UnreadableMedia, match="how many frames"):
        decode(claim(HIDDEN, 0))


@pytest.mark.parametrize("keep", [0.3, 0.9, 0.999])
def test_a_truncated_mp4_is_refused(keep):
    undecodable(HIDDEN[: int(len(HIDDEN) * keep)])


def test_media_data_that_runs_past_the_last_frame_is_refused():
    # Frames the demuxer never reaches are what another player would show.
    padded = pad_mdat(HIDDEN, 4096)
    assert len(padded) == len(HIDDEN) + 4096
    with pytest.raises(media.UnreadableMedia, match="run to the end"):
        decode(padded)


def test_a_box_that_runs_past_the_file_is_refused():
    broken = bytearray(HIDDEN)
    struct.pack_into(">I", broken, 0, 10_000_000)
    with pytest.raises(media.UnreadableMedia):
        decode(bytes(broken))


def _damaged(which: int) -> bytes:
    clip = bytearray(video(["fashion"] * 4))
    offset, size = frame_chunks(bytes(clip))[which]
    clip[offset : offset + size] = bytes([0x13]) * size
    return bytes(clip)


@pytest.mark.parametrize("which", [0, 5, 39])
def test_an_unreadable_frame_refuses_the_clip(which):
    undecodable(_damaged(which))


# Length and frame spacing: from the presentation timestamps.

CONSTANT = list(range(0, 3000, 100))  # 30 frames at 10 fps


def test_a_constant_rate_mp4_with_timestamps_decodes():
    assert len(by_time(decode(mp4_at(CONSTANT)))) == 6  # 3 s, two samples a second


def test_the_length_is_the_span_of_the_timestamps():
    clip = mp4_at(list(range(0, 13_000, 1000)))  # 13 frames, 1 per second: 13 s
    assert refused(clip, video_max_seconds=10).code == "video_too_long"
    assert len(by_time(decode(clip, video_max_seconds=13))) == 13  # two a second would be 26: never more than there are frames


def test_a_variable_frame_rate_is_refused():
    # Dense frames then one long gap: sampling by index would see a different clip.
    clip = mp4_at([0, 100, 200, 300, 400, 500, 600, 5000, 5100, 5200, 5300])
    undecodable(clip)
    with pytest.raises(media.UnreadableMedia, match="not constant"):
        decode(clip)


def test_a_small_wobble_in_frame_spacing_is_allowed():
    wobble = [0, 100, 205, 300, 395, 500, 604, 700, 795, 900]  # within 20 % of 100 ms
    assert len(by_time(decode(mp4_at(wobble)))) == 2  # 1 s long: two samples
    assert refused(mp4_at(wobble), video_fps_jitter=0.01).code == "undecodable_image"


def test_a_clock_that_runs_too_fast_is_refused():
    clip = mp4_at(list(range(0, 400)))  # 400 frames in 0.4 s: 1000 fps
    undecodable(clip)


@pytest.mark.parametrize("stamps", [[0.0, 0.1, 0.1, 0.2], [0.0, 0.2, 0.1, 0.3], [0.0, -0.1, 0.1]])
def test_frame_timestamps_that_do_not_increase_are_refused(stamps):
    with pytest.raises(decode_worker.Refused, match="do not increase"):
        decode_worker.measure(stamps, {"fps_jitter": 0.9, "max_seconds": 120})


def test_more_than_one_stream_is_refused():
    with pytest.raises(media.UnreadableMedia, match="exactly one"):
        decode(mp4_at(CONSTANT, audio=True))


# Sampling by time: every slice of the clip, at a random point inside it.

LIMITS = {"sample_fps": 2.0, "max_frames": 240}


def test_each_slice_of_the_clip_gets_one_time_inside_it():
    for _ in range(20):
        found = decode_worker.sample_times(120.0, 1200, LIMITS)
        assert len(found) == 240  # two a second, the frame limit
        assert all(0.5 * i <= at < 0.5 * (i + 1) for i, at in enumerate(found))  # the whole length, nothing outside a slice


def test_the_frame_limit_widens_the_slices_of_a_longer_clip():
    found = decode_worker.sample_times(120.0, 1200, {**LIMITS, "max_frames": 12})
    assert len(found) == 12 and all(10 * i <= at < 10 * (i + 1) for i, at in enumerate(found))


def test_the_times_are_random_for_every_slice_and_every_clip():
    runs = [decode_worker.sample_times(120.0, 1200, LIMITS) for _ in range(20)]
    assert len({run[0] for run in runs}) > 10 and len({run[239] for run in runs}) > 10
    # drawn separately for each slice, not one offset shared by all of them
    assert len({round(run[1] - 0.5 - run[0], 6) for run in runs}) > 10


def test_a_fixed_phase_puts_every_time_at_that_point_of_its_slice():
    assert decode_worker.sample_times(40.0, 400, {"sample_fps": 1.0, "max_frames": 4, "sample_phase": 0.5}) == [5.0, 15.0, 25.0, 35.0]
    assert decode_worker.sample_times(3.0, 30, {**LIMITS, "sample_fps": 1.0, "sample_phase": 0.0}) == [0.0, 1.0, 2.0]


def test_a_short_clip_is_sampled_twice_a_second_and_never_more_than_it_has_frames():
    assert len(decode_worker.sample_times(5.0, 50, LIMITS)) == 10
    assert len(decode_worker.sample_times(0.3, 3, LIMITS)) == 1
    assert len(decode_worker.sample_times(30.0, 4, LIMITS)) == 4


def test_a_stretch_of_a_second_always_holds_a_time():
    # A second is two 0.5 s slices: one lies wholly inside it, wherever it starts.
    for start in range(0, 1100):
        found = decode_worker.sample_times(120.0, 1200, LIMITS)
        assert any(start / 10 <= at < start / 10 + 1.0 for at in found)


def test_the_decoders_times_must_be_the_packets_times():
    assert decode_worker.same_times([0.0, 1.0, 2.0], [0.0, 1.00005, 2.0])
    assert not decode_worker.same_times([0.0, 1.0, 2.0], [0.0, 1.5, 2.0])  # a frame moved
    assert not decode_worker.same_times([0.0, 1.0], [0.0, 1.0, 2.0])  # a frame missing


def test_a_clip_whose_frames_come_out_at_other_times_than_its_packets_say_is_refused(tmp_path):
    path = tmp_path / "clip.bin"
    path.write_bytes(HIDDEN)
    limits = {**asdict_limits(), "sample_phase": 0.5}
    timeline, end = decode_worker._read_packets(str(path), media.MP4, limits)
    assert len(timeline) == 100
    decode_worker._decode(str(path), media.MP4, limits, timeline, end)  # the packets' own times pass
    moved = [t * 1.05 for t in timeline]  # a steady clock, but not the one the decoder reports
    with pytest.raises(decode_worker.Refused, match="timestamps of their packets"):
        decode_worker._decode(str(path), media.MP4, limits, moved, end)


def test_two_times_on_one_frame_take_the_next_free_frame():
    timeline = [0.0, 1.0, 2.0, 3.0]
    assert decode_worker.frames_at(timeline, [0.2, 0.9, 2.5]) == {0, 1, 2}
    assert decode_worker.frames_at(timeline, [3.5, 3.9]) == {3, 0}  # no later frame: wrap to the first free one
    assert decode_worker.frames_at(timeline, [1.0, 1.5, 1.9, 0.5]) == {0, 1, 2, 3}


def test_each_clip_is_decoded_by_one_child(monkeypatch):
    runs = []
    real = media.subprocess.run

    def counting(*args, **kwargs):
        runs.append(args[0])
        return real(*args, **kwargs)

    monkeypatch.setattr(media.subprocess, "run", counting)
    decode(HIDDEN)
    assert len(runs) == 1


# Budgets: pixels before decoding, decoded pixels, wall clock.


def test_a_frame_size_over_the_limit_is_refused_before_anything_decodes():
    # Every frame is damaged, so decoding would fail: the size check must come first.
    clip = bytearray(video(["fashion"] * 4))
    for offset, size in frame_chunks(bytes(clip))[1:]:
        clip[offset : offset + size] = bytes([0x13]) * size
    with pytest.raises(media.VideoTooLarge) as caught:
        decode(bytes(clip), video_max_pixels=96 * 64 - 1)
    assert caught.value.reason == "pixels"
    with pytest.raises(media.UnreadableMedia):  # at the limit it is let in and fails to decode
        decode(bytes(clip), video_max_pixels=96 * 64)


def test_the_gate_answers_a_too_large_frame_with_its_own_code():
    error = refused(HIDDEN, video_max_pixels=3000)
    assert (error.status, error.code, error.details["reason"]) == (422, "video_too_large", "pixels")


def test_total_decoded_pixels_are_capped():
    with pytest.raises(media.VideoTooLarge) as caught:
        decode(HIDDEN, video_max_decoded_pixels=96 * 64 * 9)
    assert caught.value.reason == "decoded_pixels"
    assert len(by_time(decode(HIDDEN, video_max_decoded_pixels=96 * 64 * 100))) == 20


def test_decoding_runs_under_a_wall_clock_deadline_and_the_child_is_killed(monkeypatch, tmp_path):
    slow = tmp_path / "slow.py"
    slow.write_text("import time\ntime.sleep(60)\n")
    monkeypatch.setattr(media, "WORKER", slow)
    started = time.monotonic()
    with pytest.raises(media.VideoTooLarge) as caught:
        decode(HIDDEN, video_decode_seconds=0.5)
    assert caught.value.reason == "deadline"
    assert time.monotonic() - started < 10
    error = refused(HIDDEN, video_decode_seconds=0.5)
    assert (error.status, error.code, error.details["reason"]) == (422, "video_too_large", "deadline")


def test_a_worker_that_dies_refuses_the_clip(monkeypatch, tmp_path):
    crash = tmp_path / "crash.py"
    crash.write_text("import os\nos._exit(139)\n")
    monkeypatch.setattr(media, "WORKER", crash)
    with pytest.raises(media.UnreadableMedia):
        decode(HIDDEN)


def _says(monkeypatch, tmp_path, body: str) -> str:
    """The message of a worker that refuses the clip with whatever `body` computes."""
    worker = tmp_path / "says.py"
    worker.write_text(f"import json, os, sys\nprint(json.dumps({{'ok': False, 'error': 'unreadable', 'message': {body}}}))\n")
    monkeypatch.setattr(media, "WORKER", worker)
    with pytest.raises(media.UnreadableMedia) as caught:
        decode(HIDDEN)
    return str(caught.value)


def test_the_child_gets_none_of_the_services_environment(monkeypatch, tmp_path):
    monkeypatch.setenv("GATE_TEST_SECRET", "hunter2")
    monkeypatch.setenv("DOPPLER_TOKEN", "dp.st.secret")
    seen = json.loads(_says(monkeypatch, tmp_path, "json.dumps(sorted(os.environ))"))
    assert not {"GATE_TEST_SECRET", "DOPPLER_TOKEN", "HOME"} & set(seen)
    assert set(seen) <= set(media.CHILD_ENV) | {"LC_CTYPE", "__CF_USER_TEXT_ENCODING"}  # macOS adds its own


def test_the_child_runs_in_isolated_mode(monkeypatch, tmp_path):
    # -I: no PYTHON* variables, no user site, and the current directory is not on the import path.
    assert _says(monkeypatch, tmp_path, "str(sys.flags.isolated)") == "1"


def packet(pos, size=100, pts=0):
    return SimpleNamespace(pos=pos, size=size, pts=pts, time_base=Fraction(1, 10))


def test_a_packet_that_runs_past_the_end_of_the_file_is_refused():
    with pytest.raises(decode_worker.Refused, match="runs past the end"):
        decode_worker.packet_times([packet(0), packet(950)], Fraction(1, 10), 5, 1000)
    # exactly up to the end is fine
    assert decode_worker.packet_times([packet(900)], Fraction(1, 10), 1, 1000) == ([0.0], 1000)


def test_packets_that_say_nothing_about_where_they_are_are_refused():
    with pytest.raises(decode_worker.Refused, match="no position"):
        decode_worker.packet_times([packet(None), packet(-1, pts=10)], Fraction(1, 10), 5, 1000)


def test_a_packet_without_a_timestamp_is_refused():
    with pytest.raises(decode_worker.Refused, match="no timestamp"):
        decode_worker.packet_times([packet(0), packet(100, pts=None)], Fraction(1, 10), 5, 1000)


def test_more_packets_than_the_header_says_frames_are_refused():
    with pytest.raises(decode_worker.Refused, match="more frames than it says"):
        decode_worker.packet_times([packet(0), packet(100, pts=1), packet(200, pts=2)], Fraction(1, 10), 2, 1000)


def test_packet_times_are_in_seconds_and_the_end_of_stream_flush_is_ignored():
    flush = SimpleNamespace(pos=None, size=0, pts=None, time_base=None)
    times, end = decode_worker.packet_times([packet(0, pts=0), packet(100, pts=15), flush], Fraction(1, 10), 2, 1000)
    assert (times, end) == ([0.0, 1.5], 200)


def test_a_requests_videos_share_one_deadline(monkeypatch, tmp_path):
    slow = tmp_path / "slow.py"
    slow.write_text("import time\ntime.sleep(60)\n")
    monkeypatch.setattr(media, "WORKER", slow)
    started = time.monotonic()
    error = refused(HIDDEN, request_deadline_seconds=0.5, video_decode_seconds=30, **FAST)
    assert (error.status, error.code, error.details["reason"]) == (422, "video_too_large", "deadline")
    assert time.monotonic() - started < 10  # killed at the request's 0.5 s, not the decode's 30 s


def test_no_child_is_started_when_the_request_has_no_time_left(monkeypatch):
    monkeypatch.setattr(media.subprocess, "run", lambda *a, **k: pytest.fail("a child was started"))
    with pytest.raises(media.VideoTooLarge) as caught:
        media.decode_video(HIDDEN, policy_of(Settings()), seconds_left=0.0)
    assert caught.value.reason == "deadline"


def test_the_decode_deadline_is_the_sooner_of_the_requests_and_the_decodes(monkeypatch):
    waits = []
    real = media.subprocess.run
    monkeypatch.setattr(media.subprocess, "run", lambda *a, **k: waits.append(k["timeout"]) or real(*a, **k))
    policy = policy_of(Settings(video_decode_seconds=20))
    media.decode_video(HIDDEN, policy, seconds_left=5.0)
    media.decode_video(HIDDEN, policy, seconds_left=50.0)
    media.decode_video(HIDDEN, policy)
    assert waits == [5.0, 20.0, 20.0]


def test_a_request_whose_files_add_up_past_the_cap_is_refused_whole():
    error = refused(HIDDEN, max_request_bytes=len(HIDDEN) - 1)
    assert (error.status, error.code) == (413, "file_too_large")


def test_the_work_directory_is_removed(monkeypatch):
    made = []
    real = media.tempfile.mkdtemp
    clips = [HIDDEN, _damaged(5)]
    monkeypatch.setattr(media.tempfile, "mkdtemp", lambda **kw: made.append(real(**kw)) or made[-1])
    decode(clips[0])
    with pytest.raises(media.UnreadableMedia):
        decode(clips[1])
    import os

    assert len(made) == 2 and not any(os.path.exists(path) for path in made)


# The demuxer is picked from the magic bytes and may open only the file.


def test_only_mp4_is_a_video():
    assert media.video_container(HIDDEN) == media.MP4
    others = (
        b"RIFF\x00\x00\x00\x00AVI LIST" + bytes(32),
        b"#EXTM3U\n#EXT-X-VERSION:3\nhttp://169.254.169.254/\n",
        b"ffconcat version 1.0\nfile /etc/passwd\n",
        b"\x1a\x45\xdf\xa3" + bytes(64),
        b"\x00\x00\x00\x18ftypheic" + bytes(16),
    )
    assert [media.sniff(other) for other in others] == [None] * 5


def test_a_playlist_is_not_followed_even_when_forced_through_the_worker(tmp_path):
    playlist = tmp_path / "list.bin"
    playlist.write_text("#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXTINF:1,\nfile:///etc/hosts\n#EXT-X-ENDLIST\n")
    import json
    import subprocess

    limits = {**asdict_limits(), "max_decoded_pixels": 10**9}
    done = subprocess.run([sys.executable, "-I", str(media.WORKER), str(playlist), media.MP4, str(tmp_path / "o.npz"), json.dumps(limits)], capture_output=True, check=False)
    answer = json.loads(done.stdout.decode().strip().splitlines()[-1])
    assert answer["ok"] is False and answer["error"] == "unreadable"


def test_ffmpeg_may_open_only_local_files_and_stops_at_the_first_error():
    options = decode_worker.open_options({"max_pixels": 1000})
    assert options["protocol_whitelist"] == "file"  # no http, tcp, hls, concat or crypto
    assert options["enable_drefs"] == "0"  # no external data references in the container
    assert options["err_detect"] == "explode"
    assert "max_pixels" not in options  # a format option cannot carry it: the decoder does
    assert decode_worker.codec_options({"max_pixels": 1000}) == {"max_pixels": "2000"}


def test_heif_stills_are_not_videos():
    heic = b"\x00\x00\x00\x18ftypheic" + b"\x00" * 16
    mp4_head = b"\x00\x00\x00\x18ftypisom" + b"\x00" * 16
    assert (media.sniff(heic), media.sniff(mp4_head)) == (None, "video")
    assert media.sniff(image("fashion")) == "image"


# A stream can name a picture size the header never did: the decoder refuses it before allocating the frame.


def test_a_picture_size_past_the_pixel_limit_in_the_stream_is_refused_before_it_is_allocated():
    # The header says 64 x 64 and passes; the second frame's own parameter sets say 4096 x 2304.
    with pytest.raises(media.UnreadableMedia, match="does not decode"):
        decode(h264_lie("64x64", "4096x2304"))
    # Just under twice the limit is let through to the exact check, which refuses it too.
    with pytest.raises(media.UnreadableMedia, match="frame size changes"):
        decode(h264_lie("64x64", "96x64"), video_max_pixels=64 * 64)
    with pytest.raises(media.UnreadableMedia, match="does not decode"):
        decode(h264_lie("64x64", "160x96"), video_max_pixels=64 * 64)
    assert refused(h264_lie("64x64", "4096x2304")).code == "undecodable_image"


def test_a_resolution_change_in_the_middle_of_a_clip_is_refused():
    with pytest.raises(media.UnreadableMedia, match="frame size changes"):
        decode(h264_lie("64x64", "96x64"))


def test_a_clip_at_the_pixel_limit_is_let_in_whatever_its_coded_size():
    # 1920 x 1080 H.264 is coded 1920 x 1088, a few percent over the limit.
    clip = h264_lie("1920x1080", "1920x1080")
    assert decode(clip).frames[0].shape == (288, 512, 3)  # scored at the frame edge, 16:9 kept


def test_an_mp4_with_no_media_data_box_is_refused():
    ftyp = b"\x00\x00\x00\x14ftypisom\x00\x00\x02\x00isom"
    free = b"\x00\x00\x00\x10free" + bytes(8)
    with pytest.raises(media.UnreadableMedia, match="no media data"):
        media._data_end(ftyp + free)
    assert media._data_end(HIDDEN) is not None


def test_the_decoding_child_is_capped_in_memory_where_the_platform_enforces_it():
    here = Path(__file__).resolve().parents[1]
    script = (
        "import sys, resource\n"
        "sys.path.insert(0, sys.argv[1])\n"
        "from gate import decode_worker\n"
        "used = int(open('/proc/self/statm').read().split()[0]) * 4096 if sys.platform == 'linux' else 0\n"
        "decode_worker.confine({'max_memory_bytes': used + (256 << 20)})\n"
        "try:\n"
        "    bytearray(768 << 20)\n"
        "    print('allowed')\n"
        "except MemoryError:\n"
        "    print('capped')\n"
    )
    done = subprocess.run([sys.executable, "-I", "-c", script, str(here)], capture_output=True, check=True, text=True)
    assert done.stdout.strip() == ("allowed" if sys.platform == "darwin" else "capped")
    # No cap asked for: nothing is set.
    unlimited = script.replace("used + (256 << 20)", "0")
    assert subprocess.run([sys.executable, "-I", "-c", unlimited, str(here)], capture_output=True, check=True, text=True).stdout.strip() == "allowed"


def test_the_decoded_pixel_budget_covers_the_longest_clip_the_gate_accepts():
    # api/uploads normalises to at most 30 fps and a 1280 px long edge (src/video/normalise-video.ts); a longer clip is refused before it decodes.
    settings = Settings()
    assert settings.video_max_decoded_pixels >= policy_of(settings).clip_seconds * 30 * 1280 * 1280
    assert settings.video_max_pixels >= 1280 * 1280


# Sampling cannot be predicted: where it starts is random, and every cut to a new picture is scored.

THUMB = np.zeros((16, 16, 3), np.int16)


def level(value: int) -> np.ndarray:
    return THUMB + value


def take(cuts: decode_worker.Cuts, value: int, by_clock: bool = False) -> bool:
    """One frame of a flat colour: its thumbnail and the picture it is scored as are both that colour."""
    return cuts.see(level(value), decode_worker.Lazy(lambda: np.full((8, 8, 3), value, np.uint8)), by_clock)


def test_the_first_frame_and_a_jump_to_a_new_picture_are_cuts_and_a_small_change_is_not():
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 0)
    assert take(cuts, 0)  # the first frame
    assert take(cuts, 5)  # next to a cut, so taken whatever it is (new on the thumbnail here)
    assert not take(cuts, 7)  # under the threshold and next to no cut
    assert take(cuts, 50)  # a jump
    assert cuts.cuts == 3  # the frame before the jump (7) is the same picture as the one kept at 5, so it is left out


def patched_frame(value: int) -> np.ndarray:
    picture = np.full((8, 8, 3), value, np.uint8)
    picture[:4, :4] = 250  # the same thumbnail as the plain frame, a different picture
    return picture


def see_picture(cuts: decode_worker.Cuts, value: int, picture: np.ndarray, by_clock: bool = False) -> bool:
    return cuts.see(level(value), decode_worker.Lazy(lambda: picture), by_clock)


def test_the_frame_after_a_cut_is_scored_when_it_is_not_the_same_picture():
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 1, 5)
    assert not see_picture(cuts, 0, np.full((8, 8, 3), 0, np.uint8), by_clock=True)  # the first frame, the clock's: a cut by default
    assert see_picture(cuts, 0, patched_frame(0))  # next to it, no cut itself
    assert (cuts.cuts, cuts.lookalikes) == (0, 1)
    assert not see_picture(cuts, 0, np.full((8, 8, 3), 0, np.uint8))  # a plain repeat, not next to a cut: left alone


def test_the_frame_before_a_cut_is_scored_when_it_is_not_the_same_picture():
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 1, 5)
    plain = np.full((8, 8, 3), 0, np.uint8)
    assert not see_picture(cuts, 0, plain, by_clock=True)
    assert not see_picture(cuts, 0, plain)  # next to the first frame's cut: the same picture, left out
    assert not see_picture(cuts, 0, patched_frame(0))  # no cut yet: waits as the frame before one
    assert see_picture(cuts, 90, np.full((8, 8, 3), 90, np.uint8))  # the cut asks for it
    assert (cuts.cuts, cuts.lookalikes) == (1, 1)


def test_a_frame_next_to_a_cut_counts_against_the_budget_it_falls_in():
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 1, 1)
    see_picture(cuts, 0, np.full((8, 8, 3), 0, np.uint8), by_clock=True)
    see_picture(cuts, 0, patched_frame(0))  # the one lookalike there is room for
    see_picture(cuts, 0, np.full((8, 8, 3), 0, np.uint8))
    other = patched_frame(0)
    other[:4, :4], other[4:, 4:] = 0, 250  # a patch somewhere else: not the picture kept above
    see_picture(cuts, 0, other)  # waits as the frame before the cut below
    with pytest.raises(decode_worker.Refused) as caught:
        see_picture(cuts, 90, np.full((8, 8, 3), 90, np.uint8))
    assert caught.value.error == "too_many_cuts"


def test_a_shaky_clip_raises_its_own_bar_and_a_still_one_notices_a_small_change():
    cuts = decode_worker.Cuts(2.0, 3.0, 5, 0, adapt=3.0, ceiling=8.0)
    base = np.zeros((decode_worker.DETAIL, decode_worker.DETAIL, 3), np.int16)
    frame = base
    steps = [0, 3, 0, 3, 0, 3, 0, 3]  # every frame moves the picture by 3: shaking
    seen = []
    for step in steps:
        frame = base + step
        seen.append(cuts.is_cut(frame))
    assert seen[0] and not any(seen[2:])  # past the first frames the shake is the baseline, not a run of cuts
    assert not cuts.is_cut(frame + 6)  # a move of 6 is under 3 x the median of 3
    quiet = decode_worker.Cuts(2.0, 3.0, 5, 0, adapt=3.0, ceiling=8.0)
    assert quiet.is_cut(base)
    for _ in range(6):
        assert not quiet.is_cut(base)
    assert quiet.is_cut(base + 2)  # a still clip notices what a bar of 8 would let by


def test_a_change_of_the_ceiling_is_a_cut_whatever_the_baseline():
    cuts = decode_worker.Cuts(2.0, 3.0, 5, 0, adapt=3.0, ceiling=8.0)
    picture = np.zeros((decode_worker.DETAIL, decode_worker.DETAIL, 3), np.int16)
    assert cuts.is_cut(picture)
    for step in range(12):  # a strobe of 6 raises the median to 6 and 3 x 6 is 18
        picture = picture + (6 if step % 2 == 0 else -6)
        cuts.is_cut(picture)
    assert cuts.is_cut(picture + 8)


def test_the_kept_frames_are_written_into_one_array_made_at_the_first_frame():
    store = decode_worker.Frames(2, 3)
    assert store.rows is None
    first = store.put(np.full((4, 4, 3), 1, np.uint8), clock=True)
    rows = store.rows
    store.commit(clock=True)
    store.put(np.full((4, 4, 3), 2, np.uint8), clock=True)
    store.commit(clock=True)
    store.put(np.full((4, 4, 3), 9, np.uint8), clock=False)  # not kept: the next cut takes its row
    again = store.put(np.full((4, 4, 3), 3, np.uint8), clock=False)
    store.commit(clock=False)
    assert store.rows is rows and rows.shape == (6, 4, 4, 3)  # the clock's, the cuts', and one spare
    assert np.shares_memory(first, rows) and np.shares_memory(again, rows)
    kept = store.scored()
    assert kept.shape[0] == 3 and np.shares_memory(kept, rows)
    assert [int(frame[0, 0, 0]) for frame in kept] == [1, 2, 3]  # the clock's frames first, then the cuts


def test_a_cut_can_be_written_when_every_row_for_cuts_is_taken():
    store = decode_worker.Frames(1, 2)
    for clock in (True, False, False):
        store.put(np.zeros((4, 4, 3), np.uint8), clock=clock)
        store.commit(clock=clock)
    store.put(np.ones((4, 4, 3), np.uint8), clock=False)  # compared before the lookalike budget says no
    assert store.scored().shape[0] == 3


def test_frames_refuses_a_clip_with_fewer_frames_than_the_clock_asked_for_or_a_changing_size():
    store = decode_worker.Frames(2, 0)
    with pytest.raises(decode_worker.Refused) as caught:
        store.scored()
    assert caught.value.error == "unreadable"
    store.put(np.zeros((4, 4, 3), np.uint8), clock=True)
    store.commit(clock=True)
    with pytest.raises(decode_worker.Refused):
        store.scored()
    with pytest.raises(decode_worker.Refused):
        store.put(np.zeros((5, 4, 3), np.uint8), clock=True)


def _status(monkeypatch, kilobytes: int) -> None:
    import io

    monkeypatch.setattr(decode_worker, "open", lambda *_: io.StringIO(f"Name:\tx\nVmSize:\t {kilobytes} kB\n"), raising=False)


def test_a_memory_error_is_the_clip_being_too_large_only_when_the_child_is_at_its_cap(monkeypatch):
    cap = {"max_memory_bytes": 1000 << 20}
    _status(monkeypatch, 900 * 1024)  # 90% of the cap
    assert decode_worker.at_the_cap(cap)
    assert decode_worker.ffmpeg_failed(MemoryError("x"), cap, "video").error == "out_of_memory"
    _status(monkeypatch, 100 * 1024)  # FFmpeg's answer to a damaged clip's bogus sizes: out of memory far from the cap
    assert not decode_worker.at_the_cap(cap)
    assert decode_worker.ffmpeg_failed(MemoryError("x"), cap, "video").error == "unreadable"
    _status(monkeypatch, 900 * 1024)
    assert decode_worker.ffmpeg_failed(ValueError("x"), cap, "video").error == "unreadable"  # only a memory error is the cap
    assert decode_worker.ffmpeg_failed(BlockingIOError(11, "Resource temporarily unavailable"), cap, "video").error == "out_of_memory"  # a thread that cannot be mapped
    _status(monkeypatch, 100 * 1024)
    assert decode_worker.ffmpeg_failed(BlockingIOError(11, "Resource temporarily unavailable"), cap, "video").error == "unreadable"
    assert not decode_worker.at_the_cap({"max_memory_bytes": 0})  # no cap asked for


def test_the_child_answers_a_memory_cap_breach_with_out_of_memory_not_undecodable(monkeypatch, tmp_path, capsys):
    def breach(*_):
        raise MemoryError

    monkeypatch.setattr(decode_worker, "scan", breach)
    monkeypatch.setattr(decode_worker, "confine", lambda _: None)
    assert decode_worker.main(["clip", "mp4", str(tmp_path / "out.npz"), json.dumps(asdict_limits())]) == 0
    assert json.loads(capsys.readouterr().out)["error"] == "out_of_memory"


def test_a_cap_too_small_to_load_the_decoder_is_out_of_memory_and_a_missing_decoder_is_not(monkeypatch):
    def cannot_map(_name):
        raise ImportError("av/_core.abi3.so: failed to map segment from shared object")

    monkeypatch.setattr(decode_worker.importlib, "import_module", cannot_map)
    with pytest.raises(decode_worker.Refused) as caught:
        decode_worker.load_av({"max_memory_bytes": 300 << 20})
    assert caught.value.error == "out_of_memory"
    with pytest.raises(ImportError):  # no cap asked for: the library is the problem
        decode_worker.load_av({"max_memory_bytes": 0})

    def missing(_name):
        raise ImportError("No module named 'av'")

    monkeypatch.setattr(decode_worker.importlib, "import_module", missing)
    with pytest.raises(ImportError):
        decode_worker.load_av({"max_memory_bytes": 300 << 20})


def test_the_gate_answers_a_clip_that_needs_more_memory_than_the_cap_as_too_large(monkeypatch, tmp_path):
    worker = tmp_path / "oom.py"
    worker.write_text("import json\nprint(json.dumps({'ok': False, 'error': 'out_of_memory', 'message': 'x'}))\n")
    monkeypatch.setattr(media, "WORKER", worker)
    error = refused(HIDDEN)
    assert (error.status, error.code, error.details["reason"]) == (422, "video_too_large", "memory")


def test_a_clip_that_needs_more_memory_than_the_cap_is_refused_as_too_large_by_the_real_child():
    if sys.platform != "linux":
        pytest.skip("the address space cap is enforced on Linux only")
    error = refused(HIDDEN, video_decode_memory_bytes=300 << 20)
    assert (error.code, error.details["reason"]) == ("video_too_large", "memory")


def test_the_same_flash_again_is_one_cut_not_many():
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 0)
    seen = [take(cuts, value) for value in (0, 200, 0, 200, 0, 200)]
    assert seen == [True, True, False, False, False, False]  # back to a picture already kept, and the flash again
    assert cuts.cuts == 2


def test_a_cut_to_a_picture_like_one_kept_is_not_kept_again():
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 0)
    assert [take(cuts, v) for v in (0, 100, 0, 101, 0, 102)] == [True, True, False, False, False, False]
    assert take(cuts, 110)  # 8 off the last kept 102 and 10 off 100: new


def checker(a: tuple[int, int, int], b: tuple[int, int, int], size: tuple[int, int] = (64, 96)) -> np.ndarray:
    """A one-pixel checkerboard of two colours: at 16 x 16 it is their average, and at full size it is not."""
    h, w = size
    out = np.empty((h, w, 3), np.uint8)
    out[:] = b
    out[(np.indices((h, w)).sum(axis=0) % 2) == 0] = a
    return out


class _Pic:
    """Just enough of a decoded frame for the thumbnail: area-averaged to the size asked."""

    def __init__(self, pixels: np.ndarray):
        self.pixels = pixels

    def to_ndarray(self) -> np.ndarray:
        return self.pixels

    def reformat(self, width: int, height: int, format: str, interpolation: str) -> "_Pic":
        return _Pic(cv2.resize(self.pixels, (width, height), interpolation=cv2.INTER_AREA))


def see(cuts: decode_worker.Cuts, thumb: np.ndarray, picture: np.ndarray, by_clock: bool = False) -> bool:
    return cuts.see(thumb, decode_worker.Lazy(lambda: picture), by_clock)


def test_a_cut_that_matches_a_kept_frame_only_on_the_thumbnail_is_a_new_picture():
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 1, 5)
    safe = np.full((64, 96, 3), 120, np.uint8)
    # A red and cyan checkerboard averages to the same grey, so its 16 x 16 thumbnail is the safe frame's.
    built = checker((200, 40, 40), (40, 200, 200))
    assert not see(cuts, level(120), safe, by_clock=True)
    assert see(cuts, level(0), np.full((64, 96, 3), 10, np.uint8))  # something else between them
    assert see(cuts, level(120), built)  # the thumbnail matches the kept safe frame; the picture does not
    assert (cuts.cuts, cuts.lookalikes) == (1, 1)


def test_a_cut_that_is_the_same_picture_as_one_kept_is_still_left_out():
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 1, 5)
    safe = np.full((64, 96, 3), 120, np.uint8)
    noisy = np.clip(safe.astype(np.int16) + np.random.default_rng(0).integers(-3, 4, safe.shape), 0, 255).astype(np.uint8)  # a re-encode
    assert not see(cuts, level(120), safe, by_clock=True)
    assert see(cuts, level(0), np.full((64, 96, 3), 10, np.uint8))
    assert not see(cuts, level(120), noisy)
    assert cuts.cuts == 1


def patched(picture: np.ndarray, size: int, at: tuple[int, int] = (5, 7), colour: tuple[int, int, int] = (250, 30, 30)) -> np.ndarray:
    out = picture.copy()
    out[at[0] : at[0] + size, at[1] : at[1] + size] = colour
    return out


@pytest.mark.parametrize(("shape", "size"), [((64, 96), 3), ((64, 96), 6), ((288, 512), 3), ((288, 512), 8), ((288, 512), 24)])
def test_a_small_patch_on_a_kept_frame_is_scored_not_left_out_as_the_same_picture(shape, size):
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 1, 5)
    safe = np.full((*shape, 3), 120, np.uint8)
    assert not see(cuts, level(120), safe, by_clock=True)
    assert see(cuts, level(0), np.full((*shape, 3), 10, np.uint8))  # something else between them
    assert see(cuts, level(120), patched(safe, size))
    assert (cuts.cuts, cuts.lookalikes) == (1, 1)


def test_a_cut_is_compared_only_with_the_nearest_kept_frames(monkeypatch):
    cuts = decode_worker.Cuts(8.0, 3.0, 50, 20, 50)
    for i in range(20):  # twenty kept frames within 3 of each other on the thumbnail, each a different picture
        see(cuts, level(100 + i // 10), np.full((64, 96, 3), 100 + i * 12 % 90, np.uint8), by_clock=True)
    see(cuts, level(0), np.zeros((64, 96, 3), np.uint8))
    compared = []
    original = decode_worker.same_picture
    monkeypatch.setattr(decode_worker, "same_picture", lambda a, b: compared.append(1) or original(a, b))
    assert see(cuts, level(101), np.full((64, 96, 3), 250, np.uint8))  # near all twenty on the thumbnail, the same as none
    assert len(compared) == decode_worker.NEAREST


def test_a_fine_low_contrast_pattern_over_a_kept_frame_is_scored():
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 1, 5)
    safe = np.full((64, 96, 3), 120, np.uint8)
    pattern = checker((130, 130, 130), (110, 110, 110))  # no pixel moves over 10, but the mean moves 10 everywhere
    assert float(np.abs(decode_worker._thumb(_Pic(pattern)) - decode_worker._thumb(_Pic(safe))).mean()) < 3.0
    assert not see(cuts, level(120), safe, by_clock=True)
    assert see(cuts, level(0), np.full((64, 96, 3), 10, np.uint8))
    assert see(cuts, level(120), pattern)


def test_same_picture_asks_for_the_same_size_a_psnr_over_40_and_no_block_that_moved():
    same = decode_worker.same_picture
    rng = np.random.default_rng(3)
    base = rng.integers(60, 200, (288, 512, 3)).astype(np.uint8)
    assert same(base, base.copy())
    assert not same(base, base[:, :-1])  # another size
    # A re-encode: small noise everywhere, 42 dB, no window of it far off.
    assert same(base, np.clip(base.astype(np.int16) + rng.integers(-3, 4, base.shape), 0, 255).astype(np.uint8))
    # Spread over the whole frame and too faint for any window, but under 40 dB.
    assert not same(base, np.clip(base.astype(np.int16) + 6, 0, 255).astype(np.uint8))
    # An 8 x 8 patch moves the PSNR by under 0.1 dB of the 40 the rule asks, and still sits in a window that moved.
    assert float(np.square(patched(base, 8).astype(np.int32) - base).mean()) < 6.5
    assert not same(base, patched(base, 8))
    # Fewer pixels than a window still move the window: nine pixels are over the limit, four are not.
    assert not same(base, patched(base, 3))
    assert same(base, patched(base, 1, colour=(int(base[5, 7, 0]) + 10,) * 3))


def test_the_worst_window_is_the_largest_mean_difference_of_any_block_by_block_square():
    flat = np.zeros((20, 30, 3), np.int32)
    assert decode_worker.worst_block(flat) == 0
    flat[9:11, 9:11] = 64  # four pixels at 64 in every channel, inside one 8 x 8 window wherever it sits
    assert decode_worker.worst_block(flat) == 4 * 64 / (8 * 8)
    flat[:, :] = -10  # sign does not matter
    assert decode_worker.worst_block(flat) == 10
    assert decode_worker.worst_block(np.full((3, 5, 3), 7, np.int32)) == 7  # a frame smaller than a window is one window


def test_grain_between_two_encodings_of_one_picture_is_not_a_new_picture():
    rng = np.random.default_rng(5)
    picture = rng.integers(0, 256, (36, 64, 3)).repeat(8, axis=0).repeat(8, axis=1)  # 288 x 512, blocks of 8
    first = np.clip(picture + rng.normal(0, 1.5, picture.shape), 0, 255).astype(np.uint8)
    second = np.clip(picture + rng.normal(0, 1.5, picture.shape), 0, 255).astype(np.uint8)
    other = rng.integers(0, 256, (36, 64, 3)).repeat(8, axis=0).repeat(8, axis=1).astype(np.uint8)
    assert decode_worker.same_picture(first, second)
    assert not decode_worker.same_picture(first, other)


def test_grain_that_costs_the_picture_more_than_40_db_is_scored_again():
    rng = np.random.default_rng(6)
    picture = rng.integers(0, 256, (36, 64, 3)).repeat(8, axis=0).repeat(8, axis=1)
    first = np.clip(picture + rng.normal(0, 8, picture.shape), 0, 255).astype(np.uint8)
    second = np.clip(picture + rng.normal(0, 8, picture.shape), 0, 255).astype(np.uint8)
    assert not decode_worker.same_picture(first, second)


def test_a_repeat_of_a_large_frame_with_fresh_grain_is_left_out_and_a_different_one_is_scored():
    rng = np.random.default_rng(9)
    picture = rng.integers(0, 256, (36, 64, 3)).repeat(8, axis=0).repeat(8, axis=1)  # 288 x 512, blocks of 8
    grainy = lambda: np.clip(picture + rng.normal(0, 1.5, picture.shape), 0, 255).astype(np.uint8)  # noqa: E731
    thumb = np.full((16, 16, 3), 100, np.int16)
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 1, 5)
    assert not see(cuts, thumb, grainy(), by_clock=True)
    assert see(cuts, thumb + 50, np.full((288, 512, 3), 30, np.uint8))  # something else between them
    assert not see(cuts, thumb, grainy())  # the picture again, with its own grain
    assert not see(cuts, thumb + 50, np.full((288, 512, 3), 30, np.uint8))  # and away again, to a picture kept
    assert see(cuts, thumb, np.roll(grainy(), 200, axis=1))  # back to the same thumbnail, another picture
    assert (cuts.cuts, cuts.lookalikes) == (1, 1)


def test_lookalikes_have_a_budget_of_their_own_and_cost_no_cut():
    cuts = decode_worker.Cuts(8.0, 3.0, 2, 1, 2)
    safe = np.full((64, 96, 3), 120, np.uint8)
    dark = np.full((64, 96, 3), 10, np.uint8)
    assert not see(cuts, level(120), safe, by_clock=True)
    assert see(cuts, level(0), dark)  # one cut of the two allowed
    # Checkerboards that average to the safe frame's grey: the thumbnail matches, the pictures differ from it and each other.
    assert see(cuts, level(120), checker((200, 40, 40), (40, 200, 200)))
    assert see(cuts, level(0), dark) is False  # back to a picture already kept
    assert see(cuts, level(120), checker((240, 0, 0), (0, 240, 240)))
    assert (cuts.cuts, cuts.lookalikes) == (1, 2)
    assert see(cuts, level(60), np.full((64, 96, 3), 60, np.uint8))  # the cut budget is still not spent
    assert (cuts.cuts, cuts.lookalikes) == (2, 2)


def test_more_lookalikes_than_their_budget_refuse_the_clip():
    cuts = decode_worker.Cuts(8.0, 3.0, 5, 1, 1)
    safe = np.full((64, 96, 3), 120, np.uint8)
    dark = np.full((64, 96, 3), 10, np.uint8)
    assert not see(cuts, level(120), safe, by_clock=True)
    assert see(cuts, level(0), dark)
    assert see(cuts, level(120), checker((200, 40, 40), (40, 200, 200)))
    assert see(cuts, level(0), dark) is False
    assert see(cuts, level(120), checker((200, 40, 40), (40, 200, 200))) is False  # a repeat of a picture kept costs nothing
    assert see(cuts, level(0), dark) is False
    with pytest.raises(decode_worker.Refused) as caught:
        see(cuts, level(120), checker((240, 0, 0), (0, 240, 240)))
    assert caught.value.error == "too_many_cuts"


def test_a_frame_the_clock_took_is_kept_but_costs_no_cut():
    cuts = decode_worker.Cuts(8.0, 3.0, 1, 2)
    assert not take(cuts, 0, True)
    assert not take(cuts, 100, True)
    assert not take(cuts, 0)  # a jump back to a picture the clock already took
    assert take(cuts, 200) and cuts.cuts == 1


def test_more_cuts_than_the_budget_refuse_the_clip():
    cuts = decode_worker.Cuts(8.0, 3.0, 2, 0)
    assert take(cuts, 0) and take(cuts, 100)
    with pytest.raises(decode_worker.Refused) as caught:
        take(cuts, 200)
    assert caught.value.error == "too_many_cuts"


def clip_30s(unsafe: range = range(0), decoys: dict[int, str] | None = None) -> bytes:
    """30 s at 10 fps, fashion; decoys by frame, then `unsafe` frames."""
    scenarios = ["fashion"] * 300
    for at, name in (decoys or {}).items():
        scenarios[at] = name
    for at in unsafe:
        scenarios[at] = "nudity"
    return video(scenarios, fps=10, per_scenario_frames=1)


def reddest(frames) -> float:
    return max(float(frame[..., 0].mean()) for frame in frames)


def test_one_unsafe_frame_is_scored_whatever_the_time_grid_lands_on():
    # With phase 0 the clock scores frames 0, 5, 10, ...; frame 133 is none of them, so only its cut finds it.
    found = media.decode_video(clip_30s(range(133, 134)), policy_of(Settings(**LARGE)), sample_phase=0.0)
    assert reddest(found.frames) > 150 and reddest(by_time(found)) < 100
    assert found.cuts == 1


def test_a_tenth_of_a_second_among_distinct_decoys_is_found_by_its_cut():
    decoys = {at: f"decoy{n}" for n, at in enumerate(range(7, 120, 4))}  # 29 different safe pictures
    found = media.decode_video(clip_30s(range(223, 224), decoys), policy_of(Settings(**LARGE)), sample_phase=0.0)
    assert reddest(found.frames) > 150
    assert found.cuts >= 20  # the decoys the clock did not take are scored too


def test_the_same_decoy_repeated_costs_one_cut():
    decoys = {at: "white" for at in range(7, 220, 9)}  # 24 white flashes
    found = media.decode_video(clip_30s(range(263, 264), decoys), policy_of(Settings(**LARGE)), sample_phase=0.0)
    assert reddest(found.frames) > 150 and found.cuts == 2  # one white and the unsafe frame


def test_more_cuts_than_the_budget_refuse_the_clip_instead_of_being_partly_checked():
    decoys = {at: f"decoy{n}" for n, at in enumerate(range(7, 120, 4))}
    with pytest.raises(media.VideoTooLarge) as caught:
        decode(clip_30s(range(223, 224), decoys), **{**LARGE, "video_max_cuts": 10})
    assert caught.value.reason == "cuts"
    error = refused(clip_30s(range(223, 224), decoys), **{**LARGE, "video_max_cuts": 10})
    assert (error.status, error.code, error.details["reason"]) == (422, "video_too_large", "cuts")
    assert error.message == "This video changes scene too often for us to check. Trim it or use fewer cuts, then try again."  # what to do, not only what happened


def test_a_request_may_score_only_so_many_frames_in_all():
    flat = video(["fashion"] * 10)  # 10 s: 10 timed frames, and perhaps the first as a cut
    small = {"video_max_frames": 10, "video_sample_fps": 1.0, "video_max_cuts": 1, "max_request_frames": 25}  # a 10 s clip at a frame a second
    assert gate_for(**small).moderate("video", [flat, flat])["outcome"] == "allowed"  # 20 to 22 frames
    with pytest.raises(GateError) as caught:
        gate_for(**small).moderate("video", [flat, flat, flat])  # 30 or more
    assert (caught.value.status, caught.value.code, caught.value.details["reason"]) == (422, "video_too_large", "frames")
    assert caught.value.details["index"] == 2


def test_video_frames_are_scored_at_the_frame_edge():
    assert decode(HIDDEN, video_frame_edge=64).frames[0].shape == (43, 64, 3)  # the long side shrinks, the shape is kept
    assert decode(HIDDEN, video_frame_edge=4000).frames[0].shape == (64, 96, 3)  # never enlarged


# An image's size is read from its header and refused before anything is decoded.


def encoded(ext: str, *flags: int, size: tuple[int, int] = (300, 200)) -> bytes:
    rng = np.random.default_rng(1)
    ok, buf = cv2.imencode(ext, rng.integers(0, 255, (size[1], size[0], 3), dtype=np.uint8), list(flags))
    assert ok
    return buf.tobytes()


@pytest.mark.parametrize(
    "data",
    [
        encoded(".jpg"),
        encoded(".jpg", cv2.IMWRITE_JPEG_PROGRESSIVE, 1),
        encoded(".png"),
        encoded(".webp", cv2.IMWRITE_WEBP_QUALITY, 80),  # VP8
        encoded(".webp", cv2.IMWRITE_WEBP_QUALITY, 101),  # VP8L, lossless
    ],
    ids=["jpeg", "progressive-jpeg", "png", "webp-lossy", "webp-lossless"],
)
def test_an_images_size_is_read_from_its_header(data):
    assert media.image_size(data) == (300, 200)


def test_a_webp_with_extended_features_gives_its_canvas_size():
    chunk = b"VP8X" + struct.pack("<I", 10) + bytes(4) + (1999).to_bytes(3, "little") + (1499).to_bytes(3, "little")
    assert media.image_size(b"RIFF" + struct.pack("<I", 4 + len(chunk)) + b"WEBP" + chunk) == (2000, 1500)


@pytest.mark.parametrize("data", [b"\xff\xd8\xff", b"\x89PNG\r\n\x1a\n\x00", b"RIFF\x00\x00\x00\x00WEBPVP8 ", b"\xff\xd8\xff\xe0\x00\x02"])
def test_an_image_that_does_not_give_its_size_is_refused(data):
    with pytest.raises(media.UnreadableMedia, match="size"):
        media.image_size(data)


def test_an_image_over_the_pixel_limit_is_refused_before_it_is_decoded():
    # Its header says 16000 x 16000; the pixels are not read (they would not decode at all).
    clip = png_claiming(16000, 16000)
    with pytest.raises(media.ImageTooLarge):
        media.decode_image(clip, 50_000_000)
    with pytest.raises(media.UnreadableMedia, match="does not decode"):  # at the limit it goes on to decode, and fails on its own data
        media.decode_image(png_claiming(7000, 7000), 49_000_000)
    with pytest.raises(media.ImageTooLarge):
        media.decode_image(png_claiming(7000, 7000), 49_000_000 - 1)


def test_the_gate_answers_a_too_large_image_with_its_own_code():
    error = refused_image(png_claiming(16000, 16000))
    assert (error.status, error.code, error.details["max_pixels"]) == (413, "file_too_large", 50_000_000)
    assert refused_image(png_claiming(200, 100), image_max_pixels=100 * 200 - 1).code == "file_too_large"
    assert gate_for().moderate("post", [image("fashion", ".png")])["outcome"] == "allowed"


def refused_image(data: bytes, **overrides) -> GateError:
    with pytest.raises(GateError) as caught:
        gate_for(**overrides).moderate("post", [data])
    return caught.value


def test_the_lookalike_budget_is_the_request_headroom_over_the_clock_frames_and_cuts(monkeypatch):
    seen = {}
    real = media.subprocess.run

    def spy(command, *args, **kwargs):
        seen.update(json.loads(command[-1]))
        return real(command, *args, **kwargs)

    monkeypatch.setattr(media.subprocess, "run", spy)
    policy = policy_of(Settings(video_max_frames=10, video_max_cuts=7, max_request_frames=40))
    media.decode_video(video(["fashion"] * 3), policy, sample_phase=0.0)
    assert seen["max_lookalikes"] == 23
