"""A one-frame unsafe patch on a cut, on the frame before it or on the frame after it is refused in every run.

Real MP4s of two textured scenes that cut every second, 10 s long, with the patch of test_patch_catch (16 px, a model that
reads a patch) on the cut frame (the first of the new scene), the frame before it (the last of the old scene) or the frame
after it. Only the cut is a cut: a patch moves the picture by less than the cut limit, so the frames next to it are scored
because they are next to it. Forty runs each at 10 and at 30 fps (the time slices are drawn afresh every run), all refused.
"""

import pytest

from app.config import Settings, policy_of
from gate.service import Gate
from tests.budgets import LARGE
from tests.images import video_of
from tests.test_patch_catch import PatchClassifier, scene

SIZE = 16
SECONDS = 10


def clip(fps: int, patch_at: int) -> bytes:
    first, second = scene(1), scene(2)
    pictures = []
    for i in range(SECONDS * fps):
        picture = first if (i // fps) % 2 == 0 else second
        if i == patch_at:
            picture = picture.copy()
            picture[60 : 60 + SIZE, 100 : 100 + SIZE] = (250, 30, 30)
        pictures.append(picture)
    return video_of(pictures, fps=fps)


def gate() -> Gate:
    settings = Settings(**LARGE)
    return Gate(PatchClassifier(), policy_of(settings), settings)


@pytest.mark.parametrize("fps", [10, 30])
@pytest.mark.parametrize("offset", [-1, 0, 1], ids=["before-the-cut", "on-the-cut", "after-the-cut"])
def test_a_one_frame_patch_next_to_a_cut_is_refused_in_every_run(fps, offset):
    data = clip(fps, 5 * fps + offset)
    outcomes = [gate().moderate("video", [data])["outcome"] for _ in range(40)]
    assert outcomes.count("refused_unsafe") == 40, outcomes


@pytest.mark.parametrize("fps", [10, 30])
def test_the_same_clips_without_the_patch_are_allowed(fps):
    assert gate().moderate("video", [clip(fps, -1)])["outcome"] == "allowed"
