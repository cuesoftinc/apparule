"""Garment shells lofted from body sections.

A shell is a stack of closed rings. Each ring is the body's section (a convex hull,
as a tape measure sees it) pushed outwards to a target circumference. Where the fabric
is longer than the silhouette needs (skirt flares), the extra length becomes folds.
"""

from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np

from .body import Body
from .geometry import (
    RING_COLUMNS,
    hull_radial,
    phis,
    plane_section,
    ring_perimeter,
    smooth_along,
)

OFFSET_MIN = 0.5  # cm kept between cloth and skin
OFFSET_CAP = 3.0  # cm of uniform stand-off before a ring starts to round into a circle


@dataclass
class Stations:
    origin: np.ndarray  # (Z, 3)
    axis: np.ndarray  # (Z, 3) unit, section plane normal
    e_f: np.ndarray  # (Z, 3) in-plane direction of phi = 0
    e_l: np.ndarray  # (Z, 3) in-plane direction of phi = 90 degrees

    def __len__(self) -> int:
        return len(self.origin)


def vertical_stations(zs: np.ndarray, e_f=(0.0, -1.0, 0.0), e_l=(1.0, 0.0, 0.0)) -> Stations:
    n = len(zs)
    o = np.zeros((n, 3))
    o[:, 2] = zs
    tile = lambda v: np.tile(np.asarray(v, float), (n, 1))  # noqa: E731
    return Stations(o, tile((0, 0, 1)), tile(e_f), tile(e_l))


def axis_stations(start: np.ndarray, end: np.ndarray, n: int, ref: np.ndarray) -> Stations:
    a = (end - start) / np.linalg.norm(end - start)
    ef = ref - (ref @ a) * a
    ef /= np.linalg.norm(ef)
    el = np.cross(a, ef)
    ts = np.linspace(0.0, 1.0, n)[:, None]
    tile = lambda v: np.tile(v, (n, 1))  # noqa: E731
    return Stations(start + ts * (end - start), tile(a), tile(ef), tile(el))


@dataclass
class BodyRings:
    st: Stations
    centre: np.ndarray  # (Z, 2) in-plane
    r: np.ndarray  # (Z, K) hull radius about centre
    perim: np.ndarray  # (Z,) exact hull perimeter


def repair_stations(cen: np.ndarray, rad: np.ndarray, per: np.ndarray, window: int = 3, tol: float = 0.25) -> int:
    """Replace stations whose section broke (perimeter off the local median by more than `tol`) by interpolation, in place.

    Returns how many were replaced.
    """
    n = len(per)
    med = np.array([np.median(per[max(0, i - window) : i + window + 1]) for i in range(n)])
    bad = np.abs(per - med) > tol * med
    if not bad.any() or bad.all():
        return 0
    good = np.where(~bad)[0]
    at = np.where(bad)[0]
    for col in range(rad.shape[1]):
        rad[at, col] = np.interp(at, good, rad[good, col])
    for col in range(cen.shape[1]):
        cen[at, col] = np.interp(at, good, cen[good, col])
    per[at] = np.interp(at, good, per[good])
    return int(bad.sum())


def body_rings(
    body: Body,
    st: Stations,
    groups: tuple[int, ...],
    k: int = RING_COLUMNS,
    radius_limit: float | None = None,
    sigma: float = 2.0,
) -> BodyRings:
    ok = np.isin(body.groups[body.faces], groups).all(1)
    n = len(st)
    cen, rad, per = np.zeros((n, 2)), np.zeros((n, k)), np.zeros(n)
    for i in range(n):
        p = plane_section(body.vertices, body.faces, ok, st.origin[i], st.axis[i])
        q = p - st.origin[i]
        if radius_limit is not None:
            q = q[np.linalg.norm(q, axis=1) < radius_limit]
        xy = np.stack([q @ st.e_f[i], q @ st.e_l[i]], axis=1)
        cen[i], rad[i], per[i] = hull_radial(xy, k)
    repair_stations(cen, rad, per)
    sm = smooth_along(rad, sigma, 0)
    return BodyRings(st, cen, np.maximum(sm, rad), per)


