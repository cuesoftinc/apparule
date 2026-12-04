"""Exact signed distance from points to the body surface, and garment clearance read on the faces.

Distance is to the nearest point on the nearest triangle; the sign comes from the angle-weighted
pseudonormal of the face, edge or vertex that point lies on, which is exact for a closed surface.
The nearest triangle is proven for every point within FAR of the skin, where clearance is decided.
The same distance moves the cloth off the skin and reads the clearance back, so tests check it
against a second method (trimesh on real bodies, the analytic mannequin) as well.
"""

from __future__ import annotations

import numpy as np
from scipy.spatial import cKDTree

from .body import Body

CANDIDATES = 16  # cover points read first per query
MAX_CANDIDATES = 4096
COVER_STEP = 0.5  # cm between cover points on a body face
FAR = 1.5  # cm; beyond this from the skin the sign comes from the nearest face found, without proof


def _closest_on_triangles(p: np.ndarray, a: np.ndarray, b: np.ndarray, c: np.ndarray) -> np.ndarray:
    """Barycentric (u, v, w) of the closest point on each triangle abc to p (Ericson, 5.1.5); later regions win, as in its order."""
    ab, ac, ap = b - a, c - a, p - a
    d1, d2 = (ab * ap).sum(-1), (ac * ap).sum(-1)
    bp = p - b
    d3, d4 = (ab * bp).sum(-1), (ac * bp).sum(-1)
    cp = p - c
    d5, d6 = (ab * cp).sum(-1), (ac * cp).sum(-1)
    va, vb, vc = d3 * d6 - d5 * d4, d5 * d2 - d1 * d6, d1 * d4 - d3 * d2
    den = np.where(np.abs(va + vb + vc) < 1e-18, 1e-18, va + vb + vc)
    v, w = vb / den, vc / den
    out = np.stack([1.0 - v - w, v, w], -1)
    eps = 1e-18

    def put(mask, bary):
        out[mask] = bary[mask]

    t_ab = d1 / np.where(np.abs(d1 - d3) < eps, eps, d1 - d3)
    t_ac = d2 / np.where(np.abs(d2 - d6) < eps, eps, d2 - d6)
    t_bc = (d4 - d3) / np.where(np.abs((d4 - d3) + (d5 - d6)) < eps, eps, (d4 - d3) + (d5 - d6))
    z, o = np.zeros_like(d1), np.ones_like(d1)
    on_bc = (va <= 0) & (d4 - d3 >= 0) & (d5 - d6 >= 0)
    put(on_bc, np.stack([z, 1 - t_bc, t_bc], -1))
    on_ac = (vb <= 0) & (d2 >= 0) & (d6 <= 0)
    put(on_ac, np.stack([1 - t_ac, z, t_ac], -1))
    put((d6 >= 0) & (d5 <= d6), np.stack([z, z, o], -1))
    on_ab = (vc <= 0) & (d1 >= 0) & (d3 <= 0)
    put(on_ab, np.stack([1 - t_ab, t_ab, z], -1))
    put((d3 >= 0) & (d4 <= d3), np.stack([z, o, z], -1))
    put((d1 <= 0) & (d2 <= 0), np.stack([o, z, z], -1))
    return out


