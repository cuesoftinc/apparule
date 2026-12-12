"""A small z-buffer rasteriser for an affine (weak perspective) camera: triangle id, barycentrics and depth per pixel. numpy only."""

from __future__ import annotations

import numpy as np


class Camera:
    """pixel = P @ [x, y, z, 1] with P 2x4; depth = dvec . [x, y, z, 1] (larger is nearer to the camera)."""

    def __init__(self, P: np.ndarray, dvec: np.ndarray, size: tuple[int, int]) -> None:
        self.P = np.asarray(P, dtype=np.float64)
        self.dvec = np.asarray(dvec, dtype=np.float64)
        self.size = size  # (width, height)

    def project(self, pts: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        h = np.concatenate([pts, np.ones((len(pts), 1))], axis=1)
        return h @ self.P.T, h @ self.dvec

    @staticmethod
    def orthographic(yaw_deg: float, centre: np.ndarray, scale: float, size: tuple[int, int], image_centre: tuple[float, float] | None = None) -> Camera:
        """Look at `centre` from yaw (0 = from +Z; positive turns the camera towards +X); `scale` is pixels per metre; y up."""
        yaw = np.radians(yaw_deg)
        right = np.array([np.cos(yaw), 0.0, -np.sin(yaw)])
        up = np.array([0.0, 1.0, 0.0])
        toward = np.array([np.sin(yaw), 0.0, np.cos(yaw)])
        cx, cy = image_centre if image_centre is not None else (size[0] / 2, size[1] / 2)
        P = np.zeros((2, 4))
        P[0, :3] = right * scale
        P[1, :3] = -up * scale
        P[0, 3] = cx - scale * right @ centre
        P[1, 3] = cy + scale * up @ centre
        d = np.zeros(4)
        d[:3] = toward
        d[3] = -toward @ centre
        return Camera(P, d, size)


def rasterise(cam: Camera, vertices: np.ndarray, faces: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Returns (tri_id (H, W) int64 with -1 for empty, bary (H, W, 3), depth (H, W))."""
    w, h = cam.size
    xy, z = cam.project(vertices)
    tid = np.full((h, w), -1, dtype=np.int64)
    bary = np.zeros((h, w, 3))
    depth = np.full((h, w), -np.inf)
    tri_xy = xy[faces]
    tri_z = z[faces]
    lo = np.floor(tri_xy.min(axis=1)).astype(int)
    hi = np.ceil(tri_xy.max(axis=1)).astype(int)
    for i in range(len(faces)):
        x0, y0 = max(lo[i, 0], 0), max(lo[i, 1], 0)
        x1, y1 = min(hi[i, 0], w - 1), min(hi[i, 1], h - 1)
        if x1 < x0 or y1 < y0:
            continue
        a, b, c = tri_xy[i]
        det = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(det) < 1e-12:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        l0 = ((b[1] - c[1]) * (gx - c[0]) + (c[0] - b[0]) * (gy - c[1])) / det
        l1 = ((c[1] - a[1]) * (gx - c[0]) + (a[0] - c[0]) * (gy - c[1])) / det
        l2 = 1.0 - l0 - l1
        inside = (l0 >= -1e-9) & (l1 >= -1e-9) & (l2 >= -1e-9)
        if not inside.any():
            continue
        d = l0 * tri_z[i, 0] + l1 * tri_z[i, 1] + l2 * tri_z[i, 2]
        sub = depth[y0 : y1 + 1, x0 : x1 + 1]
        win = inside & (d > sub)
        if not win.any():
            continue
        sub[win] = d[win]
        tid[y0 : y1 + 1, x0 : x1 + 1][win] = i
        bs = bary[y0 : y1 + 1, x0 : x1 + 1]
        bs[win] = np.stack([l0[win], l1[win], l2[win]], axis=1)
    return tid, bary, depth
