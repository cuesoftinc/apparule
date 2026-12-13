"""The head's own UV layout: a cylinder around the vertical axis through the head, so the face, ears and neck all get an even share of a wide 2:1 texture.

The body's UV chart folds the head into a small odd-shaped island; a character's head needs far more texels across the face, and its photos project
straight onto a cylinder. The seam runs
down the back of the head (under hair); triangles that cross it carry u beyond 1 and the head's textures repeat, so nothing breaks there.
"""

from __future__ import annotations

import numpy as np

from .body import BodyGeometry

AXIS_Z = -0.45  # axis position behind the eye line, in head units (eyes to crown)
V_RANGE = (-1.75, 1.02)  # head-frame y (eyes = 0, crown = 1) mapped to v in [0, 1]
ASPECT = 2  # width : height of the atlas


def corner_uv(vertices: np.ndarray, faces: np.ndarray, origin: np.ndarray, unit: float) -> np.ndarray:
    """(n, 3, 2) cylinder UV of each corner of the given faces (vertex ids); v up, u continuous across the seam by adding whole turns."""
    local = (vertices - origin) / unit
    ang = np.arctan2(local[:, 0], local[:, 2] - AXIS_Z)
    u = ang / (2 * np.pi) + 0.5
    v = (local[:, 1] - V_RANGE[0]) / (V_RANGE[1] - V_RANGE[0])
    f = faces
    uc = u[f]
    shift = np.round(uc[:, :1] - uc)  # bring every corner within half a turn of the first
    uc = uc + shift
    out = np.stack([uc, v[f]], axis=-1)
    if out[..., 1].min() < 0.0:
        raise ValueError("the head's texture does not reach this low: widen V_RANGE")  # a wrapped v would paint the crown's colours on the neck
    return out


def head_corner_uv(geom: BodyGeometry, origin: np.ndarray, unit: float) -> tuple[np.ndarray, np.ndarray]:
    face_ids = np.nonzero(geom.head_face & (geom.part == 0))[0]
    return face_ids, corner_uv(geom.vertices, geom.faces[face_ids], origin, unit)


def bake_head(geom: BodyGeometry, face_ids: np.ndarray, uv: np.ndarray, width: int, height: int) -> dict[str, np.ndarray]:
    """Per texel: position, normal, the body-chart UV (for the procedural maps) and a coverage mask, over the head faces. Rasterised and interpolated on the GPU."""
    import torch

    from .body import vertex_normals
    from .tools.gpuraster import rasterise, require_gpu

    dev = require_gpu("head UV bake")
    n = len(uv)
    tid_all = np.full((height, width), -1, dtype=np.int64)
    bary_all = np.zeros((height, width, 3), dtype=np.float32)
    faces_c = np.arange(n * 3).reshape(n, 3)
    zc = np.repeat(np.arange(n, dtype=np.float32), 3)  # later triangles win, as in a painter's pass
    for turn in (0, 1, -1):
        flat = uv.reshape(-1, 2)
        xy = np.stack([(flat[:, 0] - turn) * width, (1.0 - flat[:, 1]) * height], axis=1)
        tid, bary, _ = rasterise(xy, zc, faces_c, (width, height), stage=f"head UV bake (turn {turn})")
        take = (tid >= 0) & (tid_all < 0)
        tid_all[take] = tid[take]
        bary_all[take] = bary[take]
    covered = tid_all >= 0
    faces = geom.faces[face_ids]
    normals = vertex_normals(geom.vertices, geom.faces[geom.part != 1])
    t = torch.tensor(np.where(covered, tid_all, 0), device=dev)
    w = torch.tensor(bary_all, device=dev)
    mask = torch.tensor(covered, device=dev)[..., None]

    def mix(table: np.ndarray, per_face_idx: np.ndarray) -> np.ndarray:
        corner = torch.tensor(table[per_face_idx], dtype=torch.float32, device=dev)[t]  # (H, W, 3, C)
        return (torch.einsum("hwk,hwkc->hwc", w, corner) * mask).cpu().numpy()

    out = {"position": mix(geom.vertices, faces), "body_uv": mix(geom.uv, geom.face_uv_index[face_ids])}
    nrm = mix(normals, faces)
    out["normal"] = (nrm / np.maximum(np.linalg.norm(nrm, axis=-1, keepdims=True), 1e-9)).astype(np.float32)
    out["covered"] = covered
    return out


def split_corners(faces: np.ndarray, uv: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Unique (vertex, uv) pairs of a face list: (source vertex ids, uv of each, triangles over the unique list)."""
    key = np.concatenate([faces.reshape(-1, 1).astype(np.float64), uv.reshape(-1, 2)], axis=1)
    unique, inverse = np.unique(np.round(key, 7), axis=0, return_inverse=True)
    return unique[:, 0].astype(np.int64), unique[:, 1:], inverse.reshape(-1, 3)
