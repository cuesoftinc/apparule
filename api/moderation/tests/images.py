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
    "white": (255, 255, 255),
}
# Safe decoys: pictures that all read as fashion and differ from each other and from green.
for _i in range(200):
    SCENARIOS[f"decoy{_i}"] = (10 + (_i % 10) * 12, 230 - (_i // 10 % 4) * 15, 10 + (_i // 10 % 10) * 11)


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
    """A clip whose every `per_scenario_frames` frames are one scenario (MPEG-4 part 2 in an MP4, its index last)."""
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


def video_of(pictures: list[np.ndarray], fps: int = 10) -> bytes:
    """A clip of the given RGB pictures, one frame each (MPEG-4 part 2 in an MP4); all the same size."""
    path = Path(tempfile.mkdtemp()) / "clip.mp4"
    h, w = pictures[0].shape[:2]
    writer = cv2.VideoWriter(str(path), cv2.VideoWriter_fourcc(*"mp4v"), fps, (w, h))
    assert writer.isOpened()
    for picture in pictures:
        writer.write(cv2.cvtColor(picture, cv2.COLOR_RGB2BGR))
    writer.release()
    data = path.read_bytes()
    path.unlink()
    return data


def claim(data: bytes, frames: int) -> bytes:
    """An MP4 whose header says it holds `frames` frames: the sample count of its time-to-sample table."""
    out = bytearray(data)
    struct.pack_into(">I", out, out.index(b"stts") + 12, frames)
    return bytes(out)


def frame_chunks(data: bytes) -> list[tuple[int, int]]:
    """(offset, size) of every frame of a clip written by `video`: one chunk holds them all, back to back."""
    sizes_at = data.index(b"stsz")
    count = struct.unpack_from(">I", data, sizes_at + 12)[0]
    sizes = struct.unpack_from(">" + "I" * count, data, sizes_at + 16)
    offset = struct.unpack_from(">I", data, data.index(b"stco") + 12)[0]
    out = []
    for size in sizes:
        out.append((offset, size))
        offset += size
    return out


def mp4_at(times_ms: list[int], audio: bool = False) -> bytes:
    """An MP4 with one frame at each presentation time, written by tests/make_mp4.py."""
    path = Path(tempfile.mkdtemp()) / "clip.mp4"
    here = Path(__file__).with_name("make_mp4.py")
    subprocess.run([sys.executable, str(here), str(path), json.dumps(times_ms), *(["audio"] if audio else [])], check=True, capture_output=True)
    data = path.read_bytes()
    path.unlink()
    return data


def h264_lie(header: str, inband: str) -> bytes:
    """A two-frame H.264 MP4 whose header says `header` (WxH) and whose second
    frame carries parameter sets for `inband`, written by tests/make_h264_lie.py."""
    here = Path(__file__).with_name("make_h264_lie.py")
    with tempfile.TemporaryDirectory() as work:
        path = Path(work) / "clip.mp4"
        subprocess.run([sys.executable, str(here), str(path), header, inband], check=True, capture_output=True)
        return path.read_bytes()


def png_claiming(width: int, height: int) -> bytes:
    """A real small PNG whose header says it is `width` x `height`."""
    out = bytearray(image("fashion", ".png"))
    struct.pack_into(">II", out, 16, width, height)
    return bytes(out)


def pad_mdat(data: bytes, extra: int) -> bytes:
    """An MP4 whose media data box holds `extra` bytes after its last frame."""
    at = data.index(b"mdat") - 4
    end = at + struct.unpack_from(">I", data, at)[0]
    out = bytearray(data[:end] + bytes(extra) + data[end:])
    struct.pack_into(">I", out, at, end - at + extra)
    return bytes(out)
