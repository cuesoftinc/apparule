"""Decoding what was uploaded into frames the classifier can score.

An image is one frame. A video (always an MP4: the upload gateway re-encodes
every clip itself) is decoded end to end in a child process
(gate/decode_worker.py) under a pixel budget and a wall-clock deadline, so its
length and frame count come from the frames and never from the header: the
clip must say how many frames it holds and exactly that many must decode, its
container must end where its data ends, its frame spacing must be constant,
and its length is the span of the presentation timestamps. The child first
reads every packet's timestamp without decoding, so the final length is known
before a frame is picked; it then cuts that length into equal slices (one per
1/VIDEO_SAMPLE_FPS seconds: a clip with more slices than VIDEO_MAX_FRAMES is
longer than the budget allows and is refused, never sampled more thinly) and
scores the frame at a random time inside each, drawn afresh for every slice and
every clip. It also scores, for safety only, every frame where
the picture cuts, and the frame before and the frame after each cut (up to
VIDEO_MAX_CUTS to pictures new on a 16 x 16 thumbnail, and the rest of
MAX_REQUEST_FRAMES for a lookalike of a scored frame; a clip with more is
refused). A stretch of a second or more is
therefore always scored, a shorter one that starts with a cut is scored
wherever it falls, and only a shorter one that moves the picture by less than
the cut limit (a small patch, a fade) can fall between the scored frames. A clip that breaks any of these checks is refused outright: the
gate never judges part of a clip.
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
# All the child gets: no service secret, and few threads and malloc arenas, each
# of which reserves address space the child's memory cap counts.
CHILD_ENV = {"MALLOC_ARENA_MAX": "2", "OPENBLAS_NUM_THREADS": "1", "OMP_NUM_THREADS": "1"}
# PyAV's demuxer names for what the gate takes.
MP4 = "mov,mp4,m4a,3gp,3g2,mj2"


class UnreadableMedia(ValueError):
    """The file is not a decodable image or video."""


class VideoTooLong(ValueError):
    """The clip is longer than VIDEO_MAX_SECONDS; it is refused, not partly checked."""


class ImageTooLarge(ValueError):
    """The image's header says it is over IMAGE_MAX_PIXELS; it is refused before it is decoded."""


class VideoTooLarge(ValueError):
    """The clip is over the pixel limit, the decode budget, the decode memory cap, the decode deadline, the cut limit or the request's frame budget."""

    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = reason


@dataclass(frozen=True)
class Frames:
    media: str  # image | video
    frames: list[np.ndarray]
    # How many of the last `frames` are cuts, scored for safety only.
    cuts: int = 0
    # Pixels decoded to make them (every frame of a clip), counted against the request's decode budget.
    decoded_pixels: int = 0


# ISO base media files that hold stills, not clips.
HEIF_BRANDS = (b"heic", b"heix", b"mif1", b"msf1", b"heif", b"avif", b"avis")


def sniff(data: bytes) -> str | None:
    """image | video, from magic bytes; None for anything else. Video is what
    the upload gateway hands over after re-encoding it: always an MP4."""
    if data[:3] == b"\xff\xd8\xff" or data[:8] == b"\x89PNG\r\n\x1a\n" or (data[:4] == b"RIFF" and data[8:12] == b"WEBP"):
        return "image"
    return "video" if video_container(data) else None


def video_container(data: bytes) -> str | None:
    """The one demuxer a clip may be read with, chosen from its magic bytes."""
    if data[4:8] == b"ftyp" and data[8:12] not in HEIF_BRANDS:
        return MP4
    return None


def _rgb(bgr: np.ndarray) -> np.ndarray:
    return np.ascontiguousarray(cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB))


def _fit(rgb: np.ndarray, edge: int = 2048) -> np.ndarray:
    h, w = rgb.shape[:2]
    scale = edge / max(h, w)
    if scale >= 1:
        return rgb
    return cv2.resize(rgb, (max(1, round(w * scale)), max(1, round(h * scale))), interpolation=cv2.INTER_AREA)


