"""The tailor's measures from the outlines: for each template and measure a straight fit over the readings of outline.py, each taken as a share of
the stature, so a body twice as tall reads twice as large. Fitted by ridge regression on our own made-up bodies (Anny, CC0 assets), each measured on
its mesh by the tailor's definitions (benchmark/body_truth.py, docs/capture-qc.md). outline_models.json is written by the fit; do not edit it."""

import json
from dataclasses import dataclass
from functools import cache
from pathlib import Path

import numpy as np


@dataclass(frozen=True)
class OutlineModels:
    readings: tuple[str, ...]
    low: np.ndarray  # the range of each reading over the fitted bodies, as shares of the stature
    high: np.ndarray
    slack: float  # how far outside that range a reading may lie, in range widths
    outside_max: float  # the share of readings that may lie further out before nothing is measured
    fits: dict[tuple[str, str], np.ndarray]  # (template, measure) -> intercept, one weight a reading, weight of the stature in metres

    def shares(self, readings: dict[str, float], height_cm: float) -> np.ndarray | None:
        """The readings as the fits take them, or None when one is missing or the outline is like none of the fitted bodies."""
        x = np.array([readings.get(name, np.nan) for name in self.readings], float) / height_cm
        if not np.isfinite(x).all():
            return None
        room = self.slack * (self.high - self.low)
        if ((x < self.low - room) | (x > self.high + room)).mean() > self.outside_max:
            return None
        return np.clip(x, self.low - room, self.high + room)

    def predict(self, template: str, measure: str, shares: np.ndarray, height_cm: float) -> float:
        fit = self.fits[template, measure]
        return float(fit[0] + fit[1:-1] @ shares + fit[-1] * height_cm / 100) * height_cm


@cache
def load() -> OutlineModels:
    raw = json.loads(Path(__file__).with_name("outline_models.json").read_text())
    fits = {(t, m): np.array(w, float) for t, by in raw["fits"].items() for m, w in by.items()}
    return OutlineModels(tuple(raw["readings"]), np.array(raw["low"]), np.array(raw["high"]), raw["slack"], raw["outside_max"], fits)
