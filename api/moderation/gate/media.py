"""Decoding what was uploaded into frames the classifier can score.

An image is one frame. A video is decoded end to end first, so its length and
frame count come from the frames and never from the header; it is then sampled
across its whole length (not just its start, so nothing can hide after the
first seconds): one frame per 1/VIDEO_SAMPLE_FPS seconds, or VIDEO_MAX_FRAMES
evenly spaced frames when the clip is longer than that. A clip over
VIDEO_MAX_SECONDS, one that stops decoding early and one with a sampled frame
that will not decode are refused outright: the gate never judges part of a clip.
"""

import math
import os
import tempfile
from dataclasses import dataclass

import cv2
import numpy as np

from app.config import Policy

# Ceiling on the frame rate the length check believes: a clip claiming more is
# measured as if it ran at this rate, so a lying header cannot shrink its length.
MAX_FPS = 120.0
# A clip must decode at least this share of the frames its header counts.
COMPLETE_MIN = 0.9


class UnreadableMedia(ValueError):
    """The file is not a decodable image or video."""


class VideoTooLong(ValueError):
    """The clip is longer than VIDEO_MAX_SECONDS; it is refused, not partly checked."""


@dataclass(frozen=True)
class Frames:
    media: str  # image | video
    frames: list[np.ndarray]


# ISO base media files that hold stills, not clips.
HEIF_BRANDS = (b"heic", b"heix", b"mif1", b"msf1", b"heif", b"avif", b"avis")


def sniff(data: bytes) -> str | None:
    """image | video, from magic bytes; None for anything else."""
    if data[:3] == b"\xff\xd8\xff" or data[:8] == b"\x89PNG\r\n\x1a\n" or (data[:4] == b"RIFF" and data[8:12] == b"WEBP"):
        return "image"
    if data[4:8] == b"ftyp":
        return None if data[8:12] in HEIF_BRANDS else "video"
    if data[:4] == b"\x1a\x45\xdf\xa3" or (data[:4] == b"RIFF" and data[8:12] == b"AVI "):
        return "video"
    return None


def _rgb(bgr: np.ndarray) -> np.ndarray:
    return np.ascontiguousarray(cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB))


def _fit(rgb: np.ndarray, edge: int = 2048) -> np.ndarray:
    h, w = rgb.shape[:2]
    scale = edge / max(h, w)
    if scale >= 1:
        return rgb
    return cv2.resize(rgb, (max(1, round(w * scale)), max(1, round(h * scale))), interpolation=cv2.INTER_AREA)


def decode_image(data: bytes) -> Frames:
    # IMREAD_COLOR applies the EXIF orientation; the gateway has already
    # rotated and stripped it, so this is belt and braces.
    bgr = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR)
    if bgr is None or bgr.size == 0:
        raise UnreadableMedia("image does not decode")
    return Frames("image", [_fit(_rgb(bgr))])


def sample_positions(total_frames: int, seconds: float, policy: Policy) -> list[int]:
    """Frame numbers to read: one per 1/sample-fps seconds, capped at
    video_max_frames, each the middle of an equal slice of the whole clip.
    `total_frames` and `seconds` are what decoding found, never the header."""
    wanted = max(1, int(seconds * policy.video_sample_fps))
    count = min(wanted, policy.video_max_frames, total_frames)
    return sorted({min(total_frames - 1, int((i + 0.5) * total_frames / count)) for i in range(count)})


@dataclass(frozen=True)
class Scan:
    frames: int
    seconds: float


def _scan(path: str, policy: Policy) -> Scan:
    """Decode the whole clip once and measure it from what decodes.

    The header's frame count and rate are only hints: a clip can claim a few
    seconds and hold hours. The length is the larger of the last decoded
    frame's timestamp and the decoded count over the header rate, and decoding
    stops, refusing the clip, as soon as either passes the limit. A clip that
    ends before its header says it should, or whose frames stop decoding
    partway, is unreadable: nothing is judged on a part of it."""
    capture = cv2.VideoCapture(path)
    try:
        if not capture.isOpened():
            raise UnreadableMedia("video does not open")
        claimed = int(capture.get(cv2.CAP_PROP_FRAME_COUNT))
        fps = float(capture.get(cv2.CAP_PROP_FPS))
        if not math.isfinite(fps) or fps <= 0:
            raise UnreadableMedia("video has no frame rate")
        fps = min(fps, MAX_FPS)
        decoded, last = 0, 0.0
        while capture.grab():
            decoded += 1
            stamp = capture.get(cv2.CAP_PROP_POS_MSEC)
            if math.isfinite(stamp) and stamp > 0:
                last = max(last, stamp / 1000.0)
            if max(last, decoded / fps) > policy.video_max_seconds:
                raise VideoTooLong(f"video is longer than {policy.video_max_seconds} s")
        if decoded < 1:
            raise UnreadableMedia("video has no readable frames")
        if claimed > 0 and decoded < claimed * COMPLETE_MIN:
            raise UnreadableMedia("video stops decoding before its end")
        return Scan(decoded, max(last, decoded / fps))
    finally:
        capture.release()


def _read(path: str, positions: list[int]) -> list[np.ndarray]:
    """The frames at `positions`, read in order without seeking. Any one that
    will not decode refuses the clip."""
    wanted = set(positions)
    capture = cv2.VideoCapture(path)
    frames: list[np.ndarray] = []
    try:
        for index in range(positions[-1] + 1):
            if not capture.grab():
                raise UnreadableMedia("video stops decoding before a sampled frame")
            if index in wanted:
                ok, bgr = capture.retrieve()
                if not ok or bgr is None or bgr.size == 0:
                    raise UnreadableMedia("a sampled video frame does not decode")
                frames.append(_fit(_rgb(bgr)))
    finally:
        capture.release()
    if len(frames) != len(positions):
        raise UnreadableMedia("video has unreadable sampled frames")
    return frames


def decode_video(data: bytes, policy: Policy) -> Frames:
    # OpenCV reads video from a path only.
    fd, path = tempfile.mkstemp(suffix=".bin", prefix="gate-")
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        scan = _scan(path, policy)
        return Frames("video", _read(path, sample_positions(scan.frames, scan.seconds, policy)))
    finally:
        os.unlink(path)
