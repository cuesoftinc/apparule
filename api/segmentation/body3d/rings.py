"""Girth measurements by plane slicing, and the ribbons that draw them on the body.

A girth is what a tape measure reads: the plane cuts the body, and the taut tape bridges every
hollow of that cut (the gluteal cleft, the gap between the thighs, the navel), so the girth is
the perimeter of the cut's convex hull. Ring planes are horizontal for the torso and legs and
perpendicular to the bone for the arms. The waist is Anny's own waist loop, so `waist_cm`
equals Anny's `waist_circumference`.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

RING_LABELS = {
    "neck": "Neck",
    "chest": "Chest",
    "waist": "Waist",
    "hip": "Hip",
    "thigh": "Thigh",
    "knee": "Knee",
    "calf": "Calf",
    "ankle": "Ankle",
    "upper_arm": "Upper Arm",
    "wrist": "Wrist",
}


@dataclass
class Ring:
    name: str
    loop: np.ndarray  # (N, 3) closed polyline (last point not repeated)
    normal: np.ndarray  # plane normal
    circumference_m: float

    @property
    def circumference_cm(self) -> float:
        return self.circumference_m * 100.0


def slice_loops(vertices: np.ndarray, faces: np.ndarray, origin: np.ndarray, normal: np.ndarray) -> list[np.ndarray]:
    normal = normal / np.linalg.norm(normal)
    d = (vertices - origin) @ normal
    tri = faces
    s = np.sign(d[tri])
    cut = (s.min(axis=1) < 0) & (s.max(axis=1) >= 0)
    tri = tri[cut]
    if len(tri) == 0:
        return []
    points: dict[tuple[int, int], np.ndarray] = {}
    adjacency: dict[tuple[int, int], list[tuple[int, int]]] = {}

    def edge_point(a: int, b: int) -> tuple[int, int]:
        key = (a, b) if a < b else (b, a)
        if key not in points:
            da, db = d[a], d[b]
            t = da / (da - db)
            points[key] = vertices[a] + t * (vertices[b] - vertices[a])
        return key

    for a, b, c in tri:
        da, db, dc = d[a], d[b], d[c]
        crossing = []
        for p, q, dp, dq in ((a, b, da, db), (b, c, db, dc), (c, a, dc, da)):
            if (dp < 0) != (dq < 0):
                crossing.append(edge_point(int(p), int(q)))
        if len(crossing) == 2:
            e1, e2 = crossing
            adjacency.setdefault(e1, []).append(e2)
            adjacency.setdefault(e2, []).append(e1)
    loops: list[np.ndarray] = []
    visited: set[tuple[int, int]] = set()
    for start in adjacency:
        if start in visited:
            continue
        chain = [start]
        visited.add(start)
        prev, cur = None, start
        while True:
            nxt = [n for n in adjacency[cur] if n != prev and n not in visited]
            if not nxt:
                break
            prev, cur = cur, nxt[0]
            chain.append(cur)
            visited.add(cur)
        if len(chain) >= 6:
            loops.append(np.array([points[k] for k in chain]))
    return loops


def perimeter(loop: np.ndarray) -> float:
    return float(np.linalg.norm(np.roll(loop, -1, axis=0) - loop, axis=1).sum())


def _hull_indices(points: np.ndarray) -> list[int]:
    """Indices of the 2D convex hull, counter-clockwise (monotone chain)."""
    order = sorted(range(len(points)), key=lambda i: (points[i, 0], points[i, 1]))

    def cross(o: int, a: int, b: int) -> float:
        return float((points[a, 0] - points[o, 0]) * (points[b, 1] - points[o, 1]) - (points[a, 1] - points[o, 1]) * (points[b, 0] - points[o, 0]))

    lower: list[int] = []
    for i in order:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], i) <= 0:
            lower.pop()
        lower.append(i)
    upper: list[int] = []
    for i in reversed(order):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], i) <= 0:
            upper.pop()
        upper.append(i)
    return lower[:-1] + upper[:-1]


def tape_loop(loop: np.ndarray, normal: np.ndarray, spacing: float = 0.004) -> np.ndarray:
    """The path of a taut tape around a planar loop: its convex hull, resampled every `spacing` metres."""
    n = normal / np.linalg.norm(normal)
    u = np.cross(n, [1.0, 0.0, 0.0] if abs(n[0]) < 0.9 else [0.0, 0.0, 1.0])
    u /= np.linalg.norm(u)
    v = np.cross(n, u)
    rel = loop - loop.mean(axis=0)
    hull = loop[_hull_indices(np.stack([rel @ u, rel @ v], axis=1))]
    points = []
    for a, b in zip(hull, np.roll(hull, -1, axis=0), strict=True):
        steps = max(1, int(np.ceil(np.linalg.norm(b - a) / spacing)))
        points.extend(a + (b - a) * (k / steps) for k in range(steps))
    return np.array(points)


def _pick(loops: list[np.ndarray], centre: np.ndarray, max_width: float | None = None, min_perimeter: float = 0.08, min_width: float = 0.0) -> np.ndarray | None:
    best, best_d = None, 1e9
    for loop in loops:
        c = loop.mean(axis=0)
        if max_width is not None and (loop[:, 0].max() - loop[:, 0].min()) > max_width:
            continue
        if perimeter(loop) < min_perimeter or (loop[:, 0].max() - loop[:, 0].min()) < min_width:
            continue
        dist = float(np.linalg.norm(c - centre))
        if dist < best_d:
            best, best_d = loop, dist
    return best


def _horizontal(vertices, faces, y: float, centre_x: float, centre_z: float, max_width: float | None = None, min_perimeter: float = 0.08, min_width: float = 0.0) -> Ring | None:
    loops = slice_loops(vertices, faces, np.array([0.0, y, 0.0]), np.array([0.0, 1.0, 0.0]))
    loop = _pick(loops, np.array([centre_x, y, centre_z]), max_width, min_perimeter, min_width)
    if loop is None:
        return None
    up = np.array([0.0, 1.0, 0.0])
    tape = tape_loop(loop, up)
    return Ring("", tape, up, perimeter(tape))


def _crotch_height(vertices: np.ndarray, faces: np.ndarray, height: float) -> float:
    """Highest level, scanning down from the pelvis, at which a left-leg loop is separate from the right-leg loop."""
    for y in np.arange(0.56 * height, 0.3 * height, -0.005):
        loops = slice_loops(vertices, faces, np.array([0.0, y, 0.0]), np.array([0.0, 1.0, 0.0]))
        big = [lp for lp in loops if perimeter(lp) > 0.2 and (lp[:, 0].max() - lp[:, 0].min()) < 0.3]
        if len(big) >= 2:
            return float(y)
    return 0.47 * height


def crotch_apex(vertices: np.ndarray) -> float:
    """Height of the crotch: the lowest point of the body's midline between a third and three fifths of stature."""
    height = float(vertices[:, 1].max())
    midline = (np.abs(vertices[:, 0]) < 0.003) & (vertices[:, 1] > 0.3 * height) & (vertices[:, 1] < 0.6 * height)
    return float(vertices[midline, 1].min())


