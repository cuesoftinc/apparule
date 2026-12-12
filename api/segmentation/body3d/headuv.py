"""The head's own UV layout: a cylinder around the vertical axis through the head, so the face, ears and neck all get an even share of a wide 2:1 texture.

The body's UV chart folds the head into a small odd-shaped island; a character's head needs far more texels across the face, and its photos project
straight onto a cylinder. The seam runs
down the back of the head (under hair); triangles that cross it carry u beyond 1 and the head's textures repeat, so nothing breaks there.
"""

from __future__ import annotations

import numpy as np

from .body import BodyGeometry
from .uvbake import triangle_id_map

AXIS_Z = -0.45  # axis position behind the eye line, in head units (eyes to crown)
V_RANGE = (-1.3, 1.02)  # head-frame y (eyes = 0, crown = 1) mapped to v in [0, 1]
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
    return out


def head_corner_uv(geom: BodyGeometry, origin: np.ndarray, unit: float) -> tuple[np.ndarray, np.ndarray]:
    face_ids = np.nonzero(geom.head_face & (geom.part == 0))[0]
    return face_ids, corner_uv(geom.vertices, geom.faces[face_ids], origin, unit)


def _ids(uv: np.ndarray, width: int, height: int) -> tuple[np.ndarray, np.ndarray]:
    """Triangle id and turn per texel for (n, 3, 2) corner UVs on a width x height atlas.

    Each triangle is drawn at u, u - 1 and u + 1 so the ones across the seam land on both sides."""
    n = len(uv)
    ids = np.full((height, width), -1, dtype=np.int64)
    turns = np.zeros((height, width), dtype=np.int8)
    faces = np.arange(n * 3).reshape(n, 3)
    for turn in (0, 1, -1):
        flat = uv.reshape(-1, 2).copy()
        flat[:, 0] -= turn
        flat[:, 1] *= height / width  # the canvas is square, of side `width`: v spans height / width of it
        canvas = triangle_id_map(flat, faces, width)[width - height :]
        take = (canvas >= 0) & (ids < 0)
        ids[take] = canvas[take]
        turns[take] = turn
    return ids, turns


def bake_head(geom: BodyGeometry, face_ids: np.ndarray, uv: np.ndarray, width: int, height: int) -> dict[str, np.ndarray]:
    """Per texel: position, normal, the body-chart UV (for the procedural maps) and a coverage mask, over the head faces."""
    from .body import vertex_normals

    ids, turns = _ids(uv, width, height)
    covered = ids >= 0
    ys, xs = np.nonzero(covered)
    tri = ids[ys, xs]
    p = np.stack([(xs + 0.5) / width + turns[ys, xs], 1.0 - (ys + 0.5) / height], axis=1)
    a, b, c = uv[tri, 0], uv[tri, 1], uv[tri, 2]
    v0, v1, v2 = b - a, c - a, p - a
    d00, d01, d11 = np.einsum("ij,ij->i", v0, v0), np.einsum("ij,ij->i", v0, v1), np.einsum("ij,ij->i", v1, v1)
    d20, d21 = np.einsum("ij,ij->i", v2, v0), np.einsum("ij,ij->i", v2, v1)
    den = d00 * d11 - d01 * d01
    den = np.where(np.abs(den) < 1e-18, 1e-18, den)
    wb = (d11 * d20 - d01 * d21) / den
    wc = (d00 * d21 - d01 * d20) / den
    w = np.clip(np.stack([1.0 - wb - wc, wb, wc], axis=1), -0.2, 1.2)
    faces = geom.faces[face_ids]
    normals = vertex_normals(geom.vertices, geom.faces[geom.part != 1])
    out = {k: np.zeros((height, width, n), dtype=np.float32) for k, n in (("position", 3), ("normal", 3), ("body_uv", 2))}
    out["position"][ys, xs] = np.einsum("ij,ijk->ik", w, geom.vertices[faces[tri]])
    nrm = np.einsum("ij,ijk->ik", w, normals[faces[tri]])
    out["normal"][ys, xs] = nrm / np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
    out["body_uv"][ys, xs] = np.einsum("ij,ijk->ik", w, geom.uv[geom.face_uv_index[face_ids]][tri])
    out["covered"] = covered
    return out


def split_corners(faces: np.ndarray, uv: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Unique (vertex, uv) pairs of a face list: (source vertex ids, uv of each, triangles over the unique list)."""
    key = np.concatenate([faces.reshape(-1, 1).astype(np.float64), uv.reshape(-1, 2)], axis=1)
    unique, inverse = np.unique(np.round(key, 7), axis=0, return_inverse=True)
    return unique[:, 0].astype(np.int64), unique[:, 1:], inverse.reshape(-1, 3)
