"""What the model has seen, checked one photo at a time (numpy only).

The ensemble's agreement compares the members on both photos together, so it cannot say which photo is the odd one. The envelope reads each
view's own features (anny_fit/features.py) and refuses on what is wrong with that view alone, whatever the other view shows:

- the front view's arm angles, read from the shoulder and wrist landmarks, lie outside the range the training captures show, or above
  `ARM_CEILING_DEG` (arms near level with the shoulders: a T-pose, which no capture the guide asks for looks like);
- either view's feature vector is far from the training views: its distance in the principal components that carry the training variation
  (`distance`), or what those components cannot reproduce of it (`residual`).

The components and the limits come from the training captures and the held-out tenth of them (anny_fit/train.py), never from a benchmark set.
"""

from dataclasses import dataclass
from pathlib import Path

import numpy as np

from anny_fit.features import N_LANDMARKS, VIEW_DIM

VIEWS = ("front", "side")
LEFT_SHOULDER, RIGHT_SHOULDER, LEFT_WRIST, RIGHT_WRIST = 11, 12, 15, 16
COMPONENTS = 40
ARM_LOW_PERCENTILE, ARM_HIGH_PERCENTILE = 0.1, 99.9  # of the training captures' arm angles: the edges of the trained range
ARM_CEILING_DEG = 80.0  # no arm above this is measured: 6.5 degrees above the highest arms the benchmark scores (73.5), 5.6 below a T-pose (85.6)
NOVELTY_PERCENTILE = 99.9  # of the held-out captures' distance and residual, per view
ARMS_OUT_OF_RANGE, UNFAMILIAR_VIEW = "arms_out_of_range", "unfamiliar_view"


def view_of(raw: np.ndarray, view: int) -> np.ndarray:
    """One view's features from a capture's raw features (one row or a matrix of rows)."""
    return np.atleast_2d(raw)[:, view * VIEW_DIM : (view + 1) * VIEW_DIM]


def arm_angles(front: np.ndarray) -> np.ndarray:
    """Each arm's angle from the downward vertical in degrees (left, right), from the shoulder and wrist landmarks of front-view features;
    (rows, 2). The landmarks are in units of the mask height, x then y, so the angle needs no camera."""
    xs, ys = front[:, :N_LANDMARKS], front[:, N_LANDMARKS : 2 * N_LANDMARKS]
    angles = [
        np.degrees(np.arctan2(np.abs(xs[:, wrist] - xs[:, shoulder]), ys[:, wrist] - ys[:, shoulder]))
        for shoulder, wrist in ((LEFT_SHOULDER, LEFT_WRIST), (RIGHT_SHOULDER, RIGHT_WRIST))
    ]
    return np.stack(angles, axis=1)


@dataclass
class ViewBasis:
    mean: np.ndarray
    components: np.ndarray  # (k, VIEW_DIM)
    variance: np.ndarray  # (k,)

    @classmethod
    def fit(cls, views: np.ndarray, k: int = COMPONENTS) -> "ViewBasis":
        mean = views.mean(axis=0)
        _, s, vt = np.linalg.svd(views - mean, full_matrices=False)
        return cls(mean, vt[:k], (s[:k] ** 2) / (len(views) - 1))

    def scores(self, views: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """Per row: the distance in the components (each scaled by its training spread) and the length of what they leave out."""
        centred = np.atleast_2d(views) - self.mean
        coords = centred @ self.components.T
        return np.sqrt((coords**2 / self.variance).sum(axis=1)), np.linalg.norm(centred - coords @ self.components, axis=1)


@dataclass
class Envelope:
    bases: dict[str, ViewBasis]
    limits: dict  # arm_deg [low, high], distance and residual per view, and how they were set

    def __post_init__(self) -> None:
        """The arm range never reaches above the ceiling, whatever percentile a model folder was fitted with."""
        low, high = self.limits["arm_deg"]
        self.limits["arm_deg"] = [low, min(high, ARM_CEILING_DEG)]
        self.limits["arm_ceiling_deg"] = ARM_CEILING_DEG

    @classmethod
    def fit(cls, train_raw: np.ndarray, limit_raw: np.ndarray, arm_raw: np.ndarray | None = None) -> "Envelope":
        """The components from `train_raw`, the novelty limits from `limit_raw` (captures the components never saw), and the arm range from
        `arm_raw` (every training capture, held-out ones included: the range is the training set's, not an error to be tuned)."""
        bases = {v: ViewBasis.fit(view_of(train_raw, i)) for i, v in enumerate(VIEWS)}
        limits: dict = {"novelty_percentile": NOVELTY_PERCENTILE, "components": COMPONENTS}
        for i, v in enumerate(VIEWS):
            distance, residual = bases[v].scores(view_of(limit_raw, i))
            limits[v] = {
                "distance": round(float(np.percentile(distance, NOVELTY_PERCENTILE)), 3),
                "residual": round(float(np.percentile(residual, NOVELTY_PERCENTILE)), 4),
            }
        angles = arm_angles(view_of(limit_raw if arm_raw is None else arm_raw, 0)).ravel()
        limits["arm_deg"] = [round(float(np.percentile(angles, ARM_LOW_PERCENTILE)), 1), round(float(np.percentile(angles, ARM_HIGH_PERCENTILE)), 1)]
        limits["arm_percentiles"] = [ARM_LOW_PERCENTILE, ARM_HIGH_PERCENTILE]
        return cls(bases, limits)

    def check(self, raw: np.ndarray) -> str | None:
        """None when the capture's views lie within what was trained on, else ARMS_OUT_OF_RANGE or UNFAMILIAR_VIEW."""
        low, high = self.limits["arm_deg"]
        angles = arm_angles(view_of(raw, 0))
        if bool(((angles < low) | (angles > high)).any()):
            return ARMS_OUT_OF_RANGE
        for i, v in enumerate(VIEWS):
            distance, residual = self.bases[v].scores(view_of(raw, i))
            if distance[0] > self.limits[v]["distance"] or residual[0] > self.limits[v]["residual"]:
                return UNFAMILIAR_VIEW
        return None

    def save(self, path: Path) -> None:
        arrays = {f"{v}_{name}": getattr(b, name) for v, b in self.bases.items() for name in ("mean", "components", "variance")}
        np.savez_compressed(path, **arrays)

    @classmethod
    def load(cls, path: Path, limits: dict) -> "Envelope":
        z = np.load(path, allow_pickle=False)
        return cls({v: ViewBasis(z[f"{v}_mean"], z[f"{v}_components"], z[f"{v}_variance"]) for v in VIEWS}, limits)