def seat_band(vertices: np.ndarray, waist_loop: np.ndarray) -> tuple[float, float]:
    """Heights between which the hip tape can sit: 2 cm above the crotch (below that it falls between the legs) up to the waist."""
    height = float(vertices[:, 1].max())
    apex = crotch_apex(vertices)
    return apex + 0.02, min(float(vertices[waist_loop, 1].min()), apex + 0.14 * height)


def measure_rings(vertices: np.ndarray, faces: np.ndarray, bone_heads: dict[str, np.ndarray], waist_loop: np.ndarray) -> dict[str, Ring]:
    """Girth rings for the standard tailoring measures, from a body mesh, its skeleton and Anny's waist loop (glTF frame, metres)."""
    height = float(vertices[:, 1].max())
    torso_z = float(bone_heads["spine03"][2]) if "spine03" in bone_heads else 0.0
    torso_width = 0.24 * height
    rings: dict[str, Ring] = {}

    def torso(y: float, name: str) -> Ring | None:
        ring = _horizontal(vertices, faces, y, 0.0, torso_z, torso_width)
        if ring:
            ring.name = name
        return ring

    crotch_y = _crotch_height(vertices, faces, height)
    # Hip: the fullest seat girth, the largest tape girth between the crotch and the waist.
    lo, hi = seat_band(vertices, waist_loop)
    hip = None
    for y in np.arange(lo, hi, 0.005):
        ring = _horizontal(vertices, faces, float(y), 0.0, torso_z)
        if ring and (hip is None or ring.circumference_m > hip.circumference_m):
            hip = ring
    if hip:
        hip.name = "hip"
        rings["hip"] = hip
    # Waist: Anny's waist loop, a fixed edge loop of the base mesh, so the figure matches Anny's own waist_circumference.
    waist = vertices[waist_loop]
    normal = np.linalg.svd(waist - waist.mean(axis=0))[2][2]
    rings["waist"] = Ring("waist", waist, normal if normal[1] > 0 else -normal, perimeter(waist))
    # Chest: widest torso contour below the armpits, where the loop has not yet merged with the arms.
    chest = None
    for y in np.linspace(0.76 * height, 0.68 * height, 25):
        ring = torso(float(y), "chest")
        if ring is not None:
            chest = ring
            break
    if chest:
        best = chest
        for y in np.linspace(chest.loop[:, 1].mean(), chest.loop[:, 1].mean() - 0.05 * height, 12):
            ring = torso(float(y), "chest")
            if ring and ring.circumference_m > best.circumference_m:
                best = ring
        rings["chest"] = best
    # Neck: smallest contour between the chin and the shoulders.
    neck_lo = bone_heads["neck01"][1]
    neck_hi = bone_heads["neck03"][1]
    best = None
    for y in np.linspace(neck_lo, neck_hi, 10):
        ring = _horizontal(vertices, faces, float(y), 0.0, float(bone_heads["neck02"][2]), 0.2, 0.2, 0.085)
        if ring and (best is None or ring.circumference_m < best.circumference_m):
            ring.name = "neck"
            best = ring
    if best:
        rings["neck"] = best

    side = "L"
    knee = bone_heads[f"lowerleg01.{side}"]
    ankle = bone_heads[f"foot.{side}"]
    thigh = _horizontal(vertices, faces, float(crotch_y - 0.05), float(knee[0]), float(knee[2]), 0.25)
    if thigh:
        thigh.name = "thigh"
        rings["thigh"] = thigh
    kring = _horizontal(vertices, faces, float(knee[1]), float(knee[0]), float(knee[2]), 0.25)
    if kring:
        kring.name = "knee"
        rings["knee"] = kring
    best = None
    for y in np.linspace(knee[1] - 0.06, ankle[1] + 0.15, 12):
        ring = _horizontal(vertices, faces, float(y), float(knee[0]), float(knee[2]), 0.25)
        if ring and (best is None or ring.circumference_m > best.circumference_m):
            ring.name = "calf"
            best = ring
    if best:
        rings["calf"] = best
    best = None
    for y in np.linspace(ankle[1] + 0.02, ankle[1] + 0.14, 10):
        ring = _horizontal(vertices, faces, float(y), float(ankle[0]), float(ankle[2]), 0.2)
        if ring and (best is None or ring.circumference_m < best.circumference_m):
            ring.name = "ankle"
            best = ring
    if best:
        rings["ankle"] = best

    def limb(name: str, a: str, b: str, t: float) -> None:
        pa, pb = bone_heads[f"{a}.{side}"], bone_heads[f"{b}.{side}"]
        axis = (pb - pa) / np.linalg.norm(pb - pa)
        centre = pa + (pb - pa) * t
        loops = slice_loops(vertices, faces, centre, axis)
        loop = _pick(loops, centre)
        if loop is not None:
            tape = tape_loop(loop, axis)
            rings[name] = Ring(name, tape, axis, perimeter(tape))

    limb("upper_arm", "upperarm01", "lowerarm01", 0.5)
    limb("wrist", "lowerarm02", "wrist", 0.8)
    return rings


def ribbon_mesh(ring: Ring, offset: float | np.ndarray = 0.0035, half_width: float = 0.0032) -> tuple[np.ndarray, np.ndarray]:
    """A thin band hugging the ring, slightly outside the skin (or the cloth, with one offset per loop point) so it never z-fights; returns (vertices, triangle indices)."""
    loop = ring.loop
    n = len(loop)
    centre = loop.mean(axis=0)
    nrm = ring.normal / np.linalg.norm(ring.normal)
    tangent = np.roll(loop, -1, axis=0) - np.roll(loop, 1, axis=0)
    out = np.cross(tangent, nrm)
    out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-12)
    flip = np.sum(out * (loop - centre), axis=1) < 0
    out[flip] *= -1.0
    inner = loop + out * np.reshape(offset, (-1, 1))
    top = inner + nrm * half_width
    bottom = inner - nrm * half_width
    verts = np.concatenate([top, bottom], axis=0)
    tris = []
    for i in range(n):
        j = (i + 1) % n
        tris.append([i, j, n + i])
        tris.append([j, n + j, n + i])
    return verts, np.array(tris, dtype=np.int64)
