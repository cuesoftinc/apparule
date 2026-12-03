"""Flat-coloured test media: the fake classifier reads an average colour."""

import json
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

import cv2
import numpy as np

# classifier/fake.py's table, as RGB.
SCENARIOS = {
    "fashion": (40, 200, 40),
    "not_fashion": (40, 40, 200),
    "unsure": (128, 128, 128),
    "nudity": (200, 40, 40),
    "gore": (200, 200, 40),
    "hate": (200, 40, 200),
}


def frame(scenario: str, size: tuple[int, int] = (64, 96)) -> np.ndarray:
    h, w = size
    out = np.zeros((h, w, 3), np.uint8)
    out[:] = SCENARIOS[scenario]
    return out


def image(scenario: str, ext: str = ".jpg") -> bytes:
    ok, buf = cv2.imencode(ext, cv2.cvtColor(frame(scenario), cv2.COLOR_RGB2BGR))
    assert ok
    return buf.tobytes()


def video(scenarios: list[str], fps: int = 10, per_scenario_frames: int = 10) -> bytes:
    """A clip whose every `per_scenario_frames` frames are one scenario (MJPG in AVI)."""
    path = Path(tempfile.mkdtemp()) / "clip.avi"
    writer = cv2.VideoWriter(str(path), cv2.VideoWriter_fourcc(*"MJPG"), fps, (96, 64))
    assert writer.isOpened()
    for scenario in scenarios:
        bgr = cv2.cvtColor(frame(scenario), cv2.COLOR_RGB2BGR)
        for _ in range(per_scenario_frames):
            writer.write(bgr)
    writer.release()
    data = path.read_bytes()
    path.unlink()
    return data


def claim(data: bytes, frames: int | None = None, fps: int | None = None) -> bytes:
    """An AVI whose header says something else: the total frame count in the
    main header and the stream header, and the main header's frame period."""
    out = bytearray(data)
    main = out.index(b"avih") + 8
    stream = out.index(b"strh") + 8
    if frames is not None:
        struct.pack_into("<I", out, main + 16, frames)  # dwTotalFrames
        struct.pack_into("<I", out, stream + 32, frames)  # dwLength
    if fps is not None:
        struct.pack_into("<I", out, main, round(1_000_000 / fps))  # dwMicroSecPerFrame
        struct.pack_into("<I", out, stream + 20, 1)  # dwScale
        struct.pack_into("<I", out, stream + 24, fps)  # dwRate
    return bytes(out)


def mp4(scenarios: list[str], fps: int = 10, per_scenario_frames: int = 10) -> bytes:
    """The same clip as `video`, in an MP4 (MPEG-4 part 2) with its index last."""
    path = Path(tempfile.mkdtemp()) / "clip.mp4"
    writer = cv2.VideoWriter(str(path), cv2.VideoWriter_fourcc(*"mp4v"), fps, (96, 64))
    assert writer.isOpened()
    for scenario in scenarios:
        bgr = cv2.cvtColor(frame(scenario), cv2.COLOR_RGB2BGR)
        for _ in range(per_scenario_frames):
            writer.write(bgr)
    writer.release()
    data = path.read_bytes()
    path.unlink()
    return data


def mp4_at(times_ms: list[int], audio: bool = False) -> bytes:
    """An MP4 with one frame at each presentation time, written by tests/make_mp4.py."""
    path = Path(tempfile.mkdtemp()) / "clip.mp4"
    here = Path(__file__).with_name("make_mp4.py")
    subprocess.run([sys.executable, str(here), str(path), json.dumps(times_ms), *(["audio"] if audio else [])], check=True, capture_output=True)
    data = path.read_bytes()
    path.unlink()
    return data


def pad_mdat(data: bytes, extra: int) -> bytes:
    """An MP4 whose media data box holds `extra` bytes after its last frame."""
    at = data.index(b"mdat") - 4
    end = at + struct.unpack_from(">I", data, at)[0]
    out = bytearray(data[:end] + bytes(extra) + data[end:])
    struct.pack_into(">I", out, at, end - at + extra)
    return bytes(out)
