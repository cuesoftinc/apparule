"""Shell to triangle mesh and flattened panel outlines (pattern pieces)."""

from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np

from .loft import Shell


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
    print_uv: np.ndarray  # (N, 2) cm; the fabric's print and weave coordinates, continuous across the seams (see `print_layout`)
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


def print_layout(across: list[np.ndarray], cols: list[list[int]], k: int) -> list[np.ndarray]:
    """Fabric x of each panel's vertices, panels laid edge to edge row by row so a print runs on across every seam.

    Each panel is (rows, columns) of cumulative arc length across the row. The layout starts at the panel that holds the
    centre back (column k // 2) and runs round, so the one place the print cannot meet (the rows' total lengths differ) is the
    seam beside it; x = 0 is the centre front when a panel holds column 0.
    """
    order = sorted(range(len(cols)), key=lambda i: (cols[i][0] - k // 2) % k)
    start = next((i for i in order if k // 2 in cols[i]), order[0])
    order = order[order.index(start) :] + order[: order.index(start)]
    xs: list[np.ndarray | None] = [None] * len(cols)
    cursor = np.zeros(across[0].shape[0])
    for i in order:
        xs[i] = cursor[:, None] + across[i]
        cursor = cursor + across[i][:, -1]
    front = next((i for i in order if 0 in cols[i]), None)
    if front is not None:
        shift = xs[front][:, cols[front].index(0)]
        xs = [x - shift[:, None] for x in xs]
    return xs  # type: ignore[return-value]


def build_mesh(shells: list[Shell], outward_ref: list[np.ndarray] | None = None) -> GarmentMesh:
    verts, faces, uvs, prints, parts, weld, face_parts, pieces = [], [], [], [], [], [], [], []
    wbase = 0
    for pi, sh in enumerate(shells):
        shell_across, shell_cols, shell_down, shell_V, first_print = [], [], [], [], len(prints)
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
            prints.append(np.zeros((m1 * nc, 2)))
            shell_across.append(across)
            shell_cols.append(cols)
            shell_down.append(down)
            shell_V.append(V)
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
        xs = print_layout(shell_across, shell_cols, k)
        for j, x in enumerate(xs):
            y = -shell_V[j][:, :, 2] if sh.meta.get("vertical", True) else shell_down[j]
            prints[first_print + j] = np.stack([x, y], axis=-1).reshape(-1, 2)
    mesh = GarmentMesh(
        np.concatenate(verts),
        np.concatenate(faces),
        np.concatenate(uvs),
        np.concatenate(prints),
        np.concatenate(parts),
        [s.name for s in shells],
        np.concatenate(weld),
        pieces,
        np.concatenate(face_parts),
    )
    return mesh
