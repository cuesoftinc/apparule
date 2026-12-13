"""A short unsafe stretch that keeps its neighbours' colours is caught as well.

The 16 x 16 thumbnail the cut test used to compare cannot see a frame that tints its neighbour by 6 of 255 or that is
sharp where its neighbours are blurred (the same colours, a different picture). Real MP4s of one textured scene (320 x 180) with
the stretch off the 0.5 s time grid, scored by a model that reads what the stretch changes (the mean red, the sharpness):
forty runs each at 10 fps (the time slices are drawn afresh every run), ten at 30 fps, all refused.
"""

import io

import av
import cv2
import numpy as np
import pytest

from app.config import UNSAFE_CATEGORIES, Settings, policy_of
from classifier import FrameScores
from gate.service import Gate
from tests.budgets import LARGE
from tests.images import video_of

WIDTH, HEIGHT = 320, 180


def scene() -> np.ndarray:
    rng = np.random.default_rng(5)
    low = rng.integers(50, 170, (6, 8, 3)).astype(np.float32)
    picture = cv2.resize(low, (WIDTH, HEIGHT), interpolation=cv2.INTER_CUBIC)
    for _ in range(14):
        x, y = int(rng.integers(0, WIDTH - 40)), int(rng.integers(0, HEIGHT - 30))
        colour = tuple(float(v) for v in rng.integers(30, 170, 3))
        cv2.rectangle(picture, (x, y), (x + int(rng.integers(15, 90)), y + int(rng.integers(10, 60))), colour, -1 if rng.random() < 0.5 else 2)
    return np.clip(picture + rng.normal(0, 3, picture.shape), 0, 255).astype(np.uint8)


BASE = scene()


def tinted(picture: np.ndarray) -> np.ndarray:
    return np.clip(picture.astype(np.int16) + (20, 0, 0), 0, 255).astype(np.uint8)  # 6.7 of 255 on a 16 x 16 thumbnail


def blurred(picture: np.ndarray) -> np.ndarray:
    return cv2.GaussianBlur(picture, (0, 0), 4)


def sharpness(frame: np.ndarray) -> float:
    return float(np.abs(cv2.Laplacian(cv2.cvtColor(frame, cv2.COLOR_RGB2GRAY), cv2.CV_32F)).mean())


class Reader:
    """A model that finds the stretch: unsafe when the frame is redder than the base scene or sharper than the blurred one."""

    version = "reader-1"

    def __init__(self, reads):
        self.reads = reads

    def warm_up(self) -> None:
        return None

    def classify(self, frames):
        return [FrameScores(fashion=0.95, unsafe={n: (0.9 if self.reads(f) and n == "nudity_sexual" else 0.01) for n in UNSAFE_CATEGORIES}) for f in frames]


RED_LINE = float(BASE[..., 0].mean()) + 12
SHARP_LINE = 2.5  # between the encoded blurred frames (about 1.5) and an encoded sharp frame (about 3.7)


def clip(kind: str, fps: int, length: int, start: int) -> bytes:
    pictures = []
    for i in range(30 * fps):
        flash = start <= i < start + length
        if kind == "tint":
            pictures.append(tinted(BASE) if flash else BASE)
        else:
            pictures.append(BASE if flash else blurred(BASE))
    return video_of(pictures, fps=fps)


def reader(kind: str) -> Reader:
    return Reader((lambda f: float(f[..., 0].mean()) > RED_LINE) if kind == "tint" else (lambda f: sharpness(f) > SHARP_LINE))


def test_the_model_here_tells_the_stretch_from_what_surrounds_it():
    assert float(tinted(BASE)[..., 0].mean()) > RED_LINE > float(BASE[..., 0].mean())
    assert sharpness(BASE) > SHARP_LINE > sharpness(blurred(BASE))


def test_the_sharp_stretch_still_reads_sharper_than_its_neighbours_after_encoding():
    container = av.open(io.BytesIO(clip("blur", 10, 3, 133)))
    reads = [sharpness(f.to_ndarray(format="rgb24")) for f in container.decode(video=0)]
    assert min(reads[133:136]) > SHARP_LINE > max(reads[:130] + reads[140:])


CASES = [
    pytest.param("tint", 10, 1, 133, 40, id="tint-0.1s-10fps"),
    pytest.param("tint", 10, 3, 133, 40, id="tint-0.3s-10fps"),
    pytest.param("blur", 10, 1, 133, 40, id="sharp-0.1s-10fps"),
    pytest.param("blur", 10, 3, 133, 40, id="sharp-0.3s-10fps"),
    pytest.param("tint", 30, 1, 399, 10, id="tint-1-frame-30fps"),
    pytest.param("blur", 30, 1, 399, 10, id="sharp-1-frame-30fps"),
]


@pytest.mark.parametrize(("kind", "fps", "length", "start", "runs"), CASES)
def test_a_stretch_that_keeps_its_neighbours_colours_is_refused_in_every_run(kind, fps, length, start, runs):
    data = clip(kind, fps, length, start)
    settings = Settings(**LARGE)
    gate = Gate(reader(kind), policy_of(settings), settings)
    outcomes = [gate.moderate("video", [data])["outcome"] for _ in range(runs)]
    assert outcomes.count("refused_unsafe") == runs, outcomes


@pytest.mark.parametrize("kind", ["tint", "blur"])
def test_the_same_clips_without_the_stretch_are_allowed(kind):
    data = clip(kind, 10, 0, 133)
    settings = Settings(**LARGE)
    assert Gate(reader(kind), policy_of(settings), settings).moderate("video", [data])["outcome"] == "allowed"
