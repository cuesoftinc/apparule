"""What the two outlines say about a body, in cm: the readings the tailor's measures are fitted on (outline_models.py). The fit reads its made-up
bodies through this same function, so a model never meets a reading it was not fitted on. Rows are heights above the sole as a share of the
stature; the front view gives widths, the side view depths."""

from typing import TYPE_CHECKING

import numpy as np

from measurement import geometry as g

if TYPE_CHECKING:
    from measurement.estimate import View

TRUNK = np.linspace(0.46, 0.80, 35)
NECK = np.linspace(0.80, 0.90, 21)
FRONT_LINE = (0.78, 0.76, 0.74, 0.72, 0.70, 0.67, 0.64, 0.6285, 0.60, 0.56, 0.52, 0.48)  # stops of the tape down the front
ARM_AT = (0.3, 0.5, 0.7)
LEG_AT = (0.1, 0.2, 0.35, 0.5, 0.75, 1.0)
NEAR = 5  # rows on each side a reading is held against


def steady(values: np.ndarray) -> np.ndarray:
    """A run of widths without the rows that caught an arm or lost an edge: a row far from its neighbours takes their line."""
    out = np.asarray(values, float).copy()
    n = len(out)
    for i in range(n):
        around = np.r_[values[max(0, i - NEAR) : i], values[i + 1 : i + 1 + NEAR]]
        middle = np.nanmedian(around) if np.isfinite(around).any() else np.nan
        if not 0.86 * middle <= values[i] <= 1.12 * middle:
            out[i] = np.nan
    good = np.flatnonzero(np.isfinite(out))
    return np.interp(np.arange(n), good, out[good]) if len(good) > 3 else np.full(n, np.nan)


def around(width: np.ndarray | float, depth: np.ndarray | float) -> np.ndarray:
    """The girth of an ellipse as wide as the front view and as deep as the side view shows it."""
    a, b = np.maximum(np.asarray(width, float), 1e-3) / 2, np.maximum(np.asarray(depth, float), 1e-3) / 2
    h = ((a - b) / (a + b)) ** 2
    return np.pi * (a + b) * (1 + 3 * h / (10 + np.sqrt(4 - 3 * h)))


def _run(row: np.ndarray, x: float) -> tuple[int, int] | None:
    """First and last column of the run of body pixels that holds column `x`, or the nearest one."""
    d = np.diff(np.r_[0, row.astype(np.int8), 0])
    starts, ends = np.flatnonzero(d == 1), np.flatnonzero(d == -1) - 1
    if not len(starts):
        return None
    k = int(np.argmin(np.maximum(np.maximum(starts - x, x - ends), 0)))
    return int(starts[k]), int(ends[k])