def image_size(data: bytes) -> tuple[int, int]:
    """Width and height from the file's own header, without decoding it. JPEG:
    the first start-of-frame marker; PNG: IHDR; WebP: the VP8, VP8L or VP8X header."""
    try:
        if data[:3] == b"\xff\xd8\xff":
            at, end = 2, min(len(data), 1 << 20)  # the frame header comes long before a megabyte of metadata
            while at + 9 <= end:
                if data[at] != 0xFF:
                    at += 1
                    continue
                marker = data[at + 1]
                if marker == 0xFF:
                    at += 1
                    continue
                if marker in (0x01, 0xD8) or 0xD0 <= marker <= 0xD7:
                    at += 2
                    continue
                if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
                    height, width = struct.unpack_from(">HH", data, at + 5)
                    return width, height
                at += 2 + struct.unpack_from(">H", data, at + 2)[0]
        elif data[:8] == b"\x89PNG\r\n\x1a\n":
            width, height = struct.unpack_from(">II", data, 16)
            return width, height
        elif data[:4] == b"RIFF" and data[8:12] == b"WEBP":
            kind = data[12:16]
            if kind == b"VP8 " and data[23:26] == b"\x9d\x01\x2a":
                width, height = struct.unpack_from("<HH", data, 26)
                return width & 0x3FFF, height & 0x3FFF
            if kind == b"VP8L" and data[20] == 0x2F:
                bits = struct.unpack_from("<I", data, 21)[0]
                return (bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1
            if kind == b"VP8X":
                return int.from_bytes(data[24:27], "little") + 1, int.from_bytes(data[27:30], "little") + 1
    except (struct.error, IndexError):
        pass
    raise UnreadableMedia("image size is not in its header")


def decode_image(data: bytes, max_pixels: int) -> Frames:
    width, height = image_size(data)
    if width < 1 or height < 1:
        raise UnreadableMedia("image has no size")
    if width * height > max_pixels:
        raise ImageTooLarge(f"image is {width}x{height}")
    # IMREAD_COLOR applies the EXIF orientation; the gateway has already
    # rotated and stripped it, so this is belt and braces.
    bgr = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR)
    if bgr is None or bgr.size == 0:
        raise UnreadableMedia("image does not decode")
    return Frames("image", [_fit(_rgb(bgr))])


def _data_end(data: bytes) -> int:
    """Where the MP4 says its data ends, after checking that its own structure
    accounts for every byte of the file: the top-level boxes tile the file and
    the result is the end of the last `mdat`."""
    size = len(data)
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


def decode_limits(policy: Policy, sample_phase: float | None = None, pixels_left: int | None = None) -> dict:
    """What the decoding child is told: the policy's limits for one clip (`sample_phase` fixes the time sample, for tests;
    `pixels_left` is what remains of the request's decode budget)."""
    return {
        "max_seconds": policy.clip_seconds,
        "max_frames": policy.video_max_frames,
        "sample_fps": policy.video_sample_fps,
        "max_cuts": policy.video_max_cuts,
        "max_lookalikes": policy.max_request_frames - policy.video_max_frames - policy.video_max_cuts,
        "cut_threshold": policy.video_cut_threshold,
        "cut_adapt": policy.video_cut_adapt,
        "cut_ceiling": policy.video_cut_ceiling,
        "cut_distinct": policy.video_cut_distinct,
        "frame_edge": policy.video_frame_edge,
        "max_pixels": policy.video_max_pixels,
        "max_decoded_pixels": policy.video_max_decoded_pixels if pixels_left is None else min(policy.video_max_decoded_pixels, pixels_left),
        "max_memory_bytes": policy.video_decode_memory_bytes,
        "fps_jitter": policy.video_fps_jitter,
        "sample_phase": sample_phase,
    }


def decode_video(data: bytes, policy: Policy, sample_phase: float | None = None, seconds_left: float | None = None, pixels_left: int | None = None) -> Frames:
    """Decode a clip in a child process; refuse it unless all of it decodes.
    `sample_phase` (0 to under 1 of a slice) fixes where in each slice the frame
    is taken; left out, it is random. `seconds_left` is what remains of the
    request's deadline: the child is killed at the sooner of that and
    VIDEO_DECODE_SECONDS, and none is started when nothing remains. `pixels_left`
    is what remains of the request's VIDEO_MAX_DECODED_PIXELS."""
    deadline = policy.video_decode_seconds if seconds_left is None else min(policy.video_decode_seconds, seconds_left)
    if deadline <= 0:
        raise VideoTooLarge("deadline")
    container = video_container(data)
    if container is None:
        raise UnreadableMedia("video container is not accepted")
    expected_end = _data_end(data)
    work = tempfile.mkdtemp(prefix="gate-")
    try:
        clip, out = os.path.join(work, "clip.bin"), os.path.join(work, "frames.npz")
        with open(clip, "wb") as handle:
            handle.write(data)
        limits = decode_limits(policy, sample_phase, pixels_left)
        try:
            done = subprocess.run(
                [sys.executable, "-I", str(WORKER), clip, container, out, json.dumps(limits)],
                capture_output=True,
                timeout=deadline,
                env=CHILD_ENV,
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
            reasons = {"too_many_pixels": "pixels", "decode_budget": "decoded_pixels", "too_many_cuts": "cuts", "out_of_memory": "memory"}
            if error in reasons:
                raise VideoTooLarge(reasons[error])
            raise UnreadableMedia(answer.get("message", "video does not decode"))
        if answer["end_of_data"] != expected_end:
            raise UnreadableMedia("video data does not run to the end of its container")
        with np.load(out, allow_pickle=False) as result:
            frames = [np.ascontiguousarray(frame) for frame in result["frames"]]
        if not frames:
            raise UnreadableMedia("video has no readable frames")
        return Frames("video", frames, cuts=int(answer.get("cut_frames", 0)), decoded_pixels=int(answer.get("decoded_pixels", 0)))
    finally:
        shutil.rmtree(work, ignore_errors=True)
