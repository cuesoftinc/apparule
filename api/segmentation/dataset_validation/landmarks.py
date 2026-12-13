"""Landmarks on an Anny mesh the estimator's tape does not take: the navel girth and the girth above the knee; the sleeve outseam is the tape's own sleeve.

All lengths in metres inside, centimetres on return. Needs the mesh's `BodyTape` (benchmark/body_truth.py); numpy only.
"""

import numpy as np

from benchmark.body_truth import MeasureError

# The navel on Anny's base mesh is a ring of finely meshed vertices on the front midline (found by local edge length; indices of the
# default topology): the navel level is their mean height.
NAVEL_VERTICES = tuple(range(4095, 4106)) + tuple(range(10727, 10733))
KNEE_ABOVE = 0.03  # metres above the knee joint: ANSUR's suprapatella (the top of the kneecap) lies a few centimetres above the joint line


def navel_z(vertices: np.ndarray) -> float:
    """The navel's height: the mean height of the navel ring vertices."""
    return float(np.asarray(vertices)[list(NAVEL_VERTICES), 2].mean())


def navel_girth(tape, vertices: np.ndarray) -> float:
    """The taut-tape girth of the trunk at the navel, cm (ANSUR's waist circumference at the omphalion)."""
    g = tape.trunk_girth(navel_z(vertices))
    if g is None:
        raise MeasureError("no trunk section at the navel")
    return g * 100


def knee_above_girth(tape) -> float:
    """The thigh's girth KNEE_ABOVE metres above the knee joint, square to the leg, cm (left leg)."""
    hip, knee = tape.j["hip_l"], tape.j["knee_l"]
    axis = knee - hip
    axis = axis / np.linalg.norm(axis)
    return tape.limb_girth(knee - KNEE_ABOVE * axis, axis) * 100


def sleeve_outseam_side(tape, side: str) -> float:
    """ANSUR's sleeve outseam on one arm, cm: the tape's own sleeve (benchmark.body_truth.BodyTape.sleeve_outseam)."""
    return tape.sleeve_outseam(side) * 100


def sleeve_outseam(tape) -> float:
    """ANSUR's sleeve outseam on the mesh: both arms averaged, cm (the tape's `sleeve_length` since round 2)."""
    return float(np.mean([sleeve_outseam_side(tape, s) for s in "lr"]))


__all__ = ["navel_z", "navel_girth", "knee_above_girth", "sleeve_outseam", "sleeve_outseam_side"]
