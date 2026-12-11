"""Features of one capture for the learned fit: what the two photos say about the body, as numbers.

Everything is read from a pose Detection (33 landmarks and the person mask) of each view and is in units
of the person's own mask height, so the photo's size and distance drop out. The estimator multiplies
them by the typed height to get centimetres (`to_cm`). Per view:

- 33 landmarks (x, y) from the mask's top and the body's centre line;
- the person's runs of mask pixels on `ROWS` rows: the first, the central and the last run's two
  edges (the arms, the trunk and the legs show up as separate runs), on rows spread over the whole
  body and on rows anchored between the landmarks (neck, shoulders to hips, hips to knees, knees to ankles),
  so the chest, waist and hip rows are found on the body whatever its proportions;
- a few scalars (how much of the frame the body fills, landmark visibility).
"""

from dataclasses import dataclass

import numpy as np

LEFT_SHOULDER, RIGHT_SHOULDER, LEFT_HIP, RIGHT_HIP = 11, 12, 23, 24
LEFT_KNEE, RIGHT_KNEE, LEFT_ANKLE, RIGHT_ANKLE, NOSE = 25, 26, 27, 28, 0
N_LANDMARKS = 33
MIN_RUN = 0.004  # a run narrower than this (as a fraction of the mask height) is speckle, not body
EDGES_PER_ROW = 6  # first run start and end, central run start and end, last run start and end


def _spans(n: int, lo: float, hi: float) -> np.ndarray:
    return np.linspace(lo, hi, n)


# (anchor from, anchor to, fractions along it): rows between landmarks, extended a little past the ends
ANCHORED = (
    ("nose", "shoulder", _spans(6, 0.2, 1.0)),
    ("shoulder", "hip", _spans(26, -0.12, 1.1)),
    ("hip", "knee", _spans(14, -0.1, 1.0)),
    ("knee", "ankle", _spans(8, 0.0, 1.0)),
)
N_ABSOLUTE = 56
ABSOLUTE = _spans(N_ABSOLUTE, 0.1, 0.985)  # fractions of the mask height from its top
N_ROWS = N_ABSOLUTE + sum(len(f) for _, _, f in ANCHORED)


@dataclass
class ViewFeatures:
    values: np.ndarray  # dimensionless, units of mask height
    mask_height_px: float


def _runs(row: np.ndarray, min_width: float) -> tuple[np.ndarray, np.ndarray]:
    cols = np.flatnonzero(row)
    if cols.size == 0:
        return np.empty(0), np.empty(0)
    breaks = np.flatnonzero(np.diff(cols) > 1)
    starts = np.concatenate(([cols[0]], cols[breaks + 1])).astype(float)
    ends = np.concatenate((cols[breaks], [cols[-1]])).astype(float)
    keep = (ends - starts + 1) >= min_width
    return starts[keep], ends[keep]


def _row_edges(mask: np.ndarray, y: float, centre_x: float, min_width: float) -> np.ndarray:
    """First, central and last run (start, end) on a row, in pixels; zeros at the centre when the row is empty."""
    out = np.full(EDGES_PER_ROW, centre_x)
    row = int(round(y))
    if not 0 <= row < mask.shape[0]:
        return out
    starts, ends = _runs(mask[row], min_width)
    if starts.size == 0:
        return out
    inside = np.flatnonzero((starts <= centre_x) & (centre_x <= ends))
    k = int(inside[0]) if inside.size else int(np.argmin(np.minimum(np.abs(starts - centre_x), np.abs(ends - centre_x))))
    out[:] = starts[0], ends[0], starts[k], ends[k], starts[-1], ends[-1]
    return out


