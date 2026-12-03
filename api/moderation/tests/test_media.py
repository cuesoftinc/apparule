"""Video decoding fails closed: length and frames come from decoding, never from the header."""

import struct

import cv2
import pytest

from app.config import Settings, policy_of
from classifier.fake import FakeClassifier
from gate import media
from gate.service import Gate, GateError
from tests.images import claim, image, video


def gate_for(**overrides) -> Gate:
    settings = Settings(**overrides)
    return Gate(FakeClassifier(), policy_of(settings), settings)


def refused(gate: Gate, clip: bytes) -> GateError:
    with pytest.raises(GateError) as caught:
        gate.moderate("video", [clip])
    return caught.value


# 10 s at 10 fps; unsafe only in the second half.
HIDDEN = video(["fashion"] * 5 + ["nudity"] * 5)


def test_a_header_claiming_fewer_frames_does_not_hide_the_tail():
    # The header says 5 frames; sampling by that would only ever see the first half.
    assert claim(HIDDEN, frames=5) != HIDDEN
    verdict = gate_for().moderate("video", [claim(HIDDEN, frames=5)])
    assert (verdict["outcome"], verdict["items"][0]["frames"]) == ("refused_unsafe", 10)


def test_a_header_claiming_more_frames_than_decode_is_unreadable():
    error = refused(gate_for(), claim(HIDDEN, frames=100_000))
    assert (error.status, error.code) == (422, "undecodable_image")


def test_a_frame_rate_claim_cannot_shrink_the_length():
    # 200 frames; the header says 1000 fps, so a header-only length is 0.2 s.
    clip = claim(video(["fashion"] * 20), fps=1000)
    assert refused(gate_for(video_max_seconds=1), clip).code == "video_too_long"
    assert gate_for(video_max_seconds=5).moderate("video", [clip])["outcome"] == "allowed"


def test_the_length_is_what_decodes_not_what_the_header_counts():
    clip = claim(video(["fashion"] * 13), frames=5)  # 13 s
    assert refused(gate_for(video_max_seconds=10), clip).code == "video_too_long"


def test_a_truncated_clip_is_refused_not_judged_on_its_first_part():
    error = refused(gate_for(), HIDDEN[: len(HIDDEN) // 2])
    assert (error.status, error.code) == (422, "undecodable_image")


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


@pytest.mark.parametrize("which", [0, 5, 15])
def test_an_unreadable_frame_refuses_the_clip(which):
    clip = bytearray(video(["fashion"] * 4))
    offset, size = _frame_chunks(bytes(clip))[which]
    clip[offset : offset + size] = bytes([0x13]) * size
    error = refused(gate_for(), bytes(clip))
    assert (error.status, error.code) == (422, "undecodable_image")


class _Capture:
    """A capture that reads fine except that one frame will not decode."""

    def __init__(self, bad: int):
        self.bad, self.at = bad, -1

    def grab(self):
        self.at += 1
        return self.at < 20

    def retrieve(self):
        return (False, None) if self.at == self.bad else (True, image_bgr())

    def release(self):
        pass


def image_bgr():
    import numpy as np

    return np.zeros((8, 8, 3), np.uint8)


def test_a_sampled_frame_that_will_not_decode_refuses_the_clip(monkeypatch):
    monkeypatch.setattr(media.cv2, "VideoCapture", lambda path: _Capture(bad=5))
    with pytest.raises(media.UnreadableMedia):
        media._read("unused", [5, 15])


def test_every_sampled_frame_is_returned_when_all_decode(monkeypatch):
    monkeypatch.setattr(media.cv2, "VideoCapture", lambda path: _Capture(bad=99))
    assert len(media._read("unused", [5, 15])) == 2


def test_a_clip_that_stops_before_a_sample_is_refused(monkeypatch):
    monkeypatch.setattr(media.cv2, "VideoCapture", lambda path: _Capture(bad=99))
    with pytest.raises(media.UnreadableMedia):
        media._read("unused", [5, 25])


def test_a_clip_with_no_frame_rate_is_unreadable(monkeypatch):
    class Silent(_Capture):
        def isOpened(self):
            return True

        def get(self, prop):
            return 0.0

    monkeypatch.setattr(media.cv2, "VideoCapture", lambda path: Silent(bad=99))
    with pytest.raises(media.UnreadableMedia, match="frame rate"):
        media._scan("unused", policy_of(Settings()))


def test_decoding_stops_as_soon_as_a_clip_passes_the_limit(monkeypatch):
    class Endless(_Capture):
        grabbed = 0

        def isOpened(self):
            return True

        def get(self, prop):
            return 10.0 if prop == cv2.CAP_PROP_FPS else 0.0

        def grab(self):
            Endless.grabbed += 1
            return True

    monkeypatch.setattr(media.cv2, "VideoCapture", lambda path: Endless(bad=99))
    with pytest.raises(media.VideoTooLong):
        media._scan("unused", policy_of(Settings(video_max_seconds=2)))
    assert Endless.grabbed == 21


def test_heif_stills_are_not_videos():
    heic = b"\x00\x00\x00\x18ftypheic" + b"\x00" * 16
    mp4 = b"\x00\x00\x00\x18ftypisom" + b"\x00" * 16
    assert (media.sniff(heic), media.sniff(mp4)) == (None, "video")
    assert media.sniff(image("fashion")) == "image"
