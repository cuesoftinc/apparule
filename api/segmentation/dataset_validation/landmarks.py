"""Landmarks and tapes on an Anny mesh that the estimator's tape does not take: the navel girth, ANSUR's sleeve outseam over the shoulder, the girth above the knee.

All lengths in metres inside, centimetres on return. Needs the mesh's `BodyTape` (benchmark/body_truth.py); numpy only.
"""

import numpy as np

from benchmark.body_truth import MeasureError
from benchmark.slicing import polyline_length

# The navel on Anny's base mesh is a ring of finely meshed vertices on the front midline (found by local edge length; indices of the
# default topology): the navel level is their mean height.
NAVEL_VERTICES = tuple(range(4095, 4106)) + tuple(range(10727, 10733))
KNEE_ABOVE = 0.03  # metres above the knee joint: ANSUR's suprapatella (the top of the kneecap) lies a few centimetres above the joint line
SLEEVE_PLANES_DEG = (-30.0, 0.0, 30.0)  # the tape's plane turned about the acromion-stylion line; 0 is the frontal plane, the outside of the arm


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


def _upper_chain(pts: np.ndarray) -> np.ndarray:
    """The upper convex chain (largest t for each s) of 2-D points (s, t) from the smallest s to the largest: a tape pulled taut over the outside."""
    pts = pts[np.lexsort((pts[:, 1], pts[:, 0]))]
    chain: list[np.ndarray] = []
    for p in pts:
        while len(chain) >= 2 and (chain[-1][0] - chain[-2][0]) * (p[1] - chain[-2][1]) - (chain[-1][1] - chain[-2][1]) * (p[0] - chain[-2][0]) >= 0:
            chain.pop()
        chain.append(p)
    return np.array(chain)


def _walk(points: np.ndarray, start: int, step: int, along: np.ndarray, s_end: float, limit: float) -> np.ndarray | None:
    """Points of a closed section walked from `start` in one direction until their position along the line reaches s_end (the last one interpolated);
    None when that never happens within `limit` of path length."""
    n = len(points)
    path = [points[start]]
    length = 0.0
    i = start
    for _ in range(n):
        j = (i + step) % n
        a, b = points[i], points[j]
        sa, sb = float((a - points[start]) @ along), float((b - points[start]) @ along)
        length += float(np.linalg.norm(b - a))
        if length > limit:
            return None
        if sa < s_end <= sb or (sb >= s_end and sa >= s_end):
            t = (s_end - sa) / (sb - sa) if sb != sa else 0.0
            path.append(a + np.clip(t, 0.0, 1.0) * (b - a))
            return np.array(path)
        path.append(b)
        i = j
    return None


def sleeve_outseam_side(tape, side: str, planes_deg: tuple[float, ...] = SLEEVE_PLANES_DEG) -> float:
    """ANSUR's sleeve outseam on one arm, cm: from the acromion over the shoulder and deltoid, spanning the hollows, to the wrist (stylion),
    a tape pulled taut over the outside of the arm. Taken in planes through the acromion and the wrist and averaged over `planes_deg`."""
    ac = tape.acromion(side)
    wrist = tape.j[f"wrist_{side}"]
    chord = wrist - ac
    reach = float(np.linalg.norm(chord))
    along = chord / reach
    out = np.array([1.0 if side == "l" else -1.0, 0.0, 0.0])
    lateral = out - (out @ along) * along
    lateral /= np.linalg.norm(lateral)
    depth = np.cross(along, lateral)
    lengths = []
    for deg in planes_deg:
        a = np.radians(deg)
        lat = np.cos(a) * lateral + np.sin(a) * depth
        normal = np.cross(along, lat)
        loops = tape.mesh.section(ac, normal)
        best = None
        for lp in loops:
            d = np.linalg.norm(lp.points - ac, axis=1)
            k = int(np.argmin(d))
            if d[k] < 0.01 and (best is None or d[k] < best[0]):
                best = (d[k], lp.points, k)
        if best is None:
            raise MeasureError("no section through the acromion")
        _, pts, k = best
        paths = [p for p in (_walk(pts, k, step, along, reach, 1.6 * reach) for step in (1, -1)) if p is not None]
        if not paths:
            raise MeasureError("the section never reaches the wrist level")
        # the way down the outside of the arm is the one that swings further out
        path = max(paths, key=lambda p: float(((p - pts[k]) @ lat).max()))
        st = np.stack([(path - pts[k]) @ along, (path - pts[k]) @ lat], axis=1)
        st = st[st[:, 0] >= 0.0]
        lengths.append(polyline_length(_upper_chain(st)))
    return float(np.mean(lengths)) * 100


def sleeve_outseam(tape) -> float:
    """ANSUR's sleeve outseam on the mesh: both arms averaged, cm."""
    return float(np.mean([sleeve_outseam_side(tape, s) for s in "lr"]))


__all__ = ["navel_z", "navel_girth", "knee_above_girth", "sleeve_outseam", "sleeve_outseam_side"]