def view_features(landmarks, mask: np.ndarray, width: int, height: int) -> ViewFeatures:
    """Features of one view. `landmarks` are the detector's 33 (x, y normalised to the image, visibility)."""
    rows = np.flatnonzero(mask.any(axis=1))
    if rows.size == 0:
        raise ValueError("the mask is empty")
    top, bottom = float(rows[0]), float(rows[-1])
    h = bottom - top + 1.0
    xs = np.array([lm.x * width for lm in landmarks])
    ys = np.array([lm.y * height for lm in landmarks])
    vis = np.array([lm.visibility for lm in landmarks])

    def mid_y(a: int, b: int) -> float:
        return (ys[a] + ys[b]) / 2

    anchor_y = {
        "nose": ys[NOSE],
        "shoulder": mid_y(LEFT_SHOULDER, RIGHT_SHOULDER),
        "hip": mid_y(LEFT_HIP, RIGHT_HIP),
        "knee": mid_y(LEFT_KNEE, RIGHT_KNEE),
        "ankle": max(ys[LEFT_ANKLE], ys[RIGHT_ANKLE]),
    }
    centre_x = float((xs[LEFT_SHOULDER] + xs[RIGHT_SHOULDER] + xs[LEFT_HIP] + xs[RIGHT_HIP]) / 4)

    sample_y = [top + f * h for f in ABSOLUTE]
    for a, b, fractions in ANCHORED:
        sample_y += [anchor_y[a] + f * (anchor_y[b] - anchor_y[a]) for f in fractions]
    min_width = MIN_RUN * h
    edges = np.stack([_row_edges(mask, y, centre_x, min_width) for y in sample_y])  # (rows, 6)
    totals_left = np.array([_extent(mask, y)[0] for y in sample_y])
    totals_right = np.array([_extent(mask, y)[1] for y in sample_y])

    parts = [
        ((xs - centre_x) / h),
        ((ys - top) / h),
        ((edges - centre_x) / h).ravel(),
        ((totals_left - centre_x) / h),
        ((totals_right - centre_x) / h),
    ]
    scalars = np.array([h / height, (top / height), (centre_x / width), vis.mean(), vis[[LEFT_ANKLE, RIGHT_ANKLE]].mean(), mask.sum() / (h * h)])
    return ViewFeatures(np.concatenate(parts + [scalars]), h)


def _extent(mask: np.ndarray, y: float) -> tuple[float, float]:
    row = int(round(y))
    if not 0 <= row < mask.shape[0]:
        return 0.0, 0.0
    cols = np.flatnonzero(mask[row])
    return (float(cols[0]), float(cols[-1])) if cols.size else (0.0, 0.0)


def raw_features(front, side) -> np.ndarray:
    """Both views' dimensionless features for two Detections (kept as they are, so a height can be applied later)."""
    f = view_features(front.landmarks, front.mask, front.width, front.height)
    s = view_features(side.landmarks, side.mask, side.width, side.height)
    return np.concatenate([f.values, s.values])


def to_cm(raw: np.ndarray, height_cm: float) -> np.ndarray:
    """The model input: the length-like features scaled to centimetres by the height (the scalar tail of each view, fractions and
    visibility, is left alone), then the height. `raw` is one row or a matrix of rows."""
    out = np.atleast_2d(raw).astype(np.float64).copy()
    heights = np.broadcast_to(np.asarray(height_cm, dtype=np.float64), (out.shape[0],))
    for v in range(2):
        lo = v * VIEW_DIM
        out[:, lo : lo + VIEW_DIM - N_SCALARS] *= heights[:, None]
    full = np.concatenate([out, heights[:, None]], axis=1)
    return full[0] if np.ndim(raw) == 1 else full


WEIGHT_DEFAULT_KG = 70.0  # what the weight input holds when none is typed, beside a flag that says so
N_WEIGHT_INPUTS = 2  # the weight (kg) and whether it was typed


def weight_inputs(weight_kg: np.ndarray | float | None, n: int) -> np.ndarray:
    """The model's two weight inputs for `n` captures: each typed weight and a 1, or the default and a 0 where none was typed (NaN or None)."""
    w = np.full(n, np.nan) if weight_kg is None else np.broadcast_to(np.asarray(weight_kg, dtype=np.float64), (n,))
    typed = ~np.isnan(w)
    return np.stack([np.where(typed, w, WEIGHT_DEFAULT_KG), typed.astype(np.float64)], axis=1)


N_SCALARS = 6
VIEW_DIM = 2 * N_LANDMARKS + N_ROWS * EDGES_PER_ROW + 2 * N_ROWS + N_SCALARS
FEATURE_DIM = 2 * VIEW_DIM + 1
MODEL_INPUT_DIM = FEATURE_DIM + 1 + N_WEIGHT_INPUTS  # the features and the height, the sex, then the weight inputs
