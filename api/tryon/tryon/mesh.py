"""Shell to triangle mesh, flattened panel outlines (pattern pieces) and clearance."""

from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
from scipy.spatial import cKDTree

from .body import Body
from .loft import OFFSET_MIN, Shell


@dataclass
class PieceOutline:
    name: str
    part: str
    copies: int
    outline: np.ndarray  # (n, 2) cm, y down, no seam allowance
    tags: list[str]  # per outline point: L R T B
    rows: np.ndarray  # (M+1, 2, 2): left and right edge points per row (x, y)
    row_z: np.ndarray  # world height of each row at the left edge (or axis position)
    seam_left_len: float
    seam_right_len: float
    width_at_rows: np.ndarray


@dataclass
class GarmentMesh:
    vertices: np.ndarray  # (N, 3) cm
    faces: np.ndarray  # (F, 3)
    uv_cm: np.ndarray  # (N, 2) flattened pattern coordinates in cm
    part: np.ndarray  # (N,) part index
    part_names: list[str]
    welded: np.ndarray  # (N,) id shared by seam duplicates
    pieces: list[PieceOutline] = field(default_factory=list)
    face_part: np.ndarray | None = None

    def normals(self) -> np.ndarray:
        v, f = self.vertices, self.faces
        fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
        acc = np.zeros((self.welded.max() + 1, 3))
        for c in range(3):
            np.add.at(acc, self.welded[f[:, c]], fn)
        acc /= np.maximum(np.linalg.norm(acc, axis=1, keepdims=True), 1e-12)
        return acc[self.welded]


def _arc(points: np.ndarray, skip: np.ndarray | None = None) -> np.ndarray:
    d = np.linalg.norm(np.diff(points, axis=0), axis=1)
    if skip is not None:
        d = np.where(skip, 0.0, d)
    return np.concatenate([[0.0], np.cumsum(d)])


def build_mesh(shells: list[Shell], outward_ref: list[np.ndarray] | None = None) -> GarmentMesh:
    verts, faces, uvs, parts, weld, face_parts, pieces = [], [], [], [], [], [], []
    wbase = 0
    for pi, sh in enumerate(shells):
        k = sh.P.shape[1]
        grid = sh.grid()  # (M+1, K, 3)
        gflag = sh.grid_flags()
        m1 = grid.shape[0]
        u_cursor = 0.0
        for panel in sh.panels:
            n_cols = k + 1 if panel.c1 == (panel.c0 - 1) % k else ((panel.c1 - panel.c0) % k) + 1
            cols = [(panel.c0 + t) % k for t in range(n_cols)]
            V = grid[:, cols]  # (M+1, nc, 3)
            nc = len(cols)
            # flatten: arc length across rows, down columns
            fl = gflag[:, cols]
            across = np.stack([_arc(V[i], fl[i, :-1] & fl[i, 1:]) for i in range(m1)])  # (M+1, nc)
            down = np.stack([_arc(V[:, c]) for c in range(nc)], axis=1)  # (M+1, nc)
            ztop = V[0, :, 2]
            lift = (ztop.max() - ztop) if sh.meta.get("vertical", True) else np.zeros(nc)
            y = down + lift[None, :]
            w = across[:, -1]
            dy = y[:, -1] - y[:, 0]
            dx = np.sqrt(np.maximum(w**2 - dy**2, (0.4 * w) ** 2))
            xl = -dx / 2.0
            frac = across / np.maximum(w[:, None], 1e-9)
            x = xl[:, None] + frac * dx[:, None]
            mean_w = float(w.mean())
            uv = np.stack([x + u_cursor + mean_w / 2.0, y], axis=-1)  # (M+1, nc, 2)
            u_cursor += mean_w
            base = sum(len(v) for v in verts)
            verts.append(V.reshape(-1, 3))
            uvs.append(uv.reshape(-1, 2))
            parts.append(np.full(m1 * nc, pi))
            wid = (np.arange(m1)[:, None] * k + np.array(cols)[None, :]) + wbase
            weld.append(wid.reshape(-1))
            idx = base + np.arange(m1 * nc).reshape(m1, nc)
            a, b, c, d = idx[:-1, :-1], idx[:-1, 1:], idx[1:, 1:], idx[1:, :-1]
            tri = np.concatenate([np.stack([a, b, c], -1).reshape(-1, 3), np.stack([a, c, d], -1).reshape(-1, 3)])
            if fl.any():
                flat = fl.reshape(-1)
                tri = tri[~flat[tri - base].all(1)]
            mm, cc = m1 // 2, nc // 2
            nrm = np.cross(V[mm, cc + 1] - V[mm, cc], V[mm + 1, cc + 1] - V[mm, cc])
            if nrm @ (V[mm, cc] - grid[mm].mean(0)) < 0:
                tri = tri[:, [0, 2, 1]]
            faces.append(tri)
            face_parts.append(np.full(len(tri), pi))
            outline = np.concatenate([uv[:, 0], uv[-1, 1:], uv[-2::-1, -1], uv[0, -2:0:-1]])
            tags = ["L"] * m1 + ["B"] * (nc - 1) + ["R"] * (m1 - 1) + ["T"] * (nc - 2)
            pieces.append(
                PieceOutline(
                    panel.name, sh.name, panel.copies, outline, tags,
                    np.stack([uv[:, 0], uv[:, -1]], axis=1), V[:, 0, 2],
                    float(down[-1, 0]), float(down[-1, -1]), w,
                )
            )  # fmt: skip
        wbase += (grid.shape[0]) * k
    mesh = GarmentMesh(
        np.concatenate(verts),
        np.concatenate(faces),
        np.concatenate(uvs),
        np.concatenate(parts),
        [s.name for s in shells],
        np.concatenate(weld),
        pieces,
        np.concatenate(face_parts),
    )
    return mesh


def _samples(body: Body) -> tuple[np.ndarray, np.ndarray]:
    v, f = body.vertices, body.faces
    n = body.normals()
    fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
    pts = [v, v[f].mean(1)] + [(v[f[:, i]] + v[f[:, j]]) / 2 for i, j in ((0, 1), (1, 2), (2, 0))]
    nrm = [n, fn] + [(n[f[:, i]] + n[f[:, j]]) / 2 for i, j in ((0, 1), (1, 2), (2, 0))]
    return np.concatenate(pts), np.concatenate(nrm)


class BodyField:
    """Signed distance to the body surface (nearest dense sample, along its normal)."""

    def __init__(self, body: Body):
        self.pts, self.nrm = _samples(body)
        self.tree = cKDTree(self.pts)

    def signed(self, p: np.ndarray) -> np.ndarray:
        d, i = self.tree.query(p)
        return ((p - self.pts[i]) * self.nrm[i]).sum(1)

    def push_out(self, p: np.ndarray, clearance: float = OFFSET_MIN * 0.8, iters: int = 24) -> tuple[np.ndarray, int]:
        p = p.copy()
        touched = np.zeros(len(p), bool)
        for _ in range(iters):
            d, i = self.tree.query(p)
            s = ((p - self.pts[i]) * self.nrm[i]).sum(1)
            bad = (s < clearance) & ((d < 3.0) | (s < -2.0))
            if not bad.any():
                break
            p[bad] += self.nrm[i[bad]] * (clearance - s[bad])[:, None]
            touched |= bad
        return p, int(touched.sum())
