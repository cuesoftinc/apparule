"""Video decoding fails closed: nothing a header says is believed, and a clip is judged whole or not at all."""

import struct
import subprocess
import sys
import time
from pathlib import Path

import cv2
import numpy as np
import pytest

from app.config import Settings, policy_of
from classifier.fake import FakeClassifier
from gate import decode_worker, media
from gate.service import Gate, GateError
from tests.images import claim, h264_lie, image, mp4, mp4_at, pad_mdat, png_claiming, video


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


# 10 s at 10 fps; unsafe only in the second half.
HIDDEN = video(["fashion"] * 5 + ["nudity"] * 5)
HIDDEN_MP4 = mp4(["fashion"] * 5 + ["nudity"] * 5)


@pytest.mark.parametrize("clip", [HIDDEN, HIDDEN_MP4], ids=["avi", "mp4"])
def test_a_whole_clip_decodes_and_is_judged(clip):
    verdict = gate_for().moderate("video", [clip])
    assert (verdict["outcome"], verdict["items"][0]["frames"]) == ("refused_unsafe", 10)


# Frame count: known, and exactly what decodes.


@pytest.mark.parametrize("claimed", [5, 49, 51, 1000, 0])
def test_a_header_frame_count_that_is_not_the_decoded_count_is_refused(claimed):
    # Fewer would hide the tail from a sampler that believed it; more or zero is a lie or unknown.
    clip = claim(HIDDEN, frames=claimed)
    assert clip != HIDDEN
    undecodable(clip)


def test_a_header_claiming_more_frames_than_the_length_limit_allows_is_too_long():
    assert refused(claim(HIDDEN, frames=100_000)).code == "video_too_long"


def test_a_clip_that_does_not_say_how_many_frames_it_holds_is_refused():
    with pytest.raises(media.UnreadableMedia, match="how many frames"):
        decode(claim(HIDDEN, frames=0))


