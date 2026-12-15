"""Evaluate an Anny body and return metric, Y-up, floor-aligned geometry in the glTF frame.

Frames: Anny's world frame is metres, Z up, the body facing -Y, the body's left on +X.
glTF is Y up with the body facing +Z and its left on +X: (x, y, z) -> (x, z, -y).
MakeHuman's native frame (which the hair and eyebrow proxies are fitted in) is that glTF
frame in decimetres. The floor is moved to Y = 0 here.
"""

from __future__ import annotations

import threading
from dataclasses import dataclass, replace
from functools import lru_cache
from typing import Any

import numpy as np

from .params import BodyParams

# Vertex index ranges of the MakeHuman base mesh (19158 vertices) that Anny keeps in its full topology.
EYE_RANGE = (14598, 14741)
TONGUE_RANGE = (13380, 13605)
HEAD_BONE = "head"

_lock = threading.Lock()


@dataclass
class BodyGeometry:
    params: BodyParams
    vertices: np.ndarray  # (N, 3) glTF frame, metres, floor at y = 0
    faces: np.ndarray  # (F, 3) indices into vertices
    face_uv_index: np.ndarray  # (F, 3) indices into uv
    uv: np.ndarray  # (U, 2) OBJ convention, v up
    base_index: np.ndarray  # (N,) index of each vertex in the 19158-vertex base mesh
    part: np.ndarray  # (F,) 0 body, 1 eye, 2 tongue
    full_vertices_native: np.ndarray  # (19158, 3) MakeHuman native frame, decimetres, floor-shifted
    bone_heads: dict[str, np.ndarray]  # glTF frame, metres
    height_cm: float
    anthropometry: dict[str, float]
    floor_shift: float
    head_face: np.ndarray | None = None  # (F,) bool, the head chart faces of a refined body (see refine.py)
    character: str | None = None


def _models():
    import anny
    import torch

    # extrapolate: Anny clamps every phenotype to [0, 1] unless told otherwise, so a weight past 1 (a heavy build, see BodyParams.validate)
    # would export as weight 1; the fit (benchmark.synth.anny_body) extrapolates, so the exported body must too.
    kw = {"phenotypes": "all", "local_changes": "default", "facial_actions": "all", "extrapolate_phenotypes": True}
    body = anny.Anny(topology="anny", **kw).to(dtype=torch.float32)
    full = anny.Anny(topology="anny-full", **kw).to(dtype=torch.float32)
    return anny, torch, body, full


@lru_cache(maxsize=1)
def _cached_models():
    return _models()


def _to_gltf(v: np.ndarray) -> np.ndarray:
    return np.stack([v[..., 0], v[..., 2], -v[..., 1]], axis=-1)


@lru_cache(maxsize=1)
def _base_index_map() -> np.ndarray:
    _, torch, body, full = _cached_models()
    a = body.template_vertices.detach().numpy().astype(np.float64)
    b = full.template_vertices.detach().numpy().astype(np.float64)
    table = {tuple(r): i for i, r in enumerate(np.round(b, 5))}
    return np.array([table[tuple(r)] for r in np.round(a, 5)], dtype=np.int64)


def _phenotype_kwargs(params: BodyParams, height: float) -> dict[str, float]:
    kw = params.phenotype()
    kw["height"] = height
    kw["firmness"] = 0.5
    return kw


def _look_kwargs(params: BodyParams) -> dict[str, dict[str, float]]:
    """Per-person face: Anny local changes (nose, lips, eyes, jaw, cheeks, ears; each in [-1, 1]) and facial actions (a relaxed expression; each in [0, 1])."""
    return {"local_changes_kwargs": dict(params.face), "facial_actions": dict(params.expression)}


def _stature(model, torch, pose, kw, look) -> float:
    with torch.no_grad():
        out = model(pose_parameters=pose, phenotype_kwargs=kw, **look)
    z = out["rest_vertices"][0, :, 2]
    return float(z.max() - z.min())


