"""Plane sections, convex rings and perimeters. All lengths in cm."""

from __future__ import annotations

import numpy as np
from scipy.spatial import ConvexHull

RING_COLUMNS = 144


def plane_section(vertices: np.ndarray, faces: np.ndarray, face_ok: np.ndarray, origin: np.ndarray, axis: np.ndarray) -> np.ndarray:
    """Points where the plane through `origin` with normal `axis` cuts the triangles flagged `face_ok`."""
    d = (vertices - origin) @ axis
    fd = d[faces]
    fv = vertices[faces]
    cut = face_ok & (fd.min(1) < 0.0) & (fd.max(1) >= 0.0)
    fd, fv = fd[cut], fv[cut]
    pts = []
    for i, j in ((0, 1), (1, 2), (2, 0)):
        di, dj = fd[:, i], fd[:, j]
        m = ((di < 0.0) & (dj >= 0.0)) | ((dj < 0.0) & (di >= 0.0))
        t = di[m] / (di[m] - dj[m])
        pts.append(fv[m, i] + t[:, None] * (fv[m, j] - fv[m, i]))
    return np.concatenate(pts) if pts else np.zeros((0, 3))


def polygon_perimeter(poly: np.ndarray) -> float:
    return float(np.linalg.norm(np.roll(poly, -1, axis=0) - poly, axis=1).sum())


def convex_hull_polygon(pts2: np.ndarray) -> np.ndarray:
    """Counter-clockwise hull vertices of an (n, 2) point set."""
    return pts2[ConvexHull(pts2).vertices]


def hull_perimeter(pts2: np.ndarray) -> float:
    """Tape-measure girth of a point cloud: the perimeter of its convex hull."""
    if len(pts2) < 3:
        return 0.0
    return polygon_perimeter(convex_hull_polygon(pts2))


def polygon_centroid(poly: np.ndarray) -> np.ndarray:
    x, y = poly[:, 0], poly[:, 1]
    x1, y1 = np.roll(x, -1), np.roll(y, -1)
    cr = x * y1 - x1 * y
    a = cr.sum() / 2.0
    if abs(a) < 1e-9:
        return poly.mean(0)
    return np.array([((x + x1) * cr).sum(), ((y + y1) * cr).sum()]) / (6.0 * a)


def phis(k: int = RING_COLUMNS) -> np.ndarray:
    return np.arange(k) * (2.0 * np.pi / k)


def hull_radial(pts2: np.ndarray, k: int = RING_COLUMNS) -> tuple[np.ndarray, np.ndarray, float]:
    """Radial function r(phi) of the convex hull of `pts2` about its centroid.

    Returns (centre, r of shape (k,), exact hull perimeter). phi=0 points along +x of the
    in-plane frame and grows towards +y.
    """
    poly = convex_hull_polygon(pts2)
    c = polygon_centroid(poly)
    nxt = np.roll(poly, -1, axis=0)
    edge = nxt - poly
    nrm = np.stack([edge[:, 1], -edge[:, 0]], axis=1)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
    off = ((poly - c) * nrm).sum(1)  # distance from centre to each edge line (>0 inside)
    ph = phis(k)
    dirs = np.stack([np.cos(ph), np.sin(ph)], axis=1)
    den = dirs @ nrm.T
    with np.errstate(divide="ignore", invalid="ignore"):
        r = np.where(den > 1e-9, off[None, :] / den, np.inf)
    return c, r.min(axis=1), polygon_perimeter(poly)


def ring_perimeter(r: np.ndarray) -> float:
    k = len(r)
    ph = phis(k)
    p = np.stack([r * np.cos(ph), r * np.sin(ph)], axis=1)
    return polygon_perimeter(p)


def ring_points(centre: np.ndarray, r: np.ndarray) -> np.ndarray:
    ph = phis(len(r))
    return centre + np.stack([r * np.cos(ph), r * np.sin(ph)], axis=1)


def smooth_along(a: np.ndarray, sigma: float, axis: int = 0) -> np.ndarray:
    from scipy.ndimage import gaussian_filter1d

    return gaussian_filter1d(a, sigma, axis=axis, mode="nearest")
