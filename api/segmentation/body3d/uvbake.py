"""Bake per-vertex attributes into UV space (nearest-pixel triangle ids, then barycentric interpolation)."""

from __future__ import annotations

import cv2
import numpy as np
from scipy import ndimage


def triangle_id_map(uv: np.ndarray, faces: np.ndarray, size: int) -> np.ndarray:
    """(size, size) int32 image holding the face index covering each texel, -1 where empty. uv is OBJ convention (v up)."""
    px = np.empty((len(faces), 3, 2), dtype=np.float64)
    px[..., 0] = uv[faces][..., 0] * size
    px[..., 1] = (1.0 - uv[faces][..., 1]) * size
    ids = np.zeros((size, size, 3), dtype=np.uint8)
    shift = 4
    pts = np.round(px * (1 << shift)).astype(np.int32)
    for i in range(len(faces)):
        value = i + 1
        color = (value & 255, (value >> 8) & 255, (value >> 16) & 255)
        cv2.fillConvexPoly(ids, pts[i], color, lineType=cv2.LINE_8, shift=shift)
    packed = ids[..., 0].astype(np.int32) | (ids[..., 1].astype(np.int32) << 8) | (ids[..., 2].astype(np.int32) << 16)
    return packed - 1


def bake_attributes(uv: np.ndarray, faces: np.ndarray, attributes: np.ndarray, size: int, ids: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """Interpolate per-vertex `attributes` (N, C) over the faces into a (size, size, C) map and a coverage mask."""
    if ids is None:
        ids = triangle_id_map(uv, faces, size)
    covered = ids >= 0
    ys, xs = np.nonzero(covered)
    tri = ids[ys, xs]
    p = np.stack([(xs + 0.5) / size, 1.0 - (ys + 0.5) / size], axis=1)
    a, b, c = (uv[faces[tri, k]] for k in range(3))
    v0, v1, v2 = b - a, c - a, p - a
    d00 = np.einsum("ij,ij->i", v0, v0)
    d01 = np.einsum("ij,ij->i", v0, v1)
    d11 = np.einsum("ij,ij->i", v1, v1)
    d20 = np.einsum("ij,ij->i", v2, v0)
    d21 = np.einsum("ij,ij->i", v2, v1)
    denom = d00 * d11 - d01 * d01
    denom = np.where(np.abs(denom) < 1e-18, 1e-18, denom)
    wb = (d11 * d20 - d01 * d21) / denom
    wc = (d00 * d21 - d01 * d20) / denom
    wa = 1.0 - wb - wc
    wa, wb, wc = (np.clip(w, -0.5, 1.5) for w in (wa, wb, wc))
    channels = attributes.shape[1]
    out = np.zeros((size, size, channels), dtype=np.float32)
    values = (
        attributes[faces[tri, 0]] * wa[:, None] + attributes[faces[tri, 1]] * wb[:, None] + attributes[faces[tri, 2]] * wc[:, None]
    )
    out[ys, xs] = values
    return out, covered


def dilate(image: np.ndarray, covered: np.ndarray) -> np.ndarray:
    """Fill texels outside the UV islands with the nearest covered texel so mip-mapping and filtering do not bleed."""
    _, (iy, ix) = ndimage.distance_transform_edt(~covered, return_indices=True)
    return image[iy, ix]
