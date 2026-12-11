"""Frames are picked by presentation time, and a frame the decoder gives no time for is refused."""

from types import SimpleNamespace

import cv2
import numpy as np
import pytest

from gate import decode_worker, media

LIMITS = {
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


def test_a_time_picks_the_frame_on_screen_then_not_the_frame_with_that_index():
    # Frames at 0, 0.1, 0.5, 2.0 and 2.2 s after the first, which starts at 10 s: the clock is not the index.
    timeline = [10.0, 10.1, 10.5, 12.0, 12.2]
    assert decode_worker.frames_at(timeline, [0.05]) == {0}
    assert decode_worker.frames_at(timeline, [0.45]) == {1}  # frame 1 is still on screen at 0.45 s; index 0.45 would not say so
    assert decode_worker.frames_at(timeline, [0.5]) == {2}
    assert decode_worker.frames_at(timeline, [1.9]) == {2}  # 1.4 s of one frame
    assert decode_worker.frames_at(timeline, [2.0]) == {3}
    assert decode_worker.frames_at(timeline, [2.3]) == {4}


def test_a_time_is_counted_from_the_first_frame_whatever_its_own_time():
    early, late = [0.0, 1.0, 2.0], [500.0, 501.0, 502.0]
    for at in (0.0, 0.5, 1.0, 1.7, 2.5):
        assert decode_worker.frames_at(early, [at]) == decode_worker.frames_at(late, [at])


def test_two_times_in_a_long_gap_share_the_frame_on_screen_and_the_next_free_one_is_taken():
    # Four frames in the first second, then nothing until 4.0 s: 2 s and 3 s both fall on frame 3.
    timeline = [0.0, 0.25, 0.5, 0.75, 4.0, 4.1]
    chosen = decode_worker.frames_at(timeline, [2.0, 3.0])
    assert chosen == {3, 4}


class _Frame:
    width, height, time = 64, 96, None


class _Packet:
    def decode(self):
        return [_Frame()]


class _Clip:
    def demux(self, _stream):
        return [_Packet()]

    def close(self):
        pass


def test_a_frame_with_no_timestamp_refuses_the_clip(monkeypatch):
    stream = SimpleNamespace(codec_context=SimpleNamespace(width=64, height=96))
    monkeypatch.setattr(decode_worker, "_open", lambda *_: (_Clip(), stream, 1))
    with pytest.raises(decode_worker.Refused, match="no timestamp"):
        decode_worker._decode("clip.mp4", media.MP4, LIMITS, [0.0], 0)


def test_a_frame_off_its_packets_time_stops_the_decode_at_that_frame(monkeypatch):
    seen = []

    class Frame(_Frame):
        def __init__(self, at):
            self.time = at
            seen.append(at)

    class Packet:
        def __init__(self, at):
            self.at = at

        def decode(self):
            return [Frame(self.at)]

    class Clip(_Clip):
        def demux(self, _stream):
            return [Packet(0.0), Packet(0.5), Packet(0.7), Packet(0.8)]  # the second frame is 0.4 s off its packet's time

    stream = SimpleNamespace(codec_context=SimpleNamespace(width=64, height=96))
    monkeypatch.setattr(decode_worker, "_open", lambda *_: (Clip(), stream, 4))
    monkeypatch.setattr(decode_worker, "_thumb", lambda _frame: np.zeros((16, 16, 3), np.int16))
    monkeypatch.setattr(decode_worker, "_detail", lambda _frame: np.zeros((64, 64, 3), np.int16))
    monkeypatch.setattr(decode_worker, "_fit", lambda _frame, _edge: np.zeros((4, 4, 3), np.uint8))
    with pytest.raises(decode_worker.Refused, match="timestamps of their packets"):
        decode_worker._decode("clip.mp4", media.MP4, LIMITS, [0.0, 0.1, 0.2, 0.3], 0)
    assert seen == [0.0, 0.5]  # the third and fourth frames were never decoded


class _Picture:
    """A decoded frame backed by pixels, resized the way PyAV's reformat does (area averaging)."""

    def __init__(self, pixels, at):
        self.pixels, self.time = pixels, at
        self.height, self.width = pixels.shape[:2]

    def to_ndarray(self, format=None):
        return self.pixels

    def reformat(self, width, height, format, interpolation):
        return _Picture(cv2.resize(self.pixels, (width, height), interpolation=cv2.INTER_AREA), self.time)


def _clip_of(pictures):
    class Packet:
        def __init__(self, picture):
            self.picture = picture

        def decode(self):
            return [self.picture]

    class Clip(_Clip):
        def demux(self, _stream):
            return [Packet(p) for p in pictures]

    return Clip()


def _decode_pictures(monkeypatch, pixels):
    pictures = [_Picture(p, i * 0.1) for i, p in enumerate(pixels)]
    stream = SimpleNamespace(codec_context=SimpleNamespace(width=96, height=64))
    monkeypatch.setattr(decode_worker, "_open", lambda *_: (_clip_of(pictures), stream, len(pictures)))
    timeline = [p.time for p in pictures]
    # One frame by the clock (the first); every other frame that is scored is scored as a cut.
    return decode_worker._decode("clip.mp4", media.MP4, {**LIMITS, "sample_phase": 0.0}, timeline, 1)


def test_an_unsafe_frame_built_to_match_a_safe_one_at_16_by_16_is_scored(monkeypatch):
    safe = np.full((64, 96, 3), 120, np.uint8)
    other = np.full((64, 96, 3), 10, np.uint8)
    built = np.empty((64, 96, 3), np.uint8)  # a one-pixel red and cyan checkerboard: the same 16 x 16 picture as `safe`
    built[:] = (40, 200, 200)
    built[(np.indices((64, 96)).sum(axis=0) % 2) == 0] = (200, 40, 40)
    thumbs = [decode_worker._thumb(_Picture(p, 0.0)) for p in (safe, built)]
    assert float(np.abs(thumbs[0] - thumbs[1]).mean()) < LIMITS["cut_distinct"]  # the premise: they match at 16 x 16
    frames, facts = _decode_pictures(monkeypatch, [safe, other, built, safe])
    scored = [f for f in frames]
    assert any(np.array_equal(f, built) for f in scored), "the built frame was never scored"
    assert facts["cut_frames"] == 2  # `other` and `built`; the repeat of `safe` is the same picture and is not scored again
    assert sum(np.array_equal(f, safe) for f in scored) == 1


def _checkers(count):
    shades = [(200 + 16 * n, 40 - 8 * n, 40 - 8 * n) for n in range(count)]
    out = []
    for hot in shades:
        cool = tuple(240 - c for c in hot)
        pic = np.empty((64, 96, 3), np.uint8)
        pic[:] = cool
        pic[(np.indices((64, 96)).sum(axis=0) % 2) == 0] = hot
        out.append(pic)
    return out


def test_lookalikes_past_their_limit_refuse_the_clip_and_within_it_are_all_scored(monkeypatch):
    safe = np.full((64, 96, 3), 120, np.uint8)
    other = np.full((64, 96, 3), 10, np.uint8)
    lookalikes = _checkers(3)
    pixels = [safe]
    for pic in lookalikes:
        pixels += [other, pic]  # each lookalike follows something else, so it is a cut on the thumbnail
    monkeypatch.setitem(LIMITS, "max_lookalikes", 3)
    frames, facts = _decode_pictures(monkeypatch, pixels)
    assert all(any(np.array_equal(f, pic) for f in frames) for pic in lookalikes)
    monkeypatch.setitem(LIMITS, "max_lookalikes", 2)
    with pytest.raises(decode_worker.Refused) as caught:
        _decode_pictures(monkeypatch, pixels)
    assert caught.value.error == "too_many_cuts"