def body_rings_half(body: Body, st: Stations, groups: tuple[int, ...], keep: np.ndarray, k: int = RING_COLUMNS, sigma: float = 2.0) -> BodyRings:
    """Rings of one leg's half of the pelvis: section points with `keep(x)` plus the centre seam."""
    ok = np.isin(body.groups[body.faces], groups).all(1)
    n = len(st)
    cen, rad, per = np.zeros((n, 2)), np.zeros((n, k)), np.zeros(n)
    for i in range(n):
        p = plane_section(body.vertices, body.faces, ok, st.origin[i], st.axis[i])
        side = p[keep(p[:, 0])]
        mid = p[np.abs(p[:, 0]) < 1.0]
        if len(mid):
            ys = p[np.abs(p[:, 0]) < 1.5][:, 1]
            seam = np.array([[0.0, ys.min(), st.origin[i, 2]], [0.0, ys.max(), st.origin[i, 2]]])
            side = np.concatenate([side, seam])
        q = side - st.origin[i]
        xy = np.stack([q @ st.e_f[i], q @ st.e_l[i]], axis=1)
        cen[i], rad[i], per[i] = hull_radial(xy, k)
    sm = smooth_along(rad, sigma, 0)
    return BodyRings(st, cen, np.maximum(sm, rad), per)


def _bisect(fn, lo: float, hi: float, target: float, it: int = 40) -> float:
    for _ in range(it):
        mid = 0.5 * (lo + hi)
        if fn(mid) < target:
            lo = mid
        else:
            hi = mid
    return 0.5 * (lo + hi)


def envelope_ring(r_h: np.ndarray, target: float) -> tuple[np.ndarray, bool]:
    """Smallest convex-ish ring that clears the hull and has perimeter `target`.

    Returns (radii, clamped) where clamped means the target was below what clears the skin.
    """
    base = r_h + OFFSET_MIN
    p0 = ring_perimeter(base)
    if target <= p0:
        return base, True
    d = _bisect(lambda d: ring_perimeter(base + d), 0.0, OFFSET_CAP, target)
    ring = base + d
    if ring_perimeter(ring) >= target - 1e-3 or d < OFFSET_CAP - 1e-6:
        return ring, False
    rmax = ring.max()
    circ = np.full_like(ring, rmax)
    if ring_perimeter(circ) >= target:
        w = _bisect(lambda w: ring_perimeter((1 - w) * ring + w * circ), 0.0, 1.0, target)
        return (1 - w) * ring + w * circ, False
    return circ * (target / ring_perimeter(circ)), False


def fold_ring(env: np.ndarray, fabric: float, folds: int, phase: float, power: float = 1.6) -> np.ndarray:
    """Radial flutes on top of the envelope until the ring is as long as the fabric."""
    ph = phis(len(env))
    w = ((1.0 + np.cos(folds * ph + phase)) / 2.0) ** power
    if ring_perimeter(env) >= fabric:
        return env
    a = _bisect(lambda a: ring_perimeter(env * (1.0 + a * w)), 0.0, 1.0, fabric)
    return env * (1.0 + a * w)


def solve_rings(
    br: BodyRings,
    envelope: np.ndarray,
    fabric: np.ndarray,
    folds: int = 0,
    zs_for_phase: np.ndarray | None = None,
    cap: np.ndarray | None = None,
) -> tuple[np.ndarray, np.ndarray]:
    """Garment radii (Z, K) and a per-station clamped flag."""
    n, k = br.r.shape
    out = np.zeros((n, k))
    clamped = np.zeros(n, bool)
    for i in range(n):
        env, clamped[i] = envelope_ring(br.r[i], float(envelope[i]))
        if folds and fabric[i] > ring_perimeter(env) + 0.05:
            z = zs_for_phase[i] if zs_for_phase is not None else i * 0.5
            out[i] = fold_ring(env, float(fabric[i]), folds, 0.5 * np.sin(z / 17.0))
        else:
            out[i] = env
        if cap is not None:
            out[i] = np.minimum(out[i], np.maximum(cap[i], br.r[i] + 0.2))
    return out, clamped


