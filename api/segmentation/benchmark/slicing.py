"""Plane sections of a closed triangle mesh, the way a tape measure meets a body.

Pure numpy. Meshes are (vertices (V, 3), faces (F, 3)); units are the caller's
(metres for the Anny bodies). A section is a list of closed `Loop`s: ordered
polylines found by chaining the mesh edges the plane crosses, so loops that
merely touch stay separate.
"""

from dataclasses import dataclass

import numpy as np


@dataclass
class Loop:
    points: np.ndarray  # (n, 3) in order, implicitly closed


def plane_basis(normal: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    n = np.asarray(normal, dtype=float)
    n = n / np.linalg.norm(n)
    helper = np.array([1.0, 0.0, 0.0]) if abs(n[0]) < 0.9 else np.array([0.0, 1.0, 0.0])
    u = np.cross(n, helper)
    u /= np.linalg.norm(u)
    return u, np.cross(n, u)


class Mesh:
    """A triangle mesh with its edge table built once, so many sections are cheap."""

    def __init__(self, vertices: np.ndarray, faces: np.ndarray):
        self.vertices = np.asarray(vertices, dtype=float)
        self.faces = np.asarray(faces, dtype=np.int64)
        tri = self.faces
        edges = np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]])
        edges = np.sort(edges, axis=1)
        self.edges, inverse = np.unique(edges, axis=0, return_inverse=True)
        self.face_edges = inverse.reshape(3, -1).T  # (F, 3): edge ids of each face

    def section(self, origin, normal, exclude: np.ndarray | None = None) -> list[Loop]:
        """The section by a plane. `exclude` (a bool per vertex) drops the points that lie on masked
        vertices' side of an edge, which leaves open polylines where a masked part (an arm) was cut away."""
        origin = np.asarray(origin, dtype=float)
        normal = np.asarray(normal, dtype=float)
        normal = normal / np.linalg.norm(normal)
        d = (self.vertices - origin) @ normal
        d[d == 0.0] = 1e-12
        a, b = self.edges[:, 0], self.edges[:, 1]
        crossing = (d[a] * d[b]) < 0
        crossing_ids = np.flatnonzero(crossing)
        if crossing_ids.size == 0:
            return []
        da, db = d[a[crossing_ids]], d[b[crossing_ids]]
        t = (da / (da - db))[:, None]
        points = self.vertices[a[crossing_ids]] + t * (self.vertices[b[crossing_ids]] - self.vertices[a[crossing_ids]])
        point_of_edge = np.full(len(self.edges), -1, dtype=np.int64)
        point_of_edge[crossing_ids] = np.arange(crossing_ids.size)
        if exclude is not None:
            nearer = np.where(t[:, 0] < 0.5, a[crossing_ids], b[crossing_ids])
            point_of_edge[crossing_ids[exclude[nearer]]] = -1

        fe = point_of_edge[self.face_edges]  # (F, 3) point ids or -1
        hit = fe >= 0
        faces_two = np.flatnonzero(hit.sum(axis=1) == 2)
        pairs = np.array([fe[i][hit[i]] for i in faces_two]) if faces_two.size else np.empty((0, 2), dtype=np.int64)
        return [Loop(points[order]) for order in _chain(pairs)]


def _chain(pairs: np.ndarray) -> list[list[int]]:
    """Walk segments (pairs of point ids) into ordered closed or open chains."""
    adj: dict[int, list[int]] = {}
    for p, q in pairs:
        adj.setdefault(int(p), []).append(int(q))
        adj.setdefault(int(q), []).append(int(p))
    seen: set[int] = set()
    chains: list[list[int]] = []
    for start in adj:
        if start in seen:
            continue
        chain = [start]
        seen.add(start)
        prev, cur = -1, start
        while True:
            nxt = [n for n in adj[cur] if n != prev and n not in seen]
            if not nxt:
                break
            prev, cur = cur, nxt[0]
            chain.append(cur)
            seen.add(cur)
        chains.append(chain)
    return [c for c in chains if len(c) >= 3]


