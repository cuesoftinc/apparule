"""Flat-coloured test media: the fake classifier reads an average colour."""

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
