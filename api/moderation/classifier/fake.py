"""A deterministic stand-in for the model, for tests and local TEST_MODE.

It reads a frame's average colour, so a test paints a flat image to pick the
outcome (see `scenario_image` in tests/images.py). Anything not listed scores
as clean fashion, so local development is not blocked by it.

    green    fashion 0.95            -> allowed
    blue     fashion 0.05            -> refused_not_fashion
    grey     fashion 0.50            -> refused_unsure
    red      fashion 0.90, nudity    -> refused_unsafe
    yellow   fashion 0.90, gore      -> refused_unsafe
    magenta  fashion 0.90, hate      -> refused_unsafe
"""

from collections.abc import Sequence

import numpy as np

from app.config import UNSAFE_CATEGORIES
from classifier import FrameScores

_MARGIN = 30.0


class FakeClassifier:
    version = "fake-1"

    def warm_up(self) -> None:
        return None

    def classify(self, frames: Sequence[np.ndarray]) -> list[FrameScores]:
        return [self._one(frame) for frame in frames]

    def _one(self, frame: np.ndarray) -> FrameScores:
        r, g, b = (float(c) for c in frame.reshape(-1, 3).mean(axis=0))
        fashion, hit = 0.9, None
        if g > r + _MARGIN and g > b + _MARGIN:
            fashion = 0.95
        elif b > r + _MARGIN and b > g + _MARGIN:
            fashion = 0.05
        elif max(r, g, b) - min(r, g, b) < 25 and 90 <= (r + g + b) / 3 <= 170:
            fashion = 0.5
        elif r > g + _MARGIN and r > b + _MARGIN:
            hit = "nudity_sexual"
        elif r > b + _MARGIN and g > b + _MARGIN and abs(r - g) < _MARGIN:
            hit = "gore_violence"
        elif r > g + _MARGIN and b > g + _MARGIN:
            hit = "hate_symbols"
        unsafe = {name: 0.9 if name == hit else 0.01 for name in UNSAFE_CATEGORIES}
        return FrameScores(fashion=fashion, unsafe=unsafe)
