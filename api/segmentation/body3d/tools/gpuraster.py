"""A z-buffer rasteriser on the Apple GPU (torch, mps): triangle id, barycentrics and depth per pixel for an affine camera. It refuses to run without the GPU.

Triangles are drawn in size buckets: every triangle of a bucket gets a dense grid of pixel centres covering its bounding box, the depth buffer is the scatter-max of the
covered fragments, and a second pass writes the id and barycentrics of the fragments that won.
"""

from __future__ import annotations

import numpy as np
import torch

DEVICE = torch.device("mps") if torch.backends.mps.is_available() else None


def require_gpu(stage: str) -> torch.device:
    if DEVICE is None:
        raise SystemExit(f"{stage}: the GPU (torch mps) is required and there is no CPU fallback")
    print(f"[device] {stage}: {DEVICE} (Apple M3 Pro GPU)", flush=True)
    return DEVICE


def _fragments(tri_xy: torch.Tensor, lo: torch.Tensor, k: int, width: int, height: int):
    """Pixel centres of every triangle's k x k window with barycentrics and an inside mask: (px, py, l0, l1, l2, inside), each (C, k, k)."""
    ar = torch.arange(k, device=tri_xy.device, dtype=torch.float32)
    px = lo[:, 0, None, None] + ar[None, None, :]
    py = lo[:, 1, None, None] + ar[None, :, None]
    gx, gy = px + 0.5, py + 0.5
    a, b, c = tri_xy[:, 0], tri_xy[:, 1], tri_xy[:, 2]

    def col(t: torch.Tensor, i: int) -> torch.Tensor:
        return t[:, i, None, None]

    det = (col(b, 1) - col(c, 1)) * (col(a, 0) - col(c, 0)) + (col(c, 0) - col(b, 0)) * (col(a, 1) - col(c, 1))
    det = torch.where(det.abs() < 1e-12, torch.full_like(det, 1e-12), det)
    l0 = ((col(b, 1) - col(c, 1)) * (gx - col(c, 0)) + (col(c, 0) - col(b, 0)) * (gy - col(c, 1))) / det
    l1 = ((col(c, 1) - col(a, 1)) * (gx - col(c, 0)) + (col(a, 0) - col(c, 0)) * (gy - col(c, 1))) / det
    l2 = 1.0 - l0 - l1
    eps = -1e-6
    inside = (l0 >= eps) & (l1 >= eps) & (l2 >= eps) & (px >= 0) & (px < width) & (py >= 0) & (py < height)
    return px, py, l0, l1, l2, inside


def rasterise(xy: np.ndarray, z: np.ndarray, faces: np.ndarray, size: tuple[int, int], stage: str = "rasterise") -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """xy (N, 2) pixels, z (N,) depth (larger is nearer), faces (F, 3). Returns (tri_id (H, W) int64, bary (H, W, 3), depth (H, W)); empty pixels have id -1."""
    dev = require_gpu(stage)
    width, height = size
    xy_t = torch.tensor(xy, dtype=torch.float32, device=dev)
    z_t = torch.tensor(z, dtype=torch.float32, device=dev)
    f_t = torch.tensor(faces, dtype=torch.long, device=dev)
    tri_xy, tri_z = xy_t[f_t], z_t[f_t]
    lo = torch.floor(tri_xy.min(dim=1).values).clamp(min=-1)
    hi = torch.ceil(tri_xy.max(dim=1).values)
    extent = (hi - lo).max(dim=1).values + 1
    keep = (hi[:, 0] >= 0) & (hi[:, 1] >= 0) & (lo[:, 0] < width) & (lo[:, 1] < height)
    ids_all = torch.nonzero(keep).flatten()
    npix = width * height
    depth = torch.full((npix,), -1e30, device=dev)
    tid = torch.full((npix,), -1, dtype=torch.long, device=dev)
    bary = torch.zeros((npix, 3), device=dev)
    buckets = [(8, 400000), (16, 100000), (32, 25000), (64, 6000), (128, 1500), (256, 300), (1 << 20, 4)]
    lower = 0
    plan = []
    for cap, chunk in buckets:
        sel = ids_all[(extent[ids_all] > lower) & (extent[ids_all] <= cap)]
        lower = cap
        if len(sel):
            k = int(extent[sel].max().item())
            plan.append((sel, k, max(1, min(chunk, 40_000_000 // (k * k)))))
    for pass_no in (0, 1):
        for sel, k, chunk in plan:
            for s in range(0, len(sel), chunk):
                t = sel[s : s + chunk]
                px, py, l0, l1, l2, inside = _fragments(tri_xy[t], lo[t], k, width, height)
                d = l0 * tri_z[t, 0, None, None] + l1 * tri_z[t, 1, None, None] + l2 * tri_z[t, 2, None, None]
                flat = (py.long() * width + px.long()).clamp(0, npix - 1)
                m = inside
                if pass_no == 0:
                    depth.scatter_reduce_(0, flat[m], d[m], reduce="amax", include_self=True)
                else:
                    win = m & (d >= depth[flat] - 1e-5 * (1.0 + depth[flat].abs()))
                    idx = flat[win]
                    tid[idx] = t[:, None, None].expand_as(flat)[win]
                    bary[idx] = torch.stack([l0[win], l1[win], l2[win]], dim=1)
    return (
        tid.reshape(height, width).cpu().numpy(),
        bary.reshape(height, width, 3).cpu().numpy(),
        depth.reshape(height, width).cpu().numpy(),
    )
