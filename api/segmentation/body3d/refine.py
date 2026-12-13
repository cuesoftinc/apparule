"""Subdivide the head region of an Anny body one level, conformally, so the sculpted face has enough triangles for the nose, lips and eyelids."""

from __future__ import annotations

from functools import lru_cache

import numpy as np

from .body import BodyGeometry

HEAD_LABELS = ("head", "mouth_cavity", "eye_cavity.L", "eye_cavity.R", "tongue")


def head_face_mask(geom: BodyGeometry, labels: tuple[str, ...] = HEAD_LABELS) -> np.ndarray:
    """Faces whose UV centroid falls on one of the body-part segmentation's labels (default: the head chart with the mouth and eye cavities)."""
    from .textures import _load_segmentation

    size = 1024
    seg = _load_segmentation(size)
    mask = np.zeros((size, size), dtype=bool)
    for label in labels:
        mask |= seg[label]
    centre = geom.uv[geom.face_uv_index].mean(axis=1)
    px = np.clip((centre[:, 0] * size).astype(int), 0, size - 1)
    py = np.clip(((1.0 - centre[:, 1]) * size).astype(int), 0, size - 1)
    return mask[py, px] & (geom.part != 1)


def refine_head(geom: BodyGeometry, levels: int = 2) -> BodyGeometry:
    """One level over the whole head region, a second over the face only (front of the head, brow to chin), where the nose, lips and lids need the triangles."""
    out = _refine_once(geom, None)
    for level in range(levels - 1):
        out = _refine_once(out, _canonical_face_region() if level == 0 else face_region(out))
    out.head_face = out.head_face | _stray_face_faces(out)
    return out


@lru_cache(maxsize=1)
def _canonical_face_region() -> np.ndarray:
    """The second level's faces, chosen once on one fixed body, so every body (any height or build) is refined to the same topology and one fitted face fits them all."""
    from .body import build_geometry
    from .params import PRESETS

    return face_region(_refine_once(build_geometry(PRESETS["f1"], 172.0), None))


def _stray_face_faces(geom: BodyGeometry) -> np.ndarray:
    """Body faces inside the face's box that the subdivision left off the head chart (eye sockets, mouth lining): they join the head so none shows through its skin."""
    eye = geom.vertices[np.unique(geom.faces[geom.part == 1])].mean(axis=0)
    c = geom.vertices[geom.faces].mean(axis=1)
    box = (c[:, 2] > eye[2] - 0.035) & (c[:, 1] > eye[1] - 0.14) & (c[:, 1] < eye[1] + 0.07) & (np.abs(c[:, 0]) < 0.085)
    return box & (geom.part == 0)


def face_region(geom: BodyGeometry) -> np.ndarray:
    eye = geom.vertices[np.unique(geom.faces[geom.part == 1])].mean(axis=0)
    c = geom.vertices[geom.faces].mean(axis=1)
    return geom.head_face & (c[:, 2] > eye[2] - 0.035) & (c[:, 1] > eye[1] - 0.14) & (c[:, 1] < eye[1] + 0.07) & (np.abs(c[:, 0]) < 0.085)


