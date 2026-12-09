"""The mediapipe_2d_v2 estimator: every A-10 template measure from a front and
a side view (capture-qc.md §3-§4, flows/vault.md A-10b).

Lengths come from the front view's landmarks. Girths combine the front
view's width with the side view's depth at the same body row, read from each
view's segmentation mask, as an ellipse. Each view has its own scale (its own
nose-to-ankle height against the user's height). The constants are in
app.config.Calibration and are uncalibrated until the two-view benchmark.
"""

import math
from collections.abc import Callable
from dataclasses import dataclass
from functools import cached_property

import numpy as np

from app.config import Calibration, QCThresholds
from measurement import geometry as g
from measurement import limbs
from measurement.girth_models import MODELS
from pose.detector import Detection
from qc.pose import near_side, shoulder_hip_ratio


@dataclass
class View:
    detection: Detection
    sharpness: float

    @property
    def lm(self):
        return self.detection.landmarks

    def px_y(self, i: int) -> float:
        return self.lm[i].y * self.detection.height

    def px_x(self, i: int) -> float:
        return self.lm[i].x * self.detection.width

    def mid_y(self, a: int, b: int) -> float:
        return (self.px_y(a) + self.px_y(b)) / 2

    def mid_x(self, a: int, b: int) -> float:
        return (self.px_x(a) + self.px_x(b)) / 2

    @property
    def shoulder_y(self) -> float:
        return self.mid_y(g.LEFT_SHOULDER, g.RIGHT_SHOULDER)

    @property
    def hip_y(self) -> float:
        return self.mid_y(g.LEFT_HIP, g.RIGHT_HIP)

    @property
    def knee_y(self) -> float:
        return self.mid_y(g.LEFT_KNEE, g.RIGHT_KNEE)

    @property
    def ankle_y(self) -> float:
        return max(self.px_y(g.LEFT_ANKLE), self.px_y(g.RIGHT_ANKLE))

    def torso_row(self, fraction: float) -> float:
        return self.shoulder_y + fraction * (self.hip_y - self.shoulder_y)

    @property
    def body_center_x(self) -> float:
        return (self.mid_x(g.LEFT_SHOULDER, g.RIGHT_SHOULDER) + self.mid_x(g.LEFT_HIP, g.RIGHT_HIP)) / 2

    @cached_property
    def extent(self) -> tuple[int, int] | None:
        """Head-top and sole rows of the mask."""
        return None if self.detection.mask is None else limbs.mask_extent(self.detection.mask)

    @property
    def mask_height(self) -> float | None:
        return None if self.extent is None else float(self.extent[1] - self.extent[0] + 1)

    def height_fraction(self, y: float) -> float | None:
        """How far up the person row `y` is, as a share of the mask height (0 at the sole)."""
        if self.extent is None:
            return None
        return (self.extent[1] + 1 - y) / self.mask_height

    def row_at(self, fraction: float) -> float | None:
        return None if self.extent is None else self.extent[1] + 1 - fraction * self.mask_height

    def _arm_points(self, side: str) -> tuple[limbs.Point, limbs.Point, limbs.Point, float]:
        s, e, w = (g.LEFT_SHOULDER, g.LEFT_ELBOW, g.LEFT_WRIST) if side == "left" else (g.RIGHT_SHOULDER, g.RIGHT_ELBOW, g.RIGHT_WRIST)
        outward = 1.0 if self.px_x(s) >= self.body_center_x else -1.0
        return (self.px_x(s), self.px_y(s)), (self.px_x(e), self.px_y(e)), (self.px_x(w), self.px_y(w)), outward

    def arm_width(self, side: str, segment: str = "upper", t: float = 0.5) -> float | None:
        """The width in pixels of the upper arm or forearm, square to the arm, on the arm's own pixels."""
        mask = self.detection.mask
        if mask is None or self.mask_height is None:
            return None
        shoulder, elbow, wrist, outward = self._arm_points(side)
        a, b = (shoulder, elbow) if segment == "upper" else (elbow, wrist)
        return limbs.limb_width(mask, a, b, t, outward, 0.12 * self.mask_height)

    def leg_width(self, side: str, y: float) -> float | None:
        """The width of one leg on row `y`, on the trunk mask (no arms). The leg's axis is the line from its hip to its knee; the legs are
        split by their own outer edge, and where they touch there is no gap to read, so the leg is taken symmetric about its axis."""
        mask = self.legs_mask
        if mask is None or self.mask_height is None:
            return None
        hip, knee = (g.LEFT_HIP, g.LEFT_KNEE) if side == "left" else (g.RIGHT_HIP, g.RIGHT_KNEE)
        dy = self.px_y(knee) - self.px_y(hip)
        t = (y - self.px_y(hip)) / dy if abs(dy) > 1.0 else 0.0
        x = self.px_x(hip) + t * (self.px_x(knee) - self.px_x(hip))
        outward = 1.0 if self.px_x(hip) >= self.body_center_x else -1.0
        return limbs.row_width(mask, y, x, outward, 0.12 * self.mask_height)

    @cached_property
    def legs_mask(self) -> np.ndarray | None:
        """The mask without the forearms and hands, so a hand against a thigh is not read as part of it."""
        mask = self.detection.mask
        if mask is None or self.mask_height is None:
            return mask
        out = mask
        for side in ("left", "right"):
            _, elbow, wrist, _ = self._arm_points(side)
            fore = self.arm_width(side, "fore") or 0.045 * self.mask_height
            hand = (wrist[0] + 0.4 * (wrist[0] - elbow[0]), wrist[1] + 0.4 * (wrist[1] - elbow[1]))
            out = limbs.remove_limb(out, elbow, hand, fore)
        return out

    def _arm_edge_at(self, side: str, y: float) -> tuple[float, float] | None:
        """The arm's axis column and its width along row `y`, from the shoulder-elbow-wrist line; None above the shoulder or below the wrist."""
        shoulder, elbow, wrist, _ = self._arm_points(side)
        if not shoulder[1] <= y <= wrist[1] + 1.0:
            return None
        upper = y <= elbow[1]
        a, b = (shoulder, elbow) if upper else (elbow, wrist)
        dy = b[1] - a[1]
        if dy < 1.0:
            return None
        axis = a[0] + (y - a[1]) / dy * (b[0] - a[0])
        width = self.arm_width(side, "upper" if upper else "fore")
        if width is None:
            return None
        cos = dy / float(np.hypot(b[0] - a[0], dy))
        return axis, width / max(cos, 0.5)

    def trunk_width(self, y: float, x: float) -> float | None:
        """Width in pixels of the trunk's run on row `y` that holds column `x`, with an arm that hangs against it taken out: an arm is
        attached when its axis lies in the run within 1.3 of its widths of the run's end, and its width is cut from that end (the arm's
        outer edge is the run's end, and the arm's inner edge is not visible when it touches)."""
        mask = self.detection.mask
        if mask is None:
            return None
        bounds = limbs.run_bounds(mask, y, x)
        if bounds is None:
            return None
        lo, hi = bounds
        for side in ("left", "right"):
            edge = self._arm_edge_at(side, y)
            if edge is None:
                continue
            axis, width = edge
            if axis < x and lo <= axis <= lo + 1.3 * width:
                lo += width
            elif axis >= x and hi - 1.3 * width <= axis <= hi:
                hi -= width
        return float(max(hi - lo + 1, 1))

    def run_width(self, y: float, x: float) -> float | None:
        """Width in pixels of the person's run of mask pixels on row `y` that
        contains column `x`, or the nearest run to it. None when the row is
        empty."""
        mask = self.detection.mask
        if mask is None:
            return None
        row = int(round(y))
        if not 0 <= row < mask.shape[0]:
            return None
        cols = np.flatnonzero(mask[row])
        if cols.size == 0:
            return None
        # Split the row's person pixels into contiguous runs.
        breaks = np.flatnonzero(np.diff(cols) > 1)
        starts = np.concatenate(([cols[0]], cols[breaks + 1]))
        ends = np.concatenate((cols[breaks], [cols[-1]]))
        col = int(round(x))
        inside = np.flatnonzero((starts <= col) & (col <= ends))
        if inside.size:
            k = int(inside[0])
        else:
            k = int(np.argmin(np.minimum(np.abs(starts - col), np.abs(ends - col))))
        return float(ends[k] - starts[k] + 1)

    def crotch_y(self) -> float | None:
        """The first row below the hips where the mask opens between the legs."""
        mask = self.detection.mask
        if mask is None:
            return None
        x = int(round(self.mid_x(g.LEFT_HIP, g.RIGHT_HIP)))
        if not 0 <= x < mask.shape[1]:
            return None
        start = int(round(self.hip_y))
        stop = int(round(self.knee_y))
        column = mask[start:stop, x]
        gaps = np.flatnonzero(~column)
        if gaps.size == 0:
            return None
        return float(start + gaps[0])


