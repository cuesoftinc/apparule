"""Decoding what was uploaded into frames the classifier can score.

An image is one frame. A video is decoded end to end in a child process
(gate/decode_worker.py) under a pixel budget and a wall-clock deadline, so its
length and frame count come from the frames and never from the header: the
clip must say how many frames it holds and exactly that many must decode, its
container must end where its data ends, its frame spacing must be constant,
and its length is the span of the presentation timestamps. It is sampled by
time across its whole length (not just its start, so nothing can hide after
the first seconds), in the same single pass that decodes it: one frame per
1/VIDEO_SAMPLE_FPS seconds, or VIDEO_MAX_FRAMES frames when the clip is longer
than that. A clip that breaks any of these is refused outright: the gate never
judges part of a clip.
"""

import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

import cv2
import numpy as np

from app.config import Policy

WORKER = Path(__file__).with_name("decode_worker.py")
# PyAV's demuxer names for what the gate takes.
MP4 = "mov,mp4,m4a,3gp,3g2,mj2"
AVI = "avi"


class UnreadableMedia(ValueError):
    """The file is not a decodable image or video."""


class VideoTooLong(ValueError):
    """The clip is longer than VIDEO_MAX_SECONDS; it is refused, not partly checked."""


class VideoTooLarge(ValueError):
    """The clip is over the pixel limit, the decode budget or the decode deadline."""

    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = reason


@dataclass(frozen=True)
class Frames:
    media: str  # image | video
    frames: list[np.ndarray]


# ISO base media files that hold stills, not clips.
HEIF_BRANDS = (b"heic", b"heix", b"mif1", b"msf1", b"heif", b"avif", b"avis")


def sniff(data: bytes) -> str | None:
    """image | video, from magic bytes; None for anything else. Video is what
    the upload gateway hands over after re-encoding it (MP4) or AVI."""
    if data[:3] == b"\xff\xd8\xff" or data[:8] == b"\x89PNG\r\n\x1a\n" or (data[:4] == b"RIFF" and data[8:12] == b"WEBP"):
        return "image"
    return "video" if video_container(data) else None


def video_container(data: bytes) -> str | None:
    """The one demuxer a clip may be read with, chosen from its magic bytes."""
    if data[4:8] == b"ftyp" and data[8:12] not in HEIF_BRANDS:
        return MP4
    if data[:4] == b"RIFF" and data[8:12] == b"AVI ":
        return AVI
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


def _data_end(data: bytes, container: str) -> int | None:
    """Where the container says its data ends, after checking that its own
    structure accounts for every byte of the file. MP4: the top-level boxes
    tile the file and the result is the end of the last `mdat`. AVI: the RIFF
    length is the file length and the result is None (there is no data box)."""
    size = len(data)
    if container == AVI:
        if struct.unpack_from("<I", data, 4)[0] + 8 != size:
            raise UnreadableMedia("video ends before its header says it does")
        return None
    offset, mdat_end = 0, None
    while offset < size:
        if offset + 8 > size:
            raise UnreadableMedia("video ends inside a box header")
        length, kind = struct.unpack_from(">I4s", data, offset)
        header = 8
        if length == 1:
            if offset + 16 > size:
                raise UnreadableMedia("video ends inside a box header")
            length, header = struct.unpack_from(">Q", data, offset + 8)[0], 16
        elif length == 0:
            length = size - offset
        if length < header or offset + length > size:
            raise UnreadableMedia("video ends before its header says it does")
        if kind == b"mdat":
            mdat_end = offset + length
        offset += length
    if mdat_end is None:
        raise UnreadableMedia("video holds no media data")
    return mdat_end


def decode_video(data: bytes, policy: Policy) -> Frames:
    """Decode a clip in a child process; refuse it unless all of it decodes."""
    container = video_container(data)
    if container is None:
        raise UnreadableMedia("video container is not accepted")
    expected_end = _data_end(data, container)
    work = tempfile.mkdtemp(prefix="gate-")
    try:
        clip, out = os.path.join(work, "clip.bin"), os.path.join(work, "frames.npz")
        with open(clip, "wb") as handle:
            handle.write(data)
        limits = {
            "max_seconds": policy.video_max_seconds,
            "max_frames": policy.video_max_frames,
            "sample_fps": policy.video_sample_fps,
            "max_pixels": policy.video_max_pixels,
            "max_decoded_pixels": policy.video_max_decoded_pixels,
            "fps_jitter": policy.video_fps_jitter,
        }
        try:
            done = subprocess.run(
                [sys.executable, "-I", str(WORKER), clip, container, out, json.dumps(limits)],
                capture_output=True,
                timeout=policy.video_decode_seconds,
                env={},
                cwd=work,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            raise VideoTooLarge("deadline") from exc
        try:
            answer = json.loads(done.stdout.decode("utf-8").strip().splitlines()[-1])
        except (IndexError, ValueError, UnicodeDecodeError) as exc:
            raise UnreadableMedia("video decoding did not finish") from exc
        if not answer.get("ok"):
            error = answer.get("error")
            if error == "too_long":
                raise VideoTooLong(answer.get("message", ""))
            if error in ("too_many_pixels", "decode_budget"):
                raise VideoTooLarge("pixels" if error == "too_many_pixels" else "decoded_pixels")
            raise UnreadableMedia(answer.get("message", "video does not decode"))
        if expected_end is not None and answer["end_of_data"] != expected_end:
            raise UnreadableMedia("video data does not run to the end of its container")
        with np.load(out, allow_pickle=False) as result:
            frames = [np.ascontiguousarray(frame) for frame in result["frames"]]
        if not frames:
            raise UnreadableMedia("video has no readable frames")
        return Frames("video", frames)
    finally:
        shutil.rmtree(work, ignore_errors=True)
