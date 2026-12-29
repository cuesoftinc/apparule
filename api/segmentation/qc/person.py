"""§1 person found. The pose model reports a person in some scenery (rocks on a beach, a patch of a desktop picture), so "the detector returned a
pose" is not yet "somebody is in the photo". A pose counts as a person only when the segmentation agrees: there is a silhouette, both shoulders
lie on it, and the figure is at least a fifth of the frame height long (nose to the farther ankle, along the body); a figure tilted past the camera
tilt limit, which can only be told `camera_tilt`, must be as long as the `too_far` limit (0.4). Anything else is treated as nobody found, so the
photo is judged on the whole frame for lighting, never for blur, and fails `no_body`, which says what is wrong, instead of `partial_body` or
`blurry`. A cropped real person (legs, head or everything below the waist cut off) still passes: only the shoulders have to be on the silhouette.
"""

import math
from dataclasses import replace

import cv2
import numpy as np

from app.config import QCThresholds
from measurement import geometry as g
from pose.detector import Detection

# The nose, shoulders, elbows, wrists, hips, knees, ankles, heels and toes: the points that say which pieces of the mask are the person.
BODY_POINTS = (g.NOSE, *range(11, 17), *range(23, 33))
FOOT_POINTS = tuple(range(27, 33))


def one_outline(d: Detection, qc: QCThresholds) -> Detection:
    """`d` with only the mask pieces a body point lies on, or for a point just off the mask the pieces within `qc.person_edge_tolerance` of it.
    The segmentation also marks a coat on a hook or a patterned rug as person, and one such speck moves the head or sole row that sets the scale
    of every measure. A person cut in two by a belt or a strap keeps both pieces. When no body point lies on the mask it is left alone:
    `is_figure` judges it."""
    if d.mask is None or not d.landmarks:
        return d
    _, pieces = cv2.connectedComponents(d.mask.astype(np.uint8), connectivity=8)
    rows, cols = d.mask.shape
    reach = int(qc.person_edge_tolerance * max(rows, cols))
    ids: set[int] = set()
    for i in BODY_POINTS:
        y, x = int(round(d.landmarks[i].y * (rows - 1))), int(round(d.landmarks[i].x * (cols - 1)))
        if 0 <= y < rows and 0 <= x < cols:
            ids |= {int(pieces[y, x])} - {0} or set(np.unique(pieces[max(y - reach, 0) : y + reach + 1, max(x - reach, 0) : x + reach + 1]).tolist()) - {0}
    return replace(d, mask=np.isin(pieces, list(ids))) if ids else d


def outline_agrees(d: Detection, qc: QCThresholds) -> bool:
    """Whether the outline ends where the body does. Its height is the scale of every measure, so a reflection under the feet or something tall
    behind the head makes all of them too small. Both ends are judged as shares of the nose to ankle distance: the top above the nose, and the
    bottom below the lowest foot point (negative when the feet are missing from the outline)."""
    if d.mask is None or not d.mask.any():
        return False
    held = np.flatnonzero(d.mask.any(axis=1))
    y = [lm.y * d.height for lm in d.landmarks]
    length = max(y[g.LEFT_ANKLE], y[g.RIGHT_ANKLE]) - y[g.NOSE]
    if length <= 0:
        return False
    above, below = (y[g.NOSE] - held[0]) / length, (held[-1] + 1 - max(y[i] for i in FOOT_POINTS)) / length
    return qc.outline_above_nose_min <= above <= qc.outline_above_nose_max and qc.outline_below_foot_min <= below <= qc.outline_below_foot_max


def legs_show(d: Detection, qc: QCThresholds) -> bool:
    """Whether the front photo shows the legs and not a robe, a gown or a long skirt, whose outline says nothing about the body under it. The one
    piece of outline a knee or the middle of a shin lies on may be `qc.max_leg_width` wide, as a share of the nose to ankle distance: room for two
    legs that touch, not for cloth hanging around them."""
    if d.mask is None or not d.landmarks:
        return False
    rows, cols = d.mask.shape
    x, y = ([getattr(lm, axis) * (size - 1) for lm in d.landmarks] for axis, size in (("x", cols), ("y", rows)))
    length = max(y[g.LEFT_ANKLE], y[g.RIGHT_ANKLE]) - y[g.NOSE]
    for knee, ankle in ((g.LEFT_KNEE, g.LEFT_ANKLE), (g.RIGHT_KNEE, g.RIGHT_ANKLE)):
        for part in (0.0, 0.5):
            cx, cy = round(x[knee] + part * (x[ankle] - x[knee])), round(y[knee] + part * (y[ankle] - y[knee]))
            if 0 <= cy < rows and 0 <= cx < cols and d.mask[cy, cx]:
                gaps = np.flatnonzero(~d.mask[cy])
                left, right = gaps[gaps < cx].max(initial=-1), gaps[gaps > cx].min(initial=cols)
                if right - left - 1 > qc.max_leg_width * length:
                    return False
    return True