def obstacle_cap(body: Body, br: BodyRings, groups: tuple[int, ...], margin: float = 0.6, reach: float = 40.0) -> np.ndarray:
    """Per station and angle, the radius at which the ring would meet another limb (inf when clear)."""
    from scipy.ndimage import minimum_filter1d

    st, k = br.st, br.r.shape[1]
    ok = np.isin(body.groups[body.faces], groups).all(1)
    cap = np.full(br.r.shape, np.inf)
    for i in range(len(st)):
        p = plane_section(body.vertices, body.faces, ok, st.origin[i], st.axis[i])
        if not len(p):
            continue
        q = p - st.origin[i]
        xy = np.stack([q @ st.e_f[i], q @ st.e_l[i]], axis=1) - br.centre[i]
        rr = np.linalg.norm(xy, axis=1)
        near = rr < reach
        if not near.any():
            continue
        col = np.round((np.arctan2(xy[near, 1], xy[near, 0]) % (2 * np.pi)) / (2 * np.pi / k)).astype(int) % k
        row = np.full(k, np.inf)
        np.minimum.at(row, col, rr[near])
        cap[i] = minimum_filter1d(row, 7, mode="wrap") - margin
    return cap


def ring_points3d(st: Stations, centre: np.ndarray, r: np.ndarray) -> np.ndarray:
    ph = phis(r.shape[1])
    s = centre[:, :1] + r * np.cos(ph)
    t = centre[:, 1:2] + r * np.sin(ph)
    return st.origin[:, None, :] + s[..., None] * st.e_f[:, None, :] + t[..., None] * st.e_l[:, None, :]


@dataclass
class Panel:
    name: str
    c0: int
    c1: int  # inclusive column range, may wrap past K
    copies: int = 1


@dataclass
class Shell:
    """A lofted garment part: ring points, per-column extent, panel split."""

    name: str
    br: BodyRings
    P: np.ndarray  # (Z, K, 3)
    levels: np.ndarray  # (Z,) station coordinate (height for vertical tubes)
    top: np.ndarray  # (K,) continuous station index of the top edge per column
    bottom: np.ndarray  # (K,)
    panels: list[Panel]
    rows: int
    clamped: np.ndarray
    fabric: np.ndarray
    envelope: np.ndarray
    meta: dict = field(default_factory=dict)
    flag: np.ndarray | None = None  # (Z, K) True where the ring runs along a cut plane (not cloth)

    def grid_flags(self) -> np.ndarray:
        k = self.P.shape[1]
        out = np.zeros((self.rows + 1, k), bool)
        if self.flag is None:
            return out
        for m in range(self.rows + 1):
            for j in range(k):
                s = self.top[j] + (self.bottom[j] - self.top[j]) * (m / self.rows)
                out[m, j] = self.flag[int(np.clip(round(s), 0, len(self.levels) - 1)), j]
        return out

    def column_points(self, j: int, m: int) -> np.ndarray:
        s = self.top[j] + (self.bottom[j] - self.top[j]) * (m / self.rows)
        i0 = int(np.clip(np.floor(s), 0, len(self.levels) - 2))
        f = s - i0
        return (1 - f) * self.P[i0, j] + f * self.P[i0 + 1, j]

    def grid(self) -> np.ndarray:
        k = self.P.shape[1]
        return np.array([[self.column_points(j, m) for j in range(k)] for m in range(self.rows + 1)])


def level_index(levels: np.ndarray, value: np.ndarray | float) -> np.ndarray | float:
    """Continuous station index of a level; `levels` may be increasing or decreasing."""
    return np.interp(value, levels, np.arange(len(levels))) if levels[0] < levels[-1] else np.interp(value, levels[::-1], np.arange(len(levels))[::-1])