class BodySurface:
    """Signed distance to a closed triangle mesh, positive outside."""

    def __init__(self, body: Body):
        v, f = body.vertices.astype(float), body.faces
        self.v, self.f = v, f
        e1, e2 = v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]
        fn = np.cross(e1, e2)
        self.fn = fn / np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
        vn = np.zeros_like(v)
        for k in range(3):
            a, b, c = v[f[:, k]], v[f[:, (k + 1) % 3]], v[f[:, (k + 2) % 3]]
            u, w = b - a, c - a
            cosang = (u * w).sum(1) / np.maximum(np.linalg.norm(u, axis=1) * np.linalg.norm(w, axis=1), 1e-12)
            np.add.at(vn, f[:, k], np.arccos(np.clip(cosang, -1.0, 1.0))[:, None] * self.fn)
        self.vn = vn
        edges = np.sort(np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]), axis=1)
        key = edges[:, 0] * len(v) + edges[:, 1]
        uniq, inv = np.unique(key, return_inverse=True)
        en = np.zeros((len(uniq), 3))
        np.add.at(en, inv, np.tile(self.fn, (3, 1)))
        self.edge_of = inv.reshape(3, -1).T  # (F, 3): edges ab, bc, ca
        self.en = en
        # points spread over every face so each point of a face is within `cover` of one of them
        tri = v[f]
        edge = np.linalg.norm(tri - np.roll(tri, 1, 1), axis=2).max(1)
        steps = np.maximum(1, np.ceil(edge / COVER_STEP)).astype(int)
        pts, owner = [], []
        for n in np.unique(steps):
            sel = np.where(steps == n)[0]
            i, j = np.meshgrid(np.arange(n + 1), np.arange(n + 1), indexing="ij")
            keep = i + j <= n
            w = np.stack([n - i[keep] - j[keep], i[keep], j[keep]], 1) / n
            pts.append(np.einsum("sk,fkd->fsd", w, tri[sel]).reshape(-1, 3))
            owner.append(np.repeat(sel, len(w)))
        self.owner = np.concatenate(owner)
        self.tree = cKDTree(np.concatenate(pts))
        self.cover = float((edge / steps).max())

    def _best(self, q: np.ndarray, cand: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        tri = self.v[self.f[cand]]  # (n, k, 3, 3)
        bary = _closest_on_triangles(q[:, None, :], tri[..., 0, :], tri[..., 1, :], tri[..., 2, :])
        pt = (bary[..., None] * tri).sum(-2)
        d = np.linalg.norm(q[:, None, :] - pt, axis=-1)
        best = d.argmin(1)
        r = np.arange(len(q))
        return cand[r, best], bary[r, best], pt[r, best]

    def _closest_faces(self, q: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """Nearest face per point. A face left out has every cover point farther than the last
        candidate's, so it is at least that far minus `cover` away; the search widens until that
        bound passes the best distance, or the point is shown to be more than FAR from the skin."""
        fi, b, c = np.zeros(len(q), int), np.zeros((len(q), 3)), np.zeros_like(q)
        best = np.full(len(q), np.inf)
        todo = np.arange(len(q))
        k0, k, n = 0, CANDIDATES, len(self.owner)
        while len(todo):
            k = min(k, n)
            dk, idx = self.tree.query(q[todo], k=k)
            dk, idx = dk.reshape(len(todo), k), idx.reshape(len(todo), k)
            f_, b_, c_ = self._best(q[todo], self.owner[idx[:, k0:]])
            d = np.linalg.norm(q[todo] - c_, axis=1)
            better = d < best[todo]
            t = todo[better]
            fi[t], b[t], c[t], best[t] = f_[better], b_[better], c_[better], d[better]
            open_ = (dk[:, -1] - self.cover < best[todo]) & (dk[:, 0] - self.cover < FAR)
            if k == n or k >= MAX_CANDIDATES:
                break
            todo, k0, k = todo[open_], k, k * 4
        return fi, b, c

    def closest(self, p: np.ndarray, chunk: int = 20000) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """(signed distance, closest point, outward pseudonormal) per point."""
        p = np.asarray(p, float)
        sd, cq, nq = np.zeros(len(p)), np.zeros_like(p), np.zeros_like(p)
        for s in range(0, len(p), chunk):
            q = p[s : s + chunk]
            fi, b, c = self._closest_faces(q)
            zero = b < 1e-9
            nrm = self.fn[fi].copy()
            n_zero = zero.sum(1)
            # one zero weight: on the edge opposite that corner
            for corner, edge in ((0, 1), (1, 2), (2, 0)):
                m = (n_zero == 1) & zero[:, corner]
                nrm[m] = self.en[self.edge_of[fi[m], edge]]
            # two zero weights: on the remaining corner
            for corner in range(3):
                m = (n_zero == 2) & ~zero[:, corner]
                nrm[m] = self.vn[self.f[fi[m], corner]]
            d = np.linalg.norm(q - c, axis=1)
            sd[s : s + chunk] = np.where(((q - c) * nrm).sum(1) >= 0.0, d, -d)
            cq[s : s + chunk] = c
            nq[s : s + chunk] = nrm / np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
        return sd, cq, nq

    def signed(self, p: np.ndarray) -> np.ndarray:
        return self.closest(p)[0]


def _weights(per_face: int, seed: int) -> np.ndarray:
    """Barycentric weights of the face samples: centroid, three edge midpoints, `per_face` random points."""
    rng = np.random.default_rng(seed)
    r = rng.random((per_face, 2))
    flip = r.sum(1) > 1.0
    r[flip] = 1.0 - r[flip]
    fixed = [[1 / 3, 1 / 3, 1 / 3], [0.5, 0.5, 0.0], [0.0, 0.5, 0.5], [0.5, 0.0, 0.5]]
    return np.concatenate([np.array(fixed), np.stack([1.0 - r.sum(1), r[:, 0], r[:, 1]], 1)])


NEAR = 1.5  # cm; a face whose nearest vertex is farther than this plus its longest edge cannot dip to the skin


def face_samples(vertices: np.ndarray, faces: np.ndarray, per_face: int = 4, seed: int = 0) -> np.ndarray:
    """Centroids, edge midpoints and `per_face` random points on every face."""
    return np.einsum("sk,fkd->fsd", _weights(per_face, seed), vertices[faces]).reshape(-1, 3)


def _near_faces(vsd: np.ndarray, vertices: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """Indices of faces that could come within NEAR of the skin: signed distance is 1-Lipschitz, so a face
    whose nearest vertex is farther than NEAR plus its longest edge stays that far at every interior point."""
    tri = vertices[faces]
    edge = np.linalg.norm(tri - np.roll(tri, 1, 1), axis=2).max(1)
    return np.where(vsd[faces].min(1) - edge < NEAR)[0]


def garment_clearance(surface: BodySurface, vertices: np.ndarray, faces: np.ndarray, per_face: int = 4, seed: int = 0) -> float:
    """Smallest signed distance from the cloth (vertices, edges and face interiors) to the skin, cm."""
    used = np.unique(faces)
    vsd = np.full(len(vertices), np.inf)
    vsd[used] = surface.signed(vertices[used])
    near = _near_faces(vsd, vertices, faces)
    fsd = surface.signed(face_samples(vertices, faces[near], per_face, seed)).min() if len(near) else np.inf
    return float(min(vsd[used].min(), fsd))


def push_clear(
    surface: BodySurface, vertices: np.ndarray, faces: np.ndarray, clearance: float = 0.4, per_face: int = 1, iters: int = 12, max_move: float = np.inf
) -> tuple[np.ndarray, int, float]:
    """Move cloth vertices off the skin until the vertices and the face samples clear it.

    Vertices are lifted to `clearance` and face samples to half of it, and no vertex ends more than
    `max_move` from where it started (cloth pinched between two limbs cannot be lifted clear, so it is
    left for `stuck_faces`). Returns the moved vertices, how many moved, and the smallest clearance
    over vertices and the sampled faces.
    """
    v = vertices.copy()
    used = np.unique(faces)
    w = _weights(per_face, 0)
    moved = np.zeros(len(v), bool)
    vsd = np.full(len(v), np.inf)
    vsd[used] = surface.signed(v[used])
    fsd = np.full(len(faces), np.inf)
    near = _near_faces(vsd, v, faces)
    fsd[near] = surface.signed(np.einsum("sk,fkd->fsd", w, v[faces[near]]).reshape(-1, 3)).reshape(len(near), -1).min(1)
    for _ in range(iters):
        bad = np.where(vsd < clearance)[0]
        low = fsd < 0.5 * clearance
        if not len(bad) and not low.any():
            break
        if len(bad):
            _, c, n = surface.closest(v[bad])
            v[bad] = c + n * clearance
        if low.any():
            deficit = np.zeros(len(v))
            np.maximum.at(deficit, faces[low].reshape(-1), np.repeat(0.5 * clearance - fsd[low] + 0.1, 3))
            ids = np.where(deficit > 0)[0]
            _, _, n = surface.closest(v[ids])
            v[ids] += n * deficit[ids, None]
            bad = np.union1d(bad, ids)
        moved[bad] = True
        if np.isfinite(max_move):
            off = v[bad] - vertices[bad]
            reach = np.linalg.norm(off, axis=1)
            v[bad] = vertices[bad] + off * np.minimum(1.0, max_move / np.maximum(reach, 1e-12))[:, None]
        vsd[bad] = surface.signed(v[bad])
        touch = np.where(np.isin(faces, bad).any(1))[0]
        fsd[touch] = surface.signed(np.einsum("sk,fkd->fsd", w, v[faces[touch]]).reshape(-1, 3)).reshape(len(touch), -1).min(1)
    return v, int(moved.sum()), float(min(vsd[used].min(), fsd.min()))


def stuck_faces(surface: BodySurface, vertices: np.ndarray, faces: np.ndarray, vertex_floor: float = 0.2, face_floor: float = 0.05, per_face: int = 6) -> np.ndarray:
    """Boolean mask of faces that still touch the skin after pushing: a vertex under `vertex_floor`, or a sample under `face_floor`."""
    used = np.unique(faces)
    vsd = np.full(len(vertices), np.inf)
    vsd[used] = surface.signed(vertices[used])
    out = (vsd[faces] < vertex_floor).any(1)
    near = _near_faces(vsd, vertices, faces)
    if len(near):
        fsd = surface.signed(face_samples(vertices, faces[near], per_face, 0)).reshape(len(near), -1).min(1)
        out[near[fsd < face_floor]] = True
    return out


def cover_points(vertices: np.ndarray, faces: np.ndarray, step: float = COVER_STEP) -> np.ndarray:
    """Points over every face so that each point of a face lies within `step` of one of them."""
    tri = vertices[faces]
    edge = np.linalg.norm(tri - np.roll(tri, 1, 1), axis=2).max(1)
    steps = np.maximum(1, np.ceil(edge / step)).astype(int)
    out = []
    for n in np.unique(steps):
        sel = np.where(steps == n)[0]
        i, j = np.meshgrid(np.arange(n + 1), np.arange(n + 1), indexing="ij")
        keep = i + j <= n
        w = np.stack([n - i[keep] - j[keep], i[keep], j[keep]], 1) / n
        out.append(np.einsum("sk,fkd->fsd", w, tri[sel]).reshape(-1, 3))
    return np.concatenate(out)


def uncovered(
    body_vertices: np.ndarray, body_normals: np.ndarray, region: np.ndarray, vertices: np.ndarray, faces: np.ndarray, reach: float = 8.0, step: float = COVER_STEP, tol: float = 0.6
) -> np.ndarray:
    """Indices of body vertices in `region` (boolean mask) with no cloth along their outward normal within `reach` cm.

    A vertex is covered when a point of the cloth lies within `tol` of some point on its normal ray, which is
    sampled every `step`; cloth points are spaced at most `step` apart, so a crossing cannot slip between samples.
    """
    tree = cKDTree(cover_points(vertices, faces, step))
    idx = np.where(region)[0]
    hit = np.zeros(len(idx), bool)
    for t in np.arange(0.2, reach, step):
        d, _ = tree.query(body_vertices[idx] + body_normals[idx] * t)
        hit |= d < tol
    return idx[~hit]
