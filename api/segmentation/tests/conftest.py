import json
import os
from pathlib import Path

import numpy as np
import pytest

# Settings fail fast without these; tests never reach Kafka or storage.
os.environ.setdefault("KAFKA_BROKERS", "localhost:9094")
os.environ.setdefault("STORAGE_BUCKET", "test-bucket")
os.environ.setdefault("STORAGE_PREFIX", "apparule/test")

from contract import Contract  # noqa: E402
from pose.detector import Detection, Landmark  # noqa: E402
from storage import ObjectMissing  # noqa: E402

# In the image the schemas are copied to ./contract; in the repo they live
# in api/common/contract.
CONTRACT_DIR = Path(os.environ.get("CONTRACT_DIR", Path(__file__).resolve().parents[2] / "common" / "contract"))


class MemoryStore:
    bucket = "test-bucket"

    def __init__(self):
        self.objects: dict[str, bytes] = {}

    async def get(self, key: str) -> bytes:
        if key not in self.objects:
            raise ObjectMissing(key)
        return self.objects[key]

    async def put(self, key: str, data: bytes, content_type: str) -> None:
        self.objects[key] = data


@pytest.fixture(scope="session")
def contract() -> Contract:
    return Contract(CONTRACT_DIR)


@pytest.fixture
def store() -> MemoryStore:
    return MemoryStore()


def example(name: str) -> dict:
    return json.loads((CONTRACT_DIR / "examples" / f"{name}.json").read_text(encoding="utf-8"))


# -- a synthetic person ------------------------------------------------------
#
# A 1000 x 1600 image with a standing figure: landmarks placed where
# MediaPipe would put them, and a mask drawn as torso, legs and arms. `side`
# turns the figure: shoulders foreshortened and one shoulder deeper.

W, H = 1000, 1600


def person(pose: str = "front", *, size: tuple[int, int] = (W, H), **moves: tuple[float, float]) -> Detection:
    """`size` is the image (width, height) the figure is drawn in; every position is a fraction of it."""
    w, h = size
    side = pose == "side"
    half_shoulder = 0.05 if side else 0.11
    half_hip = 0.07 if side else 0.08
    points = {
        0: (0.50, 0.12),  # nose
        11: (0.50 + half_shoulder, 0.25),
        12: (0.50 - half_shoulder, 0.25),
        13: (0.50 + half_shoulder + 0.03, 0.40),
        14: (0.50 - half_shoulder - 0.03, 0.40),
        15: (0.50 + (0.10 if side else 0.20), 0.53),
        16: (0.50 - (0.10 if side else 0.20), 0.53),
        23: (0.50 + half_hip, 0.52),
        24: (0.50 - half_hip, 0.52),
        25: (0.50 + half_hip, 0.72),
        26: (0.50 - half_hip, 0.72),
        27: (0.50 + half_hip, 0.92),
        28: (0.50 - half_hip, 0.92),
    }
    points.update({int(i): xy for i, xy in moves.items()})
    landmarks = [Landmark(0.5, 0.5, 0.0, 0.0) for _ in range(33)]
    for i, (x, y) in points.items():
        z = 0.0
        if i == 11:
            z = -0.2 if side else -0.02
        if i == 12:
            z = 0.0
        landmarks[i] = Landmark(x, y, z, 0.95)

    mask = np.zeros((h, w), dtype=bool)
    torso = 0.08 if side else 0.12
    mask[int(0.08 * h) : int(0.17 * h), int(0.46 * w) : int(0.54 * w)] = True  # head
    mask[int(0.17 * h) : int(0.22 * h), int(0.47 * w) : int(0.53 * w)] = True  # neck
    mask[int(0.22 * h) : int(0.60 * h), int((0.5 - torso) * w) : int((0.5 + torso) * w)] = True  # torso
    leg = 0.035 if not side else 0.05
    for cx in (0.5,) if side else (0.42, 0.58):
        mask[int(0.60 * h) : int(0.94 * h), int((cx - leg) * w) : int((cx + leg) * w)] = True  # legs
        if not side:
            for x in (cx - leg, cx + 0.6 * leg):
                mask[int(0.87 * h) : int(0.92 * h), int(x * w) : int((x + 0.4 * leg) * w)] = False  # narrower above the ankles
    if not side:
        for sign in (1, -1):  # arms, clear of the torso
            x0 = 0.5 + sign * 0.17
            lo, hi = sorted((x0 - 0.025, x0 + 0.025))
            mask[int(0.25 * h) : int(0.55 * h), int(lo * w) : int(hi * w)] = True
    return Detection(w, h, 1, landmarks, mask)


BODIES = Path(__file__).parent / "fixtures" / "bodies"


def body(name: str) -> tuple[Detection, Detection, float, dict[str, float]]:
    """A made-up body no fit has seen: what the models found in its front and side photo, its height, and its tape by the tailor's definitions."""
    z = np.load(BODIES / f"{name}.npz")
    views = []
    for pose in ("front", "side"):
        h, w = z[f"{pose}_size"]
        landmarks = [Landmark(float(x) / w, float(y) / h, 0.0, 0.95) for x, y in z[f"{pose}_points"]]
        if pose == "side":
            landmarks[11] = Landmark(landmarks[11].x, landmarks[11].y, -0.2, 0.95)
        views.append(Detection(int(w), int(h), 1, landmarks, np.unpackbits(z[pose])[: h * w].reshape(h, w).astype(bool)))
    return views[0], views[1], float(z["height_cm"]), json.loads(str(z["tape"]))


class FakeAnalyzer:
    """Returns the queued detections in order, one per analyzed image."""

    def __init__(self, *detections: Detection):
        self.queue = list(detections)

    def analyze(self, bgr):
        return self.queue.pop(0)

    def close(self):
        pass
