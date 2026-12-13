"""A numpy mannequin with analytic cross sections, so tests can check the maths without Anny.

Every part is a stack of ellipse rings (semi-axes in cm), so the true girth and the true
inside of the body are known in closed form.
"""

from __future__ import annotations

import numpy as np

from tryon.body import ARM, FOOT, HAND, HEAD, LEG, TORSO, Body

COLS = 48
HPS = 55.0
FLOOR = -108.0

# z, semi-axis x, semi-axis y (front is -y)
TORSO_PROFILE = {
    "female": [(-8, 12.5, 9.5), (-3, 16.0, 10.8), (3, 17.0, 11.0), (12, 14.0, 9.6), (20, 12.5, 8.8), (27, 13.4, 9.4),
               (33, 14.4, 10.2), (37, 15.0, 11.6), (41, 15.6, 10.6), (47, 17.5, 9.6), (52, 18.5, 8.4), (55, 8.5, 6.2)],
    "male": [(-8, 14.0, 10.0), (-3, 17.0, 11.2), (3, 17.8, 11.6), (12, 16.2, 10.8), (20, 15.6, 10.6), (27, 16.6, 11.0),
             (33, 18.0, 11.6), (37, 18.6, 12.0), (41, 18.9, 11.4), (47, 20.0, 10.4), (52, 20.5, 9.0), (55, 9.0, 6.4)],
}  # fmt: skip


def ellipse_perimeter(a: float, b: float) -> float:
    h = ((a - b) / (a + b)) ** 2
    return float(np.pi * (a + b) * (1.0 + 3.0 * h / (10.0 + np.sqrt(4.0 - 3.0 * h))))


def torso_axes(sex: str, z: float) -> tuple[float, float]:
    t = np.array(TORSO_PROFILE[sex])
    return float(np.interp(z, t[:, 0], t[:, 1])), float(np.interp(z, t[:, 0], t[:, 2]))


def leg_axes(z: float, sex: str = "female") -> tuple[float, float]:
    """Semi-axes of one leg ellipse at height z (the leg centre is x = +-8.6, y = 0)."""
    if z >= -52.0:
        k = 0.025 * (-z - 8.0)
        return 7.4 - k, 7.6 - k
    k = 0.02 * (-z - 52.0)
    return 5.6 - k, 5.8 - k


def _tube(rings: list[np.ndarray], group: int, cap_top: bool = True, cap_bottom: bool = True):
    """rings: (COLS, 3) arrays ordered top to bottom, counter-clockwise seen from above."""
    v = np.concatenate(rings)
    faces = []
    for r in range(len(rings) - 1):
        for j in range(COLS):
            a, b = r * COLS + j, r * COLS + (j + 1) % COLS
            c, d = (r + 1) * COLS + j, (r + 1) * COLS + (j + 1) % COLS
            faces += [(a, c, b), (b, c, d)]
    extra = []
    for ring_i, flip, on in ((0, False, cap_top), (len(rings) - 1, True, cap_bottom)):
        if not on:
            continue
        ctr = len(v) + len(extra)
        extra.append(rings[ring_i].mean(0))
        for j in range(COLS):
            a, b = ring_i * COLS + j, ring_i * COLS + (j + 1) % COLS
            faces.append((ctr, a, b) if not flip else (ctr, b, a))
    verts = np.concatenate([v, np.array(extra)]) if extra else v
    return verts, np.array(faces), np.full(len(verts), group)


def _ellipse_ring(cx: float, cy: float, z: float, ax: float, ay: float) -> np.ndarray:
    th = np.arange(COLS) * 2.0 * np.pi / COLS
    # phi=0 front (-y), 90 degrees to the left (+x), as the garment code expects
    return np.stack([cx + ax * np.sin(th), cy - ay * np.cos(th), np.full(COLS, z)], axis=1)


def _oriented(rings, group, **kw):
    v, f, g = _tube(rings, group, **kw)
    vol = np.einsum("ij,ij->i", v[f[:, 0]], np.cross(v[f[:, 1]], v[f[:, 2]])).sum() / 6.0
    return v, (f[:, ::-1] if vol < 0 else f), g


