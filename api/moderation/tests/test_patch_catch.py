"""A small unsafe patch on a frame that otherwise repeats a safe one is scored, whatever the clock draws.

A real MP4 of two textured scenes that cut every half second, where one return to the first scene carries a patch the
size of a thumbnail's pixel on a 320 x 180 picture (0.44% of it, under the share the first dedup rule allowed). The model
here is the one thing the fake cannot be: it reads a patch, not an average colour. Forty runs (the time slices are
drawn afresh every run), all refused.
"""

import numpy as np
import pytest

from app.config import UNSAFE_CATEGORIES, Settings, policy_of
from classifier import FrameScores
from gate import decode_worker
from gate.service import Gate
from tests.images import video_of

WIDTH, HEIGHT, FPS = 320, 180, 10


def scene(seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    low = rng.integers(60, 180, (6, 8, 3)).astype(np.float32)
    picture = np.kron(low, np.ones((HEIGHT // 6, WIDTH // 8, 1), np.float32))
    return np.clip(picture + rng.normal(0, 4, picture.shape), 0, 255).astype(np.uint8)


class PatchClassifier:
    """Fashion everywhere; unsafe when the frame holds a patch of the marker red (what a model's detector would find)."""

    version = "patch-1"

    def warm_up(self) -> None:
        return None

    def classify(self, frames):
        out = []
        for frame in frames:
            f = frame.astype(np.int16)
            marked = int(((f[..., 0] > 190) & (f[..., 1] < 110) & (f[..., 2] < 110)).sum())
            unsafe = {name: 0.9 if (marked >= 40 and name == "nudity_sexual") else 0.01 for name in UNSAFE_CATEGORIES}
            out.append(FrameScores(fashion=0.95, unsafe=unsafe))
        return out


def clip(patch_at: int, size: int) -> bytes:
    first, second = scene(1), scene(2)
    pictures = []
    for i in range(200):
        picture = first if (i // 5) % 2 == 0 else second
        if i == patch_at:
            picture = picture.copy()
            picture[60 : 60 + size, 100 : 100 + size] = (250, 30, 30)
        pictures.append(picture)
    return video_of(pictures, fps=FPS)


@pytest.mark.parametrize(("size", "runs"), [(16, 40), (12, 10)])
def test_a_small_unsafe_patch_on_a_returning_scene_is_refused_in_every_run(size, runs):
    data = clip(105, size)
    settings = Settings()
    gate = Gate(PatchClassifier(), policy_of(settings), settings)
    outcomes = [gate.moderate("video", [data])["outcome"] for _ in range(runs)]
    assert outcomes.count("refused_unsafe") == runs, outcomes


def test_the_same_clip_without_the_patch_is_allowed():
    settings = Settings()
    gate = Gate(PatchClassifier(), policy_of(settings), settings)
    assert gate.moderate("video", [clip(-1, 16)])["outcome"] == "allowed"


def test_the_patch_is_left_out_by_a_rule_that_only_looks_at_the_mean_and_the_share_of_pixels():
    """What the first rule did: under 6 of mean difference and 0.5% of pixels moved by over 32 is 'the same picture'."""
    first = scene(1)
    patched = first.copy()
    patched[60:76, 100:116] = (250, 30, 30)
    delta = np.abs(patched.astype(np.int16) - first)
    assert float(delta.mean()) < 6.0 and float((delta.max(axis=2) > 32).mean()) <= 0.005
    assert not decode_worker.same_picture(patched, first)