def solve_height_param(params: BodyParams, target_cm: float, tolerance_cm: float = 0.2) -> float:
    """Bisect Anny's height phenotype so the stature matches target_cm."""
    with _lock:
        _, torch, body, _ = _cached_models()
        pose = torch.eye(4)[None, None].repeat(1, body.bone_count, 1, 1)
        lo, hi = 0.0, 1.0
        look = _look_kwargs(params)
        f_lo = _stature(body, torch, pose, _phenotype_kwargs(params, lo), look) * 100
        f_hi = _stature(body, torch, pose, _phenotype_kwargs(params, hi), look) * 100
        if not f_lo - 0.5 <= target_cm <= f_hi + 0.5:
            raise ValueError(f"height {target_cm} cm is outside this body's range {f_lo:.0f} to {f_hi:.0f} cm")
        mid = 0.5
        for _ in range(30):
            mid = (lo + hi) / 2
            value = _stature(body, torch, pose, _phenotype_kwargs(params, mid), look) * 100
            if abs(value - target_cm) <= tolerance_cm:
                break
            if value < target_cm:
                lo = mid
            else:
                hi = mid
        return mid


def face_parts(faces: np.ndarray) -> np.ndarray:
    """0 body, 1 eye, 2 tongue for each face of the Anny mesh (any pose or phenotype: the topology is the same)."""
    base_of_face = _base_index_map()[faces]
    part = np.zeros(len(faces), dtype=np.int8)
    part[((base_of_face >= EYE_RANGE[0]) & (base_of_face <= EYE_RANGE[1])).all(axis=1)] = 1
    part[((base_of_face >= TONGUE_RANGE[0]) & (base_of_face <= TONGUE_RANGE[1])).all(axis=1)] = 2
    return part


def build_geometry(params: BodyParams, height_cm: float | None = None) -> BodyGeometry:
    params.validate()
    height_param = params.height
    if height_cm is not None:
        height_param = solve_height_param(params, height_cm)
    with _lock:
        anny, torch, body, full = _cached_models()
        pose = torch.eye(4)[None, None].repeat(1, body.bone_count, 1, 1)
        kw = _phenotype_kwargs(params, height_param)
        with torch.no_grad():
            look = _look_kwargs(params)
            out = body(pose_parameters=pose, phenotype_kwargs=kw, **look)
            out_full = full(pose_parameters=pose, phenotype_kwargs=kw, **look)
            meter = anny.Anthropometry(body)
            anthro = meter(out["rest_vertices"])
        # rest_vertices and rest_bone_heads share one frame; the identity-pose output only moves the root to the origin.
        verts = out["rest_vertices"][0].numpy().astype(np.float64)
        full_verts = out_full["rest_vertices"][0].numpy().astype(np.float64)
        heads = out["rest_bone_heads"][0].numpy().astype(np.float64)
        labels = list(body.bone_labels)
        faces = body.faces.numpy().astype(np.int64)
        face_uv = body.face_texture_coordinate_indices.numpy().astype(np.int64)
        uv = body.texture_coordinates.numpy().astype(np.float64)
        anthropometry = {k: float(v[0]) for k, v in anthro.items() if hasattr(v, "shape") and v.numel() == 1}
    base_index = _base_index_map()
    gl = _to_gltf(verts)
    shift = float(gl[:, 1].min())
    gl[:, 1] -= shift
    native_full = _to_gltf(full_verts) * 10.0
    native_full[:, 1] -= shift * 10.0
    bone_heads = {name: _to_gltf(heads[i]) - np.array([0.0, shift, 0.0]) for i, name in enumerate(labels)}
    part = face_parts(faces)
    return BodyGeometry(
        params=params,
        vertices=gl,
        faces=faces,
        face_uv_index=face_uv,
        uv=uv,
        base_index=base_index,
        part=part,
        full_vertices_native=native_full,
        bone_heads=bone_heads,
        height_cm=float(gl[:, 1].max() * 100),
        anthropometry=anthropometry,
        floor_shift=shift,
    )