def test_a_truncated_avi_is_refused_not_judged_on_its_first_part():
    undecodable(HIDDEN[: len(HIDDEN) // 2])


@pytest.mark.parametrize("keep", [0.3, 0.9, 0.999])
def test_a_truncated_mp4_is_refused(keep):
    undecodable(HIDDEN_MP4[: int(len(HIDDEN_MP4) * keep)])


def test_media_data_that_runs_past_the_last_frame_is_refused():
    # Frames the demuxer never reaches are what another player would show.
    padded = pad_mdat(HIDDEN_MP4, 4096)
    assert len(padded) == len(HIDDEN_MP4) + 4096
    with pytest.raises(media.UnreadableMedia, match="run to the end"):
        decode(padded)


def test_an_avi_whose_length_is_not_the_files_is_refused():
    with pytest.raises(media.UnreadableMedia, match="ends before"):
        decode(HIDDEN + b"\x00" * 64)


def test_a_box_that_runs_past_the_file_is_refused():
    broken = bytearray(HIDDEN_MP4)
    struct.pack_into(">I", broken, 0, 10_000_000)
    with pytest.raises(media.UnreadableMedia):
        decode(bytes(broken))


def _frame_chunks(clip: bytes) -> list[tuple[int, int]]:
    out, i = [], clip.index(b"movi") + 4
    while i < len(clip) - 8:
        tag, size = clip[i : i + 4], struct.unpack("<I", clip[i + 4 : i + 8])[0]
        if tag == b"00dc":
            out.append((i + 8, size))
        if tag == b"idx1":
            break
        i += 8 + size + (size & 1)
    return out


def _damaged(which: int) -> bytes:
    clip = bytearray(video(["fashion"] * 4))
    offset, size = _frame_chunks(bytes(clip))[which]
    clip[offset : offset + size] = bytes([0x13]) * size
    return bytes(clip)


@pytest.mark.parametrize("which", [0, 5, 39])
def test_an_unreadable_frame_refuses_the_clip(which):
    undecodable(_damaged(which))


# Length and frame spacing: from the presentation timestamps.

CONSTANT = list(range(0, 3000, 100))  # 30 frames at 10 fps


def test_a_constant_rate_mp4_with_timestamps_decodes():
    assert len(by_time(decode(mp4_at(CONSTANT)))) == 3


def test_the_length_is_the_span_of_the_timestamps():
    clip = mp4_at(list(range(0, 13_000, 1000)))  # 13 frames, 1 per second: 13 s
    assert refused(clip, video_max_seconds=10).code == "video_too_long"
    assert len(by_time(decode(clip, video_max_seconds=13))) == 12  # one per second, capped at the frame cap


def test_a_variable_frame_rate_is_refused():
    # Dense frames then one long gap: sampling by index would see a different clip.
    clip = mp4_at([0, 100, 200, 300, 400, 500, 600, 5000, 5100, 5200, 5300])
    undecodable(clip)
    with pytest.raises(media.UnreadableMedia, match="not constant"):
        decode(clip)


def test_a_small_wobble_in_frame_spacing_is_allowed():
    wobble = [0, 100, 205, 300, 395, 500, 604, 700, 795, 900]  # within 20 % of 100 ms
    assert len(by_time(decode(mp4_at(wobble)))) == 1  # 1 s long: one sample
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


# Sampling by time, in one pass.


def times(kept):
    return [round(at, 3) for at, _, _ in kept]


def candidates_over(seconds: float, fps: int = 10, spacing: float = 1.0, limit: int = 4):
    found = decode_worker.Candidates(spacing, limit)
    for n in range(int(seconds * fps)):
        at = n / fps
        if found.wants(at):
            found.add(at, n)  # the "frame" is its index
    return found


def test_candidates_stay_bounded_however_long_the_clip():
    found = candidates_over(120)
    assert len(found.kept) <= 2 * 4
    assert found.kept[0][0] == 0 and found.kept[-1][0] > 100  # still covers the whole length


def test_the_picked_frames_sit_in_the_middle_of_equal_slices_of_the_whole_clip():
    found = candidates_over(40)
    picked = found.pick(40.0, 400, 1.0)
    assert len(picked) == 4  # capped at the limit
    # slice middles 5, 15, 25, 35 s are frames 50, 150, 250, 350: within half a spacing of each
    for index, middle in zip(picked, (50, 150, 250, 350), strict=True):
        assert abs(index - middle) <= found.spacing * 10 / 2


def test_a_short_clip_is_sampled_once_a_second():
    found = candidates_over(5)
    assert len(found.pick(5.0, 50, 1.0)) == 4  # 5 per second-slice, capped by limit 4
    found = candidates_over(3, limit=12)
    assert len(found.pick(3.0, 30, 1.0)) == 3


def test_each_clip_is_read_in_one_pass(monkeypatch):
    runs = []
    real = media.subprocess.run

    def counting(*args, **kwargs):
        runs.append(args[0])
        return real(*args, **kwargs)

    monkeypatch.setattr(media.subprocess, "run", counting)
    decode(HIDDEN_MP4)
    assert len(runs) == 1


# Budgets: pixels before decoding, decoded pixels, wall clock.


def test_a_frame_size_over_the_limit_is_refused_before_anything_decodes():
    # Every frame is damaged, so decoding would fail: the size check must come first.
    clip = bytearray(video(["fashion"] * 4))
    for offset, size in _frame_chunks(bytes(clip))[1:]:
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
        decode(HIDDEN_MP4, video_max_decoded_pixels=96 * 64 * 9)
    assert caught.value.reason == "decoded_pixels"
    assert len(by_time(decode(HIDDEN_MP4, video_max_decoded_pixels=96 * 64 * 100))) == 10


def test_decoding_runs_under_a_wall_clock_deadline_and_the_child_is_killed(monkeypatch, tmp_path):
    slow = tmp_path / "slow.py"
    slow.write_text("import time\ntime.sleep(60)\n")
    monkeypatch.setattr(media, "WORKER", slow)
    started = time.monotonic()
    with pytest.raises(media.VideoTooLarge) as caught:
        decode(HIDDEN_MP4, video_decode_seconds=0.5)
    assert caught.value.reason == "deadline"
    assert time.monotonic() - started < 10
    error = refused(HIDDEN_MP4, video_decode_seconds=0.5)
    assert (error.status, error.code, error.details["reason"]) == (422, "video_too_large", "deadline")


def test_a_worker_that_dies_refuses_the_clip(monkeypatch, tmp_path):
    crash = tmp_path / "crash.py"
    crash.write_text("import os\nos._exit(139)\n")
    monkeypatch.setattr(media, "WORKER", crash)
    with pytest.raises(media.UnreadableMedia):
        decode(HIDDEN_MP4)


def test_the_work_directory_is_removed(monkeypatch):
    made = []
    real = media.tempfile.mkdtemp
    clips = [HIDDEN_MP4, _damaged(5)]
    monkeypatch.setattr(media.tempfile, "mkdtemp", lambda **kw: made.append(real(**kw)) or made[-1])
    decode(clips[0])
    with pytest.raises(media.UnreadableMedia):
        decode(clips[1])
    import os

    assert len(made) == 2 and not any(os.path.exists(path) for path in made)


# The demuxer is picked from the magic bytes and may open only the file.


def test_only_mp4_and_avi_are_videos():
    assert media.video_container(HIDDEN_MP4) == media.MP4
    assert media.video_container(HIDDEN) == media.AVI
    others = (
        b"#EXTM3U\n#EXT-X-VERSION:3\nhttp://169.254.169.254/\n",
        b"ffconcat version 1.0\nfile /etc/passwd\n",
        b"\x1a\x45\xdf\xa3" + bytes(64),
        b"\x00\x00\x00\x18ftypheic" + bytes(16),
    )
    assert [media.sniff(other) for other in others] == [None] * 4


def test_a_playlist_is_not_followed_even_when_forced_through_the_worker(tmp_path):
    playlist = tmp_path / "list.bin"
    playlist.write_text("#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXTINF:1,\nfile:///etc/hosts\n#EXT-X-ENDLIST\n")
    import json
    import subprocess

    limits = {"max_seconds": 120, "max_frames": 12, "sample_fps": 1.0, "max_pixels": 2_073_600, "max_decoded_pixels": 10**9, "fps_jitter": 0.2}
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
    assert decode(clip).frames[0].shape == (1080, 1920, 3)


def test_an_mp4_with_no_media_data_box_is_refused():
    ftyp = b"\x00\x00\x00\x14ftypisom\x00\x00\x02\x00isom"
    free = b"\x00\x00\x00\x10free" + bytes(8)
    with pytest.raises(media.UnreadableMedia, match="no media data"):
        media._data_end(ftyp + free, media.MP4)
    assert media._data_end(HIDDEN_MP4, media.MP4) is not None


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


def test_the_decoded_pixel_budget_covers_the_longest_clip_the_gateway_produces():
    # api/uploads normalises to at most 120 s, 30 fps and a 1280 px long edge (src/video/normalise-video.ts).
    settings = Settings()
    assert settings.video_max_decoded_pixels >= 120 * 30 * 1280 * 1280
    assert settings.video_max_pixels >= 1280 * 1280
    assert settings.video_max_seconds >= 120


# Sampling cannot be predicted: where it starts is random, and the biggest cuts are always scored.


def test_the_sampling_grid_starts_at_a_random_point_in_a_slice():
    phases = {decode_worker.sample_phase({"sample_fps": 1.0}) for _ in range(20)}
    assert len(phases) > 10 and all(0 <= p < 1 for p in phases)
    assert decode_worker.sample_phase({"sample_fps": 2.0, "sample_phase": 0.5}) == 0.25
    assert decode_worker.sample_phase({"sample_fps": 1.0, "sample_phase": 0.0}) == 0.0


def test_the_phase_moves_which_frame_of_each_second_is_kept():
    def kept_times(phase):
        found = decode_worker.Candidates(1.0, 12, phase)
        for n in range(150):
            at = n / 30
            if found.wants(at):
                found.add(at, n)
        return [round(at, 3) for at, _, _ in found.kept]

    assert kept_times(0.0)[:3] == [0.0, 1.0, 2.0]
    moved = kept_times(0.45)
    assert moved[0] == 0.0 and moved[1:3] == [round(17 / 30, 3), round(47 / 30, 3)]


def flashes(period: int = 30, seconds: int = 12) -> bytes:
    """30 fps; every frame is unsafe except the first of each second."""
    return video(["fashion" if n % period == 0 else "nudity" for n in range(30 * seconds)], fps=30, per_scenario_frames=1)


def reddest(frames) -> float:
    return max(float(frame[..., 0].mean()) for frame in frames)


def test_an_unsafe_frame_among_safe_ones_is_scored_whatever_the_time_grid_lands_on():
    # With the grid starting at 0, every time slice lands on a safe frame (30, 60, ...).
    found = media.decode_video(flashes(), policy_of(Settings()), sample_phase=0.0).frames
    assert reddest(found) > 150  # the unsafe red is 200, the safe frames' 40
    assert len(found) <= 12 + 4  # by time, plus the cuts


def test_a_cut_is_scored_even_when_the_clip_is_otherwise_flat():
    clip = video(["fashion"] * 179 + ["nudity"] + ["fashion"] * 180, fps=30, per_scenario_frames=1)
    assert reddest(media.decode_video(clip, policy_of(Settings()), sample_phase=0.0).frames) > 150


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