def _refine_once(geom: BodyGeometry, only: np.ndarray | None) -> BodyGeometry:
    """Split every edge of the head faces; the faces beside them are split to match, so the mesh stays watertight. Returns a new geometry with `head_face` set."""
    region = head_face_mask(geom) if only is None else only
    parent_head = geom.head_face if geom.head_face is not None else head_face_mask(geom, ("head",))
    faces, fuv = geom.faces, geom.face_uv_index
    edges = np.sort(np.concatenate([faces[region][:, [0, 1]], faces[region][:, [1, 2]], faces[region][:, [2, 0]]]), axis=1)
    edge_ids = np.unique(edges, axis=0)
    n_v = len(geom.vertices)
    key = edge_ids[:, 0].astype(np.int64) * n_v + edge_ids[:, 1]
    order = np.argsort(key)
    key_sorted = key[order]

    def mid_of(a: np.ndarray, b: np.ndarray) -> np.ndarray:
        k = np.minimum(a, b).astype(np.int64) * n_v + np.maximum(a, b)
        idx = np.searchsorted(key_sorted, k)
        idx = np.clip(idx, 0, len(key_sorted) - 1)
        hit = key_sorted[idx] == k
        out = np.full(len(a), -1, dtype=np.int64)
        out[hit] = order[idx[hit]] + n_v
        return out

    # opposite vertices of each split edge, for the smooth (Loop) position of the new vertex
    opp_sum = np.zeros((len(edge_ids), 3))
    opp_cnt = np.zeros(len(edge_ids))
    for a, b, c in ((0, 1, 2), (1, 2, 0), (2, 0, 1)):
        m = mid_of(faces[:, a], faces[:, b]) - n_v
        ok = m >= 0
        np.add.at(opp_sum, m[ok], geom.vertices[faces[ok, c]])
        np.add.at(opp_cnt, m[ok], 1)
    ends = geom.vertices[edge_ids]
    mid = ends.mean(axis=1)
    loop = 0.375 * (ends[:, 0] + ends[:, 1]) + 0.125 * opp_sum
    smooth = opp_cnt == 2
    new_pos = np.where(smooth[:, None], loop, mid)

    # one new UV per (uv index, uv index) pair, shared by the faces that use that pair
    n_uv = len(geom.uv)
    uv_pairs: dict[tuple[int, int], int] = {}
    uv_new: list[np.ndarray] = []

    def uv_mid(ua: np.ndarray, ub: np.ndarray) -> np.ndarray:
        out = np.empty(len(ua), dtype=np.int64)
        for i, (p, q) in enumerate(zip(np.minimum(ua, ub), np.maximum(ua, ub), strict=True)):
            k = (int(p), int(q))
            j = uv_pairs.get(k)
            if j is None:
                j = n_uv + len(uv_new)
                uv_pairs[k] = j
                uv_new.append((geom.uv[p] + geom.uv[q]) / 2.0)
            out[i] = j
        return out

    out_f: list[np.ndarray] = []
    out_uv: list[np.ndarray] = []
    out_part: list[np.ndarray] = []
    out_head: list[np.ndarray] = []
    m01 = mid_of(faces[:, 0], faces[:, 1])
    m12 = mid_of(faces[:, 1], faces[:, 2])
    m20 = mid_of(faces[:, 2], faces[:, 0])
    marked = np.stack([m01 >= 0, m12 >= 0, m20 >= 0], axis=1)
    count = marked.sum(axis=1)
    u01, u12, u20 = (uv_mid(fuv[:, 0], fuv[:, 1]), uv_mid(fuv[:, 1], fuv[:, 2]), uv_mid(fuv[:, 2], fuv[:, 0]))
    f0, f1, f2 = faces[:, 0], faces[:, 1], faces[:, 2]
    g0, g1, g2 = fuv[:, 0], fuv[:, 1], fuv[:, 2]

    def emit(sel: np.ndarray, tri: tuple[np.ndarray, np.ndarray, np.ndarray], tri_uv: tuple[np.ndarray, np.ndarray, np.ndarray]) -> None:
        if not sel.any():
            return
        out_f.append(np.stack([t[sel] for t in tri], axis=1))
        out_uv.append(np.stack([t[sel] for t in tri_uv], axis=1))
        out_part.append(geom.part[sel])
        out_head.append(parent_head[sel])

    emit(count == 0, (f0, f1, f2), (g0, g1, g2))
    full = count == 3
    emit(full, (f0, m01, m20), (g0, u01, u20))
    emit(full, (m01, f1, m12), (u01, g1, u12))
    emit(full, (m20, m12, f2), (u20, u12, g2))
    emit(full, (m01, m12, m20), (u01, u12, u20))
    # one marked edge: two triangles; two marked edges: three
    for edge, (a, b, c, ma, ga, gb, gc, ua) in enumerate(
        (
            (f0, f1, f2, m01, g0, g1, g2, u01),
            (f1, f2, f0, m12, g1, g2, g0, u12),
            (f2, f0, f1, m20, g2, g0, g1, u20),
        )
    ):
        one = (count == 1) & marked[:, edge]
        emit(one, (a, ma, c), (ga, ua, gc))
        emit(one, (ma, b, c), (ua, gb, gc))
    # two marked: the unmarked edge is (v_i, v_j); the apex is the vertex opposite it
    for unmarked, (apex, p, q, mpa, mqa, gap, gp, gq, upa, uqa) in enumerate(
        (
            (f2, f0, f1, m20, m12, g2, g0, g1, u20, u12),  # unmarked edge 0-1: apex 2
            (f0, f1, f2, m01, m20, g0, g1, g2, u01, u20),  # unmarked edge 1-2: apex 0
            (f1, f2, f0, m12, m01, g1, g2, g0, u12, u01),  # unmarked edge 2-0: apex 1
        )
    ):
        two = (count == 2) & ~marked[:, unmarked]
        emit(two, (apex, mpa, mqa), (gap, upa, uqa))
        emit(two, (mpa, p, q), (upa, gp, gq))
        emit(two, (mpa, q, mqa), (upa, gq, uqa))
    new_faces = np.concatenate(out_f)
    new_fuv = np.concatenate(out_uv)
    vertices = np.concatenate([geom.vertices, new_pos])
    uv = np.concatenate([geom.uv, np.array(uv_new)]) if uv_new else geom.uv
    refined = BodyGeometry(
        params=geom.params,
        vertices=vertices,
        faces=new_faces,
        face_uv_index=new_fuv,
        uv=uv,
        base_index=np.concatenate([geom.base_index, np.full(len(new_pos), -1, dtype=np.int64)]),
        part=np.concatenate(out_part),
        full_vertices_native=geom.full_vertices_native,
        bone_heads=geom.bone_heads,
        height_cm=geom.height_cm,
        anthropometry=geom.anthropometry,
        floor_shift=geom.floor_shift,
    )
    refined.head_face = np.concatenate(out_head)
    return refined
