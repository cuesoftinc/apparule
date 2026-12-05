"""§1 person found. The pose model reports a person in some scenery (rocks on a beach, a patch of a desktop picture), so "the detector returned a
pose" is not yet "somebody is in the photo". A pose counts as a person only when the segmentation agrees: there is a silhouette, both shoulders
lie on it, and the figure is at least a fifth of the frame height long (nose to the farther ankle, along the body); a figure tilted past the camera
tilt limit, which can only be told `camera_tilt`, must be as long as the `too_far` limit (0.4). Anything else is treated as nobody found, so the
photo is judged on the whole frame for lighting, never for blur, and fails `no_body`, which says what is wrong, instead of `partial_body` or
`blurry`. A cropped real person (legs, head or everything below the waist cut off) still passes: only the shoulders have to be on the silhouette.
"""

import math

import numpy as np

from app.config import QCThresholds
from measurement import geometry as g
from pose.detector import Detection


def on_silhouette(mask: np.ndarray, x: float, y: float, reach: int) -> bool:
    """True when a silhouette pixel lies within `reach` pixels (a square) of the normalized point (x, y)."""
    rows, cols = mask.shape
    cx, cy = int(round(x * (cols - 1))), int(round(y * (rows - 1)))
    return bool(mask[max(cy - reach, 0) : max(cy + reach + 1, 0), max(cx - reach, 0) : max(cx + reach + 1, 0)].any())


def figure_axis(d: Detection) -> tuple[float, float]:
    """The nose to farther ankle line in pixels: its length as a share of the frame height and its angle from vertical in degrees (180 is upside down)."""
    lm = d.landmarks
    ankle = max((lm[g.LEFT_ANKLE], lm[g.RIGHT_ANKLE]), key=lambda a: g.pixel_distance(lm[g.NOSE], a, d.width, d.height))
    dx, dy = (ankle.x - lm[g.NOSE].x) * d.width, (ankle.y - lm[g.NOSE].y) * d.height
    return math.hypot(dx, dy) / d.height, abs(math.degrees(math.atan2(dx, dy)))


def is_figure(d: Detection, qc: QCThresholds) -> bool:
    """Whether the one pose in `d` is a person: a silhouette of at least `qc.min_person_area_fraction` of the frame, both shoulders on it
    (within `qc.person_edge_tolerance` of the longer side) and a nose to farther ankle distance, measured in pixels in any direction, of at least
    `qc.min_figure_height_fraction` of the frame height, or of `qc.min_body_height_fraction` when the figure is tilted beyond `qc.max_tilt_degrees`."""
    mask, lm = d.mask, d.landmarks
    if mask is None or not len(lm) or mask.mean() < qc.min_person_area_fraction:
        return False
    length, tilt = figure_axis(d)
    if length < (qc.min_figure_height_fraction if tilt <= qc.max_tilt_degrees else qc.min_body_height_fraction):
        return False
    reach = int(qc.person_edge_tolerance * max(mask.shape))
    return all(on_silhouette(mask, lm[i].x, lm[i].y, reach) for i in (g.LEFT_SHOULDER, g.RIGHT_SHOULDER))


def only_a_figure(d: Detection, qc: QCThresholds) -> Detection:
    """`d` as it is, or an empty detection (nobody found) when its one pose is no person. No pose and several poses are left to the pose rows."""
    if d.people != 1 or is_figure(d, qc):
        return d
    return Detection(d.width, d.height, 0, [], None)