def hem_step(d: Detection) -> float:
    """The biggest sudden inward step of the front outline on its way down, as a share of the nose to ankle distance. A loose shirt or a skirt
    ends in one, where the cloth stops and the leg goes on; a body narrows little by little, whatever its size. Read from the waist down: higher
    up an arm that leaves the trunk makes the same step. So does a hand that rests against the hip or thigh, where its fingers end: the rows it
    may cover are left out on its side."""
    if d.mask is None or not d.landmarks:
        return 0.0
    mask = d.mask.astype(bool)
    rows, cols = mask.shape
    x, y = (np.array([getattr(lm, axis) * size for lm in d.landmarks]) for axis, size in (("x", cols), ("y", rows)))
    ankle = min(y[g.LEFT_ANKLE], y[g.RIGHT_ANKLE])
    length = (y[g.LEFT_ANKLE] + y[g.RIGHT_ANKLE]) / 2 - y[g.NOSE]
    shoulder, hip = (y[list(pair)].mean() for pair in ((g.LEFT_SHOULDER, g.RIGHT_SHOULDER), (g.LEFT_HIP, g.RIGHT_HIP)))
    levels = np.arange(max(0, int(shoulder + 0.26 * length)), min(rows, int(ankle - 0.02 * length)))
    drop, run = max(2, round(0.012 * length)), round(0.03 * length)  # a step happens within `drop` rows; `run` rows on each side say how the outline goes there
    if length <= 0 or run < 1 or len(levels) <= 2 * (drop + run):
        return 0.0
    _, holes, stats, _ = cv2.connectedComponentsWithStats((~mask).astype(np.uint8), connectivity=4)
    mask = mask | (stats[:, cv2.CC_STAT_AREA] < (0.02 * length) ** 2)[holes]  # a pinhole beside the knee is no edge
    legs = sorted(((g.LEFT_HIP, g.LEFT_KNEE, g.LEFT_ANKLE), (g.RIGHT_HIP, g.RIGHT_KNEE, g.RIGHT_ANKLE)), key=lambda leg: x[leg[1]])
    middle = x[[g.LEFT_HIP, g.RIGHT_HIP]].mean()
    arms = sorted(((g.LEFT_ELBOW, g.LEFT_WRIST), (g.RIGHT_ELBOW, g.RIGHT_WRIST)), key=lambda arm: x[arm[1]])
    worst = 0.0
    for leg, (elbow, wrist), out in zip(legs, arms, (-1, 1), strict=True):  # the outer edge of the left leg in the photo, then of the right one, and of the trunk above
        edge = np.full(len(levels), np.nan)
        for i, row in enumerate(levels):
            col = int((x[leg[0]] + middle) / 2 if row < hip else np.interp(row, y[list(leg)], x[list(leg)]))
            if 0 <= col < cols and mask[row, col]:
                gaps = np.flatnonzero(~mask[row])
                edge[i] = gaps[gaps < col].max(initial=-1) if out < 0 else gaps[gaps > col].min(initial=cols)
        # The hand reaches 0.75 of the forearm past the wrist, and 1.0 leaves room; its inner side lies half a hand (0.03) in from the arm's line.
        tip = y[wrist] + (y[wrist] - y[elbow])
        if tip > y[elbow]:
            arm = np.interp(levels, (y[elbow], tip), (x[elbow], 2 * x[wrist] - x[elbow]))
            touched = (levels >= y[elbow]) & (levels <= tip) & (out * (edge - arm) >= -0.03 * length)
            edge[np.convolve(touched, np.ones(2 * drop + 1), "same") > 0] = np.nan
        above, start, end, below = edge[: -drop - 2 * run], edge[run : -drop - run], edge[run + drop : -run], edge[2 * run + drop :]
        slope = np.maximum(0, out * (above - start)) + np.maximum(0, out * (end - below))
        steps = out * (start - end) - slope * drop / run
        if np.isfinite(steps).any():
            worst = max(worst, float(np.nanmax(steps)))
    return worst / length


def leg_taper(d: Detection) -> float:
    """How wide the outline of a leg is a little above the ankle, as a share of its width at the knee; the wider leg of the two in the front
    photo. A leg narrows by a third or more, whatever its size; a loose trouser leg hangs straight or widens. 0 where it cannot be told: a leg
    off the mask, or two that touch."""
    if d.mask is None or not d.landmarks:
        return 0.0
    rows, cols = d.mask.shape
    x, y = (np.array([getattr(lm, axis) * size for lm in d.landmarks]) for axis, size in (("x", cols), ("y", rows)))

    def width(part: float, knee: int, ankle: int, other: tuple[int, int]) -> float | None:
        cx, cy = (round(v[knee] + part * (v[ankle] - v[knee])) for v in (x, y))
        if not (0 <= cy < rows and 0 <= cx < cols and d.mask[cy, cx]):
            return None
        gaps = np.flatnonzero(~d.mask[cy].astype(bool))
        left, right = gaps[gaps < cx].max(initial=-1), gaps[gaps > cx].min(initial=cols)
        return None if left < x[other[0]] + part * (x[other[1]] - x[other[0]]) < right else right - left - 1

    legs = ((g.LEFT_KNEE, g.LEFT_ANKLE), (g.RIGHT_KNEE, g.RIGHT_ANKLE))
    worst = 0.0
    for leg, other in (legs, legs[::-1]):
        knee, low = width(0.0, *leg, other), width(0.85, *leg, other)
        if knee and low:
            worst = max(worst, low / knee)
    return worst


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