def ellipse_circumference(width: float, depth: float) -> float:
    """Ramanujan's approximation for an ellipse with these axes."""
    a, b = width / 2, depth / 2
    return math.pi * (3 * (a + b) - math.sqrt((3 * a + b) * (a + 3 * b)))


@dataclass
class Estimate:
    value_cm: float
    # Landmarks that define the measure, per view, for confidence.
    front: tuple[int, ...]
    side: tuple[int, ...] = ()
    # A girth whose model takes the person's weight: less accurate, and less confident, without it.
    weight_sensitive: bool = False


class Estimator:
    def __init__(self, front: View, side: View, height_cm: float, cal: Calibration, qc: QCThresholds, weight_kg: float | None = None, template: str | None = None):
        self.front = front
        self.side = side
        self.cal = cal
        self.qc = qc
        self.height_cm = height_cm
        self.weight_kg = weight_kg
        self.template = template
        self.scale_front = self._scale(front, height_cm)
        self.scale_side = self._scale(side, height_cm)
        self._rules: dict[str, Callable[[], Estimate | None]] = {
            "shoulder": self.shoulder,
            "bust": lambda: self.modelled("chest", "bust", cal.bust_height),
            "chest": lambda: self.modelled("chest", "chest", cal.bust_height),
            "under_bust": lambda: self.girth(cal.under_bust_height),
            "waist": lambda: self.modelled("waist", "waist", cal.waist_height),
            "hip": lambda: self.modelled("hip", "hip", cal.hip_height),
            "neck": lambda: self.girth(cal.neck_height, landmarks=(g.NOSE, g.LEFT_SHOULDER, g.RIGHT_SHOULDER)),
            "bust_span": self.bust_span,
            "shoulder_to_bust_point": lambda: self.drop(cal.bust_row),
            "shoulder_to_under_bust": lambda: self.drop(cal.under_bust_row),
            "shoulder_to_waist": lambda: self.drop(cal.waist_row),
            "half_length": lambda: self.drop(1.0),
            "top_length": lambda: self.drop(cal.top_length_row),
            "gown_length": lambda: self.vertical(self.neck_y, front.ankle_y, (g.NOSE, *SHOULDERS, *ANKLES)),
            "skirt_length": self.waist_to_ankle,
            "trouser_length": self.waist_to_ankle,
            "waist_to_knee": lambda: self.vertical(front.torso_row(cal.waist_row), front.knee_y, (*SHOULDERS, *HIPS, *KNEES)),
            "trouser_inseam": self.inseam,
            "thigh": lambda: self.modelled("thigh", "thigh", cal.thigh_height),
            "knee": self.knee,
            "shin": self.shin,
            "sleeve_length": self.sleeve_length,
            "biceps": lambda: self.modelled("biceps", "biceps"),
            "sleeve_width": lambda: self.modelled("biceps", "sleeve_width"),
        }

    def _scale(self, view: View, height_cm: float) -> float:
        """Centimetres per pixel: the typed height over the mask's head-to-sole height. Without a mask the nose-to-ankle distance stands in
        for the stature (a share of it, Calibration.stature_correction)."""
        if view.mask_height:
            return height_cm / view.mask_height
        px = g.calculate_body_height_pixels(view.lm, view.detection.width, view.detection.height)
        return height_cm * self.cal.stature_correction / px

    @property
    def weight_missing(self) -> bool:
        return self.weight_kg is None

    def supports(self, name: str) -> bool:
        return name in self._rules

    def estimate(self, name: str) -> Estimate | None:
        rule = self._rules.get(name)
        return rule() if rule else None

    # -- rules ---------------------------------------------------------------

    @property
    def neck_y(self) -> float:
        return self.front.torso_row(self.cal.neck_row)

    def shoulder(self) -> Estimate:
        f = self.front
        px = g.calculate_shoulder_width(f.lm, f.detection.width, f.detection.height)
        return Estimate(px * self.scale_front, SHOULDERS)

    def rows(self, height_fraction: float) -> tuple[float, float]:
        """The front and the side row at this share of the stature above the sole, each read off its own mask (landmarks on a silhouette sit
        up to a tenth of the stature off, the mask's head and sole do not)."""
        f, s = self.front.row_at(height_fraction), self.side.row_at(height_fraction)
        if f is None or s is None:
            raise ValueError("a view has no mask")
        return f, s

    def girth(self, height_fraction: float, landmarks: tuple[int, ...] = ()) -> Estimate | None:
        """A girth as the ellipse of the front width and the side depth at one height (no model)."""
        profile = self.profile("trunk", (height_fraction,))
        if profile is None:
            return None
        used = landmarks or (*SHOULDERS, *HIPS)
        return Estimate(ellipse_circumference(*profile[0]), used, used)

    def profile(self, kind: str, rows: tuple[float, ...]) -> list[tuple[float, float]] | None:
        """The (front width, side depth) in cm at each height above the sole: the trunk's run with an arm that hangs against it taken out, a
        leg split by its own outer edge (the mean of the two), or the upper arm square to its axis (the same number twice: it is taken as round).
        None when a width cannot be read."""
        f, s = self.front, self.side
        out: list[tuple[float, float]] = []
        if kind == "arm":
            widths = [w for w in (f.arm_width("left"), f.arm_width("right")) if w is not None]
            if not widths:
                return None
            w = sum(widths) / len(widths) * self.scale_front
            return [(w, w)]
        for height in rows:
            y_front, y_side = self.rows(height)
            if kind == "trunk":
                width = f.trunk_width(y_front, f.body_center_x)
                depth = s.run_width(y_side, s.body_center_x)
            else:
                legs = [w for w in (f.leg_width("left", y_front), f.leg_width("right", y_front)) if w is not None]
                near = near_side(s.detection)
                width = sum(legs) / len(legs) if legs else None
                depth = s.run_width(y_side, (s.px_x(near["hip"]) + s.px_x(near["knee"])) / 2)
            if width is None or depth is None:
                return None
            out.append((width * self.scale_front, depth * self.scale_side))
        return out

    def _template(self, name: str) -> str:
        if self.template in ("women", "men"):
            return self.template
        return "men" if name in ("chest", "biceps") else "women"

    @property
    def bmi(self) -> float | None:
        return None if self.weight_kg is None else self.weight_kg / (self.height_cm / 100) ** 2

    def modelled(self, measure: str, name: str, height_fraction: float | None = None) -> Estimate | None:
        """A girth from its fitted model (the one with weight when the person gave it, else the one without); the plain ellipse of the
        front width and side depth where no model is fitted for this measure and template."""
        template = self._template(name)
        model = MODELS.get((measure, template, self.weight_kg is not None)) or MODELS.get((measure, template, False))
        if model is None:
            return self.girth(height_fraction) if height_fraction is not None else None
        profile = self.profile(model.kind, model.rows)
        if profile is None:
            return None
        landmarks = {"arm": (*SHOULDERS, g.LEFT_ELBOW, g.RIGHT_ELBOW), "leg": (*HIPS, *KNEES)}.get(model.kind, (*SHOULDERS, *HIPS))
        return Estimate(model.predict(profile, self.bmi), landmarks, () if model.kind == "arm" else landmarks, weight_sensitive=(measure, template, True) in MODELS)

    def bust_span(self) -> Estimate | None:
        width = self.front.trunk_width(self.rows(self.cal.bust_height)[0], self.front.body_center_x)
        if width is None:
            return None
        return Estimate(width * self.scale_front * self.cal.bust_span_fraction, (*SHOULDERS, *HIPS))

    def drop(self, fraction: float) -> Estimate:
        """From the neck base down to a torso row."""
        return self.vertical(self.neck_y, self.front.torso_row(fraction), (g.NOSE, *SHOULDERS, *HIPS))

    def vertical(self, top_y: float, bottom_y: float, landmarks: tuple[int, ...]) -> Estimate:
        return Estimate(abs(bottom_y - top_y) * self.scale_front, landmarks)

    def waist_to_ankle(self) -> Estimate:
        return self.vertical(self.front.torso_row(self.cal.waist_row), self.front.ankle_y, (*SHOULDERS, *HIPS, *ANKLES))

    def crotch_height(self) -> float:
        """The crotch's height above the sole as a share of the stature: where the mask opens between the legs when that is plausible
        (legs that touch only open it far below the crotch), else Calibration.crotch_height."""
        f = self.front
        y = f.crotch_y()
        up = None if y is None else f.height_fraction(y)
        lo, hi = self.cal.crotch_height_band
        return up if up is not None and lo <= up <= hi else self.cal.crotch_height

    def inseam(self) -> Estimate | None:
        if self.front.mask_height is None:
            return None
        return Estimate(self.crotch_height() * self.height_cm, (*HIPS, *KNEES, *ANKLES))

    def _leg_girth(self, y_front: float, landmarks: tuple[int, ...]) -> Estimate | None:
        """A leg's girth at a front row: each leg's own run (the legs are split at the crotch and the arms are out), the mean of the two, over
        the side view's leg depth at the same height above the floor."""
        f, s = self.front, self.side
        near = near_side(s.detection)
        if y_front < f.knee_y:
            xs = [(f.px_x(g.LEFT_HIP) + f.px_x(g.LEFT_KNEE)) / 2, (f.px_x(g.RIGHT_HIP) + f.px_x(g.RIGHT_KNEE)) / 2]
        else:
            xs = [f.px_x(g.LEFT_KNEE), f.px_x(g.RIGHT_KNEE)]
        widths = [w for w in (f.trunk_width(y_front, x) for x in xs) if w is not None]
        y_side = self.side_row(y_front)
        x_side = (s.px_x(near["hip"]) + s.px_x(near["knee"])) / 2 if y_side < s.knee_y else s.px_x(near["knee"])
        depth = s.run_width(y_side, x_side)
        if not widths or depth is None:
            return None
        width = sum(widths) / len(widths)
        return Estimate(ellipse_circumference(width * self.scale_front, depth * self.scale_side), landmarks, landmarks)

    def knee(self) -> Estimate | None:
        return self._leg_girth(self.front.knee_y, KNEES)

    def shin(self) -> Estimate:
        f = self.front
        return Estimate(g.calculate_shin_length(f.lm, f.detection.width, f.detection.height) * self.scale_front, (*KNEES, *ANKLES))

    def sleeve_length(self) -> Estimate:
        f = self.front
        return Estimate(g.calculate_sleeve_length(f.lm, f.detection.width, f.detection.height) * self.scale_front, ARMS)

    # -- §3 / §4 -------------------------------------------------------------

    def height_suspect(self) -> bool:
        f = self.front
        stature_px = g.calculate_body_height_pixels(f.lm, f.detection.width, f.detection.height) / self.cal.stature_correction
        ratio = (f.hip_y - f.shoulder_y) / stature_px
        return not self.cal.torso_ratio_min <= ratio <= self.cal.torso_ratio_max

    def confidence(self, est: Estimate) -> float:
        """capture-qc.md §4, spanning both views for two-view measures:
        mean visibility over the defining landmarks of each view used, times
        the frontality factor, times the weaker view's sharpness factor."""
        vis = [self.front.lm[i].visibility for i in est.front] + [self.side.lm[i].visibility for i in est.side]
        mean_vis = sum(vis) / len(vis) if vis else 0.0
        ratio = shoulder_hip_ratio(self.front.detection)
        frontality = 1.0 if self.qc.confident_ratio_min <= ratio <= self.qc.confident_ratio_max else 0.85
        views = [self.front] + ([self.side] if est.side else [])
        sharpness = min(1.0 if v.sharpness >= self.qc.sharp_laplacian_var else 0.9 for v in views)
        no_weight = self.cal.no_weight_confidence if est.weight_sensitive and self.weight_kg is None else 1.0
        return round(max(0.0, min(1.0, mean_vis * frontality * sharpness * no_weight)), 2)


SHOULDERS = (g.LEFT_SHOULDER, g.RIGHT_SHOULDER)
HIPS = (g.LEFT_HIP, g.RIGHT_HIP)
KNEES = (g.LEFT_KNEE, g.RIGHT_KNEE)
ANKLES = (g.LEFT_ANKLE, g.RIGHT_ANKLE)
ARMS = (g.LEFT_SHOULDER, g.RIGHT_SHOULDER, g.LEFT_ELBOW, g.RIGHT_ELBOW, g.LEFT_WRIST, g.RIGHT_WRIST)