def _axis_tube(p0: np.ndarray, p1: np.ndarray, r0: float, r1: float, group: int, n: int = 8):
    a = (p1 - p0) / np.linalg.norm(p1 - p0)
    ref = np.array([0.0, -1.0, 0.0])
    e1 = ref - (ref @ a) * a
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(a, e1)
    th = np.arange(COLS) * 2.0 * np.pi / COLS
    rings = []
    for t in np.linspace(0.0, 1.0, n):
        c = p0 + t * (p1 - p0)
        r = r0 + t * (r1 - r0)
        rings.append(c + r * (np.cos(th)[:, None] * e1 + np.sin(th)[:, None] * e2))
    return _oriented(rings, group)


def make_mannequin(sex: str = "female", arm_deg: float = 30.0) -> Body:
    parts = []
    zs = np.array([p[0] for p in TORSO_PROFILE[sex]], float)[::-1]
    zs = np.unique(np.concatenate([zs, np.arange(-8, 55.1, 1.0)]))[::-1]
    parts.append(_oriented([_ellipse_ring(0, 0, z, *torso_axes(sex, z)) for z in zs], TORSO))
    parts.append(_oriented([_ellipse_ring(0, 1.5, z, 6.2, 6.4) for z in np.linspace(80, 53, 8)], HEAD))
    parts.append(_oriented([_ellipse_ring(0, 0.5, z, 8.0, 10.0) for z in np.linspace(84, 68, 6)], HEAD))
    sh = TORSO_PROFILE[sex][-3]
    for s in (1.0, -1.0):
        top = np.array([s * (sh[1] - 1.5), 0.0, 47.0])
        wrist = top + 55.0 * np.array([s * np.sin(np.radians(arm_deg)), 0.0, -np.cos(np.radians(arm_deg))])
        back = top - 5.0 * (wrist - top) / np.linalg.norm(wrist - top)
        parts.append(_axis_tube(back, wrist, 5.0 if sex == "female" else 5.6, 3.0, ARM))
        parts.append(_axis_tube(wrist, wrist + 9.0 * (wrist - top) / np.linalg.norm(wrist - top), 3.0, 2.2, HAND))
        lx = s * 8.6
        parts.append(_oriented([_ellipse_ring(lx, 0.0, z, 7.4 - 0.025 * (-z - 8.0), 7.6 - 0.025 * (-z - 8.0)) for z in np.linspace(-6, -52, 12)], LEG))
        parts.append(_oriented([_ellipse_ring(lx, 0.0, z, 5.6 - 0.02 * (-z - 52.0), 5.8 - 0.02 * (-z - 52.0)) for z in np.linspace(-52, -100, 12)], LEG))
        parts.append(_oriented([_ellipse_ring(lx, -3.0, z, 3.8, 10.0) for z in np.linspace(-100, FLOOR, 3)], FOOT))
    verts, faces, groups, off = [], [], [], 0
    for v, f, g in parts:
        verts.append(v)
        faces.append(f + off)
        groups.append(g)
        off += len(v)
    j = {
        "upperarm01.L": np.array([sh[1] - 1.5, 0.0, 47.0]),
        "upperarm01.R": np.array([-(sh[1] - 1.5), 0.0, 47.0]),
        "upperleg01.L": np.array([8.6, 0.0, -6.0]),
        "lowerleg01.L": np.array([8.6, 0.0, -52.0]),
        "foot.L": np.array([8.6, 0.0, -100.0]),
        "neck01": np.array([0.0, 1.5, 55.0]),
    }
    for s, n in ((1.0, "L"), (-1.0, "R")):
        top = j[f"upperarm01.{n}"]
        d = np.array([s * np.sin(np.radians(arm_deg)), 0.0, -np.cos(np.radians(arm_deg))])
        j[f"lowerarm01.{n}"] = top + 28.0 * d
        j[f"wrist.{n}"] = top + 55.0 * d
    return Body(f"mannequin_{sex}", np.concatenate(verts), np.concatenate(faces), np.concatenate(groups), j, {}, sex)