def hull_2d(points: np.ndarray) -> np.ndarray:
    """Convex hull of 2-D points, counter-clockwise (Andrew's monotone chain)."""
    pts = np.unique(np.round(points, 9), axis=0)
    if len(pts) < 3:
        return pts
    pts = pts[np.lexsort((pts[:, 1], pts[:, 0]))]

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower: list = []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    upper: list = []
    for p in pts[::-1]:
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return np.array(lower[:-1] + upper[:-1])


def hull_perimeter(loop: Loop, normal) -> float:
    """Length of the taut tape around a loop: the convex hull's perimeter."""
    u, v = plane_basis(normal)
    xy = np.stack([loop.points @ u, loop.points @ v], axis=1)
    h = hull_2d(xy)
    if len(h) < 2:
        return 0.0
    return float(np.linalg.norm(np.roll(h, -1, axis=0) - h, axis=1).sum())


def hull_area(loop: Loop, normal) -> float:
    u, v = plane_basis(normal)
    h = hull_2d(np.stack([loop.points @ u, loop.points @ v], axis=1))
    if len(h) < 3:
        return 0.0
    x, y = h[:, 0], h[:, 1]
    return float(abs(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1))) / 2)


def contains(loop: Loop, normal, point) -> bool:
    """True when `point` (projected on the plane) lies inside the loop's convex hull."""
    u, v = plane_basis(normal)
    h = hull_2d(np.stack([loop.points @ u, loop.points @ v], axis=1))
    if len(h) < 3:
        return False
    p = np.array([np.dot(point, u), np.dot(point, v)])
    edge = np.roll(h, -1, axis=0) - h
    rel = p - h
    return bool(np.all(edge[:, 0] * rel[:, 1] - edge[:, 1] * rel[:, 0] >= -1e-12))


def loop_around(loops: list[Loop], normal, point) -> Loop | None:
    """The biggest loop whose hull holds `point`: the trunk or the limb being taped."""
    holding = [lp for lp in loops if contains(lp, normal, point)]
    if not holding:
        return None
    return max(holding, key=lambda lp: hull_area(lp, normal))


def polyline_length(points: np.ndarray) -> float:
    return float(np.linalg.norm(np.diff(points, axis=0), axis=1).sum()) if len(points) > 1 else 0.0


def arc_down(loop: Loop, start_z_max: float, end_z: float, front_axis: int, front_sign: float) -> float:
    """Length of the tape from the loop's highest point (at or under `start_z_max`)
    down its front face to height `end_z`.

    The loop is a vertical section; `front_axis` is the index of the depth axis
    and `front_sign` -1 when the front is the negative direction. Both ways round
    the loop are walked; the front one is the way whose end lies further front."""
    pts = loop.points
    ok = np.flatnonzero(pts[:, 2] <= start_z_max)
    if ok.size == 0:
        raise ValueError("no loop point under the start height")
    zmax = pts[ok, 2].max()
    # The loop crosses the start height on the front and on the back; start on the front one.
    near = ok[pts[ok, 2] >= zmax - 0.03]
    top = near[np.argmax(front_sign * pts[near, front_axis])]
    best = None
    n = len(pts)
    for step in (1, -1):
        path = [pts[top]]
        i = top
        reached = False
        for _ in range(n):
            j = (i + step) % n
            a, b = pts[i], pts[j]
            if b[2] <= end_z < a[2] or (a[2] > end_z and b[2] <= end_z):
                t = (a[2] - end_z) / (a[2] - b[2])
                path.append(a + t * (b - a))
                reached = True
                break
            path.append(b)
            i = j
        if not reached:
            continue
        front_depth = front_sign * path[-1][front_axis]
        length = polyline_length(np.array(path))
        if best is None or front_depth > best[0]:
            best = (front_depth, length)
    if best is None:
        raise ValueError("the loop never reaches the end height")
    return best[1]
