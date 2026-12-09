"""Mask geometry that splits the limbs from the trunk before any width is read (pure numpy and cv2, pixels)."""

import cv2
import numpy as np

Point = tuple[float, float]


def mask_extent(mask: np.ndarray) -> tuple[int, int] | None:
    """The first and last row that hold the person: head top and sole."""
    rows = np.flatnonzero(mask.any(axis=1))
    return (int(rows[0]), int(rows[-1])) if rows.size else None


def run_bounds(mask: np.ndarray, y: float, x: float) -> tuple[int, int] | None:
    """Start and end column of the run of mask pixels on row `y` that holds column `x`, or the nearest run."""
    row = int(round(y))
    if not 0 <= row < mask.shape[0]:
        return None
    cols = np.flatnonzero(mask[row])
    if cols.size == 0:
        return None
    breaks = np.flatnonzero(np.diff(cols) > 1)
    starts = np.concatenate(([cols[0]], cols[breaks + 1]))
    ends = np.concatenate((cols[breaks], [cols[-1]]))
    col = int(round(x))
    inside = np.flatnonzero((starts <= col) & (col <= ends))
    k = int(inside[0]) if inside.size else int(np.argmin(np.minimum(np.abs(starts - col), np.abs(ends - col))))
    return int(starts[k]), int(ends[k])


def _march(mask: np.ndarray, p: Point, step: Point, limit: float) -> float:
    """Pixels from `p` along `step` (a unit vector) while the mask holds; 0 when `p` is outside."""
    h, w = mask.shape
    s = 0.0
    while s < limit:
        x, y = int(round(p[0] + step[0] * s)), int(round(p[1] + step[1] * s))
        if not (0 <= x < w and 0 <= y < h and mask[y, x]):
            break
        s += 1.0
    return s


def limb_width(mask: np.ndarray, a: Point, b: Point, t: float, outward: float, limit: float) -> float | None:
    """The width of a limb square to its axis a-b at fraction `t` along it. The outer edge is always the limb's own edge; the inner edge is
    read when a gap shows it (inner run shorter than 1.8 outer runs) and otherwise taken symmetric about the axis, because a limb that touches
    the trunk has no visible inner edge."""
    ax = np.array(b, float) - np.array(a, float)
    length = float(np.hypot(*ax))
    if length < 1.0:
        return None
    ax /= length
    n = np.array([-ax[1], ax[0]])
    if n[0] * outward < 0:
        n = -n
    p = (a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1]))
    out = _march(mask, p, tuple(n), limit)
    if out < 2.0:
        snapped = _snap(mask, p, n, limit)
        if snapped is None:
            return None
        return _march(mask, snapped, tuple(n), limit) + _march(mask, snapped, tuple(-n), limit) - 1.0
    inner = _march(mask, p, tuple(-n), limit)
    return out + inner if inner < 1.8 * out else 2.0 * out


def _snap(mask: np.ndarray, p: Point, n: np.ndarray, limit: float) -> Point | None:
    """The nearest mask pixel to `p` along the normal `n` within `limit` pixels (a landmark that sits just off the limb)."""
    h, w = mask.shape
    for s in range(1, int(limit) + 1):
        for sign in (1.0, -1.0):
            x, y = int(round(p[0] + sign * n[0] * s)), int(round(p[1] + sign * n[1] * s))
            if 0 <= x < w and 0 <= y < h and mask[y, x]:
                return (float(x), float(y))
    return None


def remove_limb(mask: np.ndarray, a: Point, b: Point, width: float) -> np.ndarray:
    """A copy of `mask` without the capsule of this width around the segment a-b."""
    cap = np.zeros(mask.shape, np.uint8)
    cv2.line(cap, (int(round(a[0])), int(round(a[1]))), (int(round(b[0])), int(round(b[1]))), 255, max(1, int(round(width))), cv2.LINE_8)
    return mask & (cap == 0)


def row_width(mask: np.ndarray, y: float, x: float, outward: float, limit: float) -> float | None:
    """The width of a limb on row `y` about its axis at column `x`: the same outer-edge and inner-edge rule as limb_width, along the row."""
    p = (x, y)
    out = _march(mask, p, (outward, 0.0), limit)
    if out < 2.0:
        return None
    inner = _march(mask, p, (-outward, 0.0), limit)
    return out + inner if inner < 1.8 * out else 2.0 * out
