"""Decoding what was uploaded into frames the classifier can score.

An image is one frame. A video is sampled across its whole length (not just
its start, so nothing can hide after the first seconds): one frame per
1/VIDEO_SAMPLE_FPS seconds, or VIDEO_MAX_FRAMES evenly spaced frames when the
clip is longer than that. A clip over VIDEO_MAX_SECONDS is refused outright.
"""

import os
import tempfile
from dataclasses import dataclass

import cv2
import numpy as np

from app.config import Policy


class UnreadableMedia(ValueError):
    """The file is not a decodable image or video."""


class VideoTooLong(ValueError):
    """The clip is longer than VIDEO_MAX_SECONDS; it is refused, not partly checked."""


@dataclass(frozen=True)
class Frames:
    media: str  # image | video
    frames: list[np.ndarray]


def sniff(data: bytes) -> str | None:
    """image | video, from magic bytes; None for anything else."""
    if data[:3] == b"\xff\xd8\xff" or data[:8] == b"\x89PNG\r\n\x1a\n" or (data[:4] == b"RIFF" and data[8:12] == b"WEBP"):
        return "image"
    if data[4:8] == b"ftyp" or data[:4] == b"\x1a\x45\xdf\xa3" or (data[:4] == b"RIFF" and data[8:12] == b"AVI "):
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


def sample_positions(total_frames: int, fps: float, policy: Policy) -> list[int]:
    """Frame numbers to read: one per 1/sample-fps seconds, capped at
    video_max_frames, each the middle of an equal slice of the whole clip."""
    wanted = max(1, int(total_frames / fps * policy.video_sample_fps))
    count = min(wanted, policy.video_max_frames, total_frames)
    return sorted({min(total_frames - 1, int((i + 0.5) * total_frames / count)) for i in range(count)})


def decode_video(data: bytes, policy: Policy) -> Frames:
    # OpenCV reads video from a path only.
    fd, path = tempfile.mkstemp(suffix=".bin", prefix="gate-")
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        capture = cv2.VideoCapture(path)
        try:
            total = int(capture.get(cv2.CAP_PROP_FRAME_COUNT))
            fps = float(capture.get(cv2.CAP_PROP_FPS))
            if not capture.isOpened() or total < 1 or fps <= 0:
                raise UnreadableMedia("video does not open")
            if total / fps > policy.video_max_seconds:
                raise VideoTooLong(f"video is longer than {policy.video_max_seconds} s")
            frames: list[np.ndarray] = []
            for position in sample_positions(total, fps, policy):
                capture.set(cv2.CAP_PROP_POS_FRAMES, position)
                ok, bgr = capture.read()
                if ok and bgr is not None:
                    frames.append(_fit(_rgb(bgr)))
        finally:
            capture.release()
    finally:
        os.unlink(path)
    if not frames:
        raise UnreadableMedia("video has no readable frames")
    return Frames("video", frames)