def readings(front: "View", side: "View", k_front: float, k_side: float) -> dict[str, float]:
    """Every reading by name, in cm. A reading the outline does not give is not a number: the measures that need it are then not measured."""
    r: dict[str, float] = {}
    nan = float("nan")
    if front.detection.mask is None or side.detection.mask is None or front.extent is None or side.extent is None:
        return r
    joints = {"shoulder": (g.LEFT_SHOULDER, g.RIGHT_SHOULDER), "hip": (g.LEFT_HIP, g.RIGHT_HIP), "knee": (g.LEFT_KNEE, g.RIGHT_KNEE), "ankle": (g.LEFT_ANKLE, g.RIGHT_ANKLE)}
    for tag, view, k in (("f", front, k_front), ("s", side, k_side)):
        sole = view.extent[1] + 1
        for name, (a, b) in joints.items():
            r[f"{tag}_{name}"] = (sole - view.mid_y(a, b)) * k
        r[f"{tag}_nose"] = (sole - view.px_y(g.NOSE)) * k
    apart = lambda a, b: float(np.hypot(front.px_x(a) - front.px_x(b), front.px_y(a) - front.px_y(b))) * k_front  # noqa: E731
    r["shoulders"] = apart(g.LEFT_SHOULDER, g.RIGHT_SHOULDER)
    r["hips"] = apart(g.LEFT_HIP, g.RIGHT_HIP)
    r["arms"] = (apart(g.LEFT_SHOULDER, g.LEFT_ELBOW) + apart(g.LEFT_ELBOW, g.LEFT_WRIST) + apart(g.RIGHT_SHOULDER, g.RIGHT_ELBOW) + apart(g.RIGHT_ELBOW, g.RIGHT_WRIST)) / 2
    r["shins"] = (apart(g.LEFT_KNEE, g.LEFT_ANKLE) + apart(g.RIGHT_KNEE, g.RIGHT_ANKLE)) / 2

    # the trunk, arms taken out of the front view
    def spine(view: "View", y: float) -> float:
        t = np.clip((y - view.shoulder_y) / max(view.hip_y - view.shoulder_y, 1.0), 0.0, 1.1)
        top, low = view.mid_x(g.LEFT_SHOULDER, g.RIGHT_SHOULDER), view.mid_x(g.LEFT_HIP, g.RIGHT_HIP)
        return float(top + (low - top) * t)

    wide, deep = [], []
    for up in TRUNK:
        yf, ys = front.row_at(up), side.row_at(up)
        w, d = front.trunk_width(yf, spine(front, yf)), side.run_width(ys, spine(side, ys))
        wide.append(nan if w is None else w * k_front)
        deep.append(nan if d is None else d * k_side)
    wide, deep = steady(np.array(wide)), steady(np.array(deep))
    girth = around(wide, deep)
    for i in range(len(TRUNK)):
        r[f"w{i}"], r[f"d{i}"], r[f"e{i}"] = wide[i], deep[i], girth[i]

    # the neck: its narrowest row in each view
    for tag, view, k in (("f", front, k_front), ("s", side, k_side)):
        x = view.mid_x(g.LEFT_SHOULDER, g.RIGHT_SHOULDER) if tag == "f" else (view.mid_x(g.LEFT_SHOULDER, g.RIGHT_SHOULDER) + view.px_x(g.NOSE)) / 2
        widths = [w for up in NECK if (w := view.run_width(view.row_at(up), x)) is not None]
        r[f"{tag}_neck"] = min(widths) * k if widths else nan
    r["neck"] = float(around(r["f_neck"], r["s_neck"]))

    # the top edge of the shoulders, above the line of the joints, and the back's edge in the side view
    mask, mid = front.detection.mask, front.mid_x(g.LEFT_SHOULDER, g.RIGHT_SHOULDER)
    half = abs(front.px_x(g.LEFT_SHOULDER) - front.px_x(g.RIGHT_SHOULDER)) / 2
    trunk = max(front.hip_y - front.shoulder_y, 1.0)
    below = mask[: int(front.shoulder_y + 0.6 * trunk)]
    for out in (0.35, 0.5, 0.65, 0.8, 1.0, 1.15, 1.3):
        tops = []
        for sign in (1, -1):
            x = int(mid + sign * out * half)
            column = np.flatnonzero(below[:, x]) if 0 <= x < mask.shape[1] else np.array([])
            if column.size:
                tops.append(front.shoulder_y - column[0])
        r[f"top{out}"] = float(np.mean(tops)) * k_front if tops else nan
    smask, x0 = side.detection.mask, side.mid_x(g.LEFT_SHOULDER, g.RIGHT_SHOULDER)
    faces = 1.0 if side.px_x(g.NOSE) >= x0 else -1.0  # which way the person looks
    long = max(side.hip_y - side.shoulder_y, 1.0)

    def edge(y: float, ahead: bool, x: float) -> float:
        row = int(round(y))
        run = _run(smask[row], x) if 0 <= row < smask.shape[0] else None
        if run is None:
            return nan
        return float(run[1] if (faces > 0) == ahead else run[0])

    for down in (-0.2, -0.1, 0.0, 0.1, 0.25, 0.4):
        r[f"back{down}"] = (x0 - edge(side.shoulder_y + down * long, False, x0)) * faces * k_side

    # the tape down the front, along the side view's front edge
    ups = np.linspace(0.82, 0.46, 73)
    line = np.array([edge(side.row_at(u), True, spine(side, side.row_at(u))) for u in ups]) * faces * k_side
    if np.isfinite(line).all():
        smooth = np.convolve(np.pad(line, 2, mode="edge"), np.ones(5) / 5, "valid")
        step = (ups[0] - ups[1]) * side.mask_height * k_side
        length = np.r_[0.0, np.cumsum(np.hypot(np.diff(smooth), step))]
        chest = (ups <= 0.78) & (ups >= 0.66)
        r["apex"] = float(ups[chest][np.argmax(smooth[chest])]) * side.mask_height * k_side
        r["apex_out"] = float(smooth[chest].max() - np.interp(0.6285, ups[::-1], smooth[::-1]))
        for stop in FRONT_LINE:
            r[f"line{stop}"] = float(np.interp(-stop, -ups, length))
    else:
        r["apex"] = r["apex_out"] = nan
        for stop in FRONT_LINE:
            r[f"line{stop}"] = nan

    # limbs
    both = lambda pair: float(np.mean(pair)) if all(v is not None for v in pair) else nan  # noqa: E731
    for segment in ("upper", "fore"):
        for at in ARM_AT:
            r[f"{segment}{at}"] = both([front.arm_width(s, segment, at) for s in ("left", "right")]) * k_front
    for part, (a, b) in {"thigh": ("hip", "knee"), "calf": ("knee", "ankle")}.items():
        for at in LEG_AT:
            legs, y = [], 0.0
            for s, i in (("left", 0), ("right", 1)):
                y = front.px_y(joints[a][i]) + at * (front.px_y(joints[b][i]) - front.px_y(joints[a][i]))
                if part == "thigh":
                    legs.append(front.leg_width(s, y))
                else:
                    x = front.px_x(joints[a][i]) + at * (front.px_x(joints[b][i]) - front.px_x(joints[a][i]))
                    legs.append(front.run_width(y, x))
            ys = side.mid_y(*joints[a]) + at * (side.mid_y(*joints[b]) - side.mid_y(*joints[a]))
            xs = side.mid_x(*joints[a]) + at * (side.mid_x(*joints[b]) - side.mid_x(*joints[a]))
            deep_leg = side.run_width(ys, xs)
            r[f"{part}_w{at}"] = both(legs) * k_front
            r[f"{part}_d{at}"] = nan if deep_leg is None else deep_leg * k_side
            r[f"{part}_e{at}"] = float(around(r[f"{part}_w{at}"], r[f"{part}_d{at}"]))
    crotch = front.crotch_y()
    r["crotch"] = nan if crotch is None else (front.extent[1] + 1 - crotch) * k_front
    return r
