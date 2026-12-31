"""The mediapipe_2d_v3 estimator: the measures the first formulas read far out come from both outlines together, by the tailor's definitions
(capture-qc.md §3); every other measure is read as before. outline.py reads the outlines, outline_models.py turns the readings into measures."""

from functools import cached_property

import numpy as np

from measurement import outline, outline_models
from measurement.estimate import ANKLES, ARMS, HIPS, KNEES, SHOULDERS, Estimate, Estimator

# The measures taken from the outlines: those that came out closer to the tape than the first formulas on made-up bodies no fit has seen.
CORRECTED = {
    "women": frozenset(("shoulder", "under_bust", "half_length", "waist_to_knee", "gown_length", "skirt_length", "trouser_length", "thigh", "sleeve_length", "sleeve_width")),
    "men": frozenset(("shoulder", "neck", "thigh", "shin", "waist_to_knee", "trouser_length", "sleeve_length")),
}

LEGS = (*HIPS, *KNEES, *ANKLES)
# Landmarks a measure's confidence is read from; the shoulders and hips for every measure not named.
LANDMARKS = dict.fromkeys(("sleeve_length", "sleeve_width"), ARMS) | dict.fromkeys(("thigh", "shin", "waist_to_knee", "trouser_length", "skirt_length"), LEGS)


class TailorEstimator(Estimator):
    @cached_property
    def shares(self) -> np.ndarray | None:
        """Everything the two outlines say, as shares of the stature; None when they can't be read or are like no body the fits know."""
        return outline_models.load().shares(outline.readings(self.front, self.side, self.scale_front, self.scale_side), self.height_cm)

    def estimate(self, name: str) -> Estimate | None:
        if name not in CORRECTED.get(self.template, ()):
            return super().estimate(name)
        landmarks = LANDMARKS.get(name, (*SHOULDERS, *HIPS))
        return Estimate(outline_models.load().predict(self.template, name, self.shares, self.height_cm), landmarks, landmarks)