def conform_to(geom: BodyGeometry, vertices: np.ndarray) -> BodyGeometry:
    """The same body on other vertices of its mesh (glTF frame, metres, floor at y = 0): a body of another pose or build that shares Anny's topology.

    The eyes, tongue and the other vertices of the full mesh that the body mesh leaves out, and the bones, move with the body vertices nearest them, so the head's
    eyes, brows and lashes and the hair the head grows still sit on the skin. Try On drapes its garment on the body of the fit and writes that same body here."""
    from scipy.spatial import cKDTree

    if vertices.shape != geom.vertices.shape:
        raise ValueError(f"a body of {len(geom.vertices)} vertices cannot take {len(vertices)}")
    moved = vertices - geom.vertices
    full = geom.full_vertices_native / 10.0
    shift = np.zeros_like(full)
    shift[geom.base_index] = moved
    kept = np.zeros(len(full), dtype=bool)
    kept[geom.base_index] = True
    _, nearest = cKDTree(full[kept]).query(full[~kept])
    shift[~kept] = shift[kept][nearest]
    tree = cKDTree(geom.vertices)
    bones = {name: head + moved[tree.query(head)[1]] for name, head in geom.bone_heads.items()}
    return replace(geom, vertices=vertices, full_vertices_native=(full + shift) * 10.0, bone_heads=bones, height_cm=float(vertices[:, 1].max() * 100))


def vertex_normals(vertices: np.ndarray, faces: np.ndarray) -> np.ndarray:
    tri = vertices[faces]
    fn = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    normals = np.zeros_like(vertices)
    for k in range(3):
        np.add.at(normals, faces[:, k], fn)
    length = np.linalg.norm(normals, axis=1, keepdims=True)
    return normals / np.maximum(length, 1e-12)


def split_uv_vertices(vertices: np.ndarray, faces: np.ndarray, face_uv: np.ndarray, uv: np.ndarray, extra: dict[str, np.ndarray] | None = None) -> dict[str, Any]:
    """Duplicate vertices along UV seams so each output vertex has one UV; return new arrays and the source index."""
    pairs = faces.astype(np.int64) * (len(uv) + 1) + face_uv.astype(np.int64)
    unique, inverse = np.unique(pairs.reshape(-1), return_inverse=True)
    src = unique // (len(uv) + 1)
    uv_idx = unique % (len(uv) + 1)
    result = {
        "source": src,
        "positions": vertices[src],
        "uv": uv[uv_idx],
        "faces": inverse.reshape(-1, 3),
    }
    for key, array in (extra or {}).items():
        result[key] = array[src]
    return result


def compute_tangents(positions: np.ndarray, normals: np.ndarray, uv: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """Per-vertex tangents (xyz, w = handedness) from UV derivatives; uv is OBJ convention (v up), which is the normal map's +Y."""
    p = positions[faces]
    t = uv[faces]
    e1, e2 = p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    d1, d2 = t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    det = np.where(np.abs(det) < 1e-14, 1e-14, det)
    r = 1.0 / det
    tan = (e1 * d2[:, 1:2] - e2 * d1[:, 1:2]) * r[:, None]
    bit = (e2 * d1[:, 0:1] - e1 * d2[:, 0:1]) * r[:, None]
    tan_acc = np.zeros_like(positions)
    bit_acc = np.zeros_like(positions)
    for k in range(3):
        np.add.at(tan_acc, faces[:, k], tan)
        np.add.at(bit_acc, faces[:, k], bit)
    tan_acc = tan_acc - normals * np.sum(normals * tan_acc, axis=1, keepdims=True)
    tan_acc /= np.maximum(np.linalg.norm(tan_acc, axis=1, keepdims=True), 1e-12)
    w = np.where(np.sum(np.cross(normals, tan_acc) * bit_acc, axis=1) < 0, -1.0, 1.0)
    return np.concatenate([tan_acc, w[:, None]], axis=1)
