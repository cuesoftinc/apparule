"""Cloth drape of a GarmentCode box mesh on an Anny body with upstream NVIDIA Warp (Apache-2.0) and nothing else of NVIDIA's.

usage: drape_open.py <box dir> <name[,name...]> <body root> <body name> <out.npz> [--steps N] [--every K]
Several names are separate garments (the inner first): they drape together in one run and the output is one mesh; a particle of one garment never passes through another's.
Same inputs and same output as `drape_warp.py`, which needs the GarmentCode fork of Warp (NVIDIA Source Code License, research use only):
reads `<box dir>/<name>/<name>_boxmesh.obj` with its `_sim_segmentation.txt`, `_vertex_labels.yaml` and `_orig_lens.pickle`, and `<body root>/system.json` for the body folder.
Writes frames (F, V, 3) float32 in cm, y up (the first frame is the box position), faces, and the body mesh the cloth rests on.

The model is position based dynamics on the triangle mesh, in cm and seconds: edge lengths (a seam's triangles take theirs from the pattern, `orig_lens`), a weak
bending term, gravity, the body as a closed mesh the cloth is kept outside of with friction, cloth against cloth by particle spacing, and the waist, collar and underarm
vertices held for the first frames as GarmentCode holds them. Runs on the GPU when there is one and on the CPU otherwise.
"""

from __future__ import annotations

import argparse
import json
import pickle
import time
from pathlib import Path

import numpy as np
import warp as wp
import yaml

GRAVITY = -981.0  # cm/s^2
FPS = 60.0
SUBSTEPS = 16
ITERATIONS = 6  # passes over the edge and bending constraints per substep
EDGE_STIFFNESS = 1.0
BEND_STIFFNESS = 0.08  # 0.02 crumpled sleeves from shoulder to cuff: a woven cloth resists folding at the scale of a 1 cm cell
COLLAR_BEND_STIFFNESS = 0.3  # collars and lapels are cut with interfacing: they hold their shape instead of ruffling
STIFF_PANELS = ("collar", "lapel")
DAMPING = 2.0  # 1/s
MAX_SPEED = 1500.0  # cm/s
BODY_THICKNESS = 0.3  # cm kept between the cloth and the body
BODY_FRICTION = 0.5
GROUND_THICKNESS = 1.0  # cm kept between the cloth and the floor plane (y = 0, the soles): a hem hangs clear of it, never rolls on it
LAYER_GAP = 1.2  # cm each outer garment starts outside the one under it
GROUND_FRICTION = 0.5
FLARE_BAND = 40.0  # cm above the floor: the cloth in it (a hem, trouser legs) never ends further from the body's axis than where the pattern put it, plus FLARE_ALLOWANCE
FLARE_ALLOWANCE = 1.5  # cm; ground friction and the hem's own folds may take a vertex this far past its box mesh radius
SELF_RADIUS = 0.5  # cm; two particles closer than twice this are pushed apart: twice it spans a box mesh cell's diagonal half (1 cm cells), so a layer cannot slip between
SELF_SKIP = 1.6  # cm; particles that start closer than this (neighbours, seams) never repel each other
ZERO_GRAVITY_FRAMES = 20  # the seams close first
GRAVITY_RAMP_FRAMES = 20
SEW_FRAMES = 20  # a seam shrinks from the gap between its panels to the pattern's length over this many frames
TURN_ACCEL = 600.0  # cm/s^2 a notched collar's lapels and back fall are turned with, from the end of sewing until the holds let go
HOLD_FRAMES = 120
RELEASE_FRAMES = 30
STATIC_SPEED = 0.004  # cm per frame
STATIC_FRAMES = 20
PIN_STRENGTH = 0.5
PIN_RAMP_FRAMES = 60  # a hold eases its vertices from where they start to its target: a drafted waist sits cm off the body's, and a jump sends the cloth below flying

wp.config.quiet = True


def read_obj(path: Path) -> tuple[np.ndarray, np.ndarray]:
    verts, faces = [], []
    for line in path.read_text().splitlines():
        if line.startswith("v "):
            verts.append([float(t) for t in line.split()[1:4]])
        elif line.startswith("f "):
            idx = [int(t.split("/")[0]) - 1 for t in line.split()[1:]]
            for k in range(1, len(idx) - 1):
                faces.append([idx[0], idx[k], idx[k + 1]])
    return np.asarray(verts, dtype=np.float64), np.asarray(faces, dtype=np.int32)


def colour(pairs: np.ndarray, *lengths: np.ndarray) -> list[tuple[np.ndarray, ...]]:
    """Splits constraints into groups that share no particle (greedy colouring), as (pairs, each array of lengths) per group."""
    used: dict[int, int] = {}
    colours = np.empty(len(pairs), dtype=np.int32)
    for k, (a, b) in enumerate(pairs):
        taken = used.get(int(a), 0) | used.get(int(b), 0)
        c = 0
        while taken >> c & 1:
            c += 1
        colours[k] = c
        used[int(a)] = used.get(int(a), 0) | 1 << c
        used[int(b)] = used.get(int(b), 0) | 1 << c
    return [(pairs[colours == c], *(arr[colours == c] for arr in lengths)) for c in range(int(colours.max()) + 1)] if len(pairs) else []


def edge_tables(faces: np.ndarray, verts: np.ndarray, stitch: set[int], orig_lens: dict | None):
    """(edges, rest lengths, starting lengths, bending pairs, bending rest lengths): a seam triangle takes its rest lengths from the pattern, any other edge its starting length."""
    rest: dict[tuple[int, int], float] = {}
    opposite: dict[tuple[int, int], list[tuple[int, bool]]] = {}
    for a, b, c in faces:
        seam = a in stitch or b in stitch or c in stitch
        for i, j, k in ((a, b, c), (b, c, a), (a, c, b)):
            key = (int(min(i, j)), int(max(i, j)))
            length = float(np.linalg.norm(verts[i] - verts[j]))
            if seam and orig_lens is not None and key in orig_lens:
                rest[key] = float(orig_lens[key])
            else:
                rest.setdefault(key, length)
            opposite.setdefault(key, []).append((int(k), seam))
    edges = np.array(list(rest.keys()), dtype=np.int32)
    lengths = np.array(list(rest.values()), dtype=np.float32)
    starts = np.linalg.norm(verts[edges[:, 0]] - verts[edges[:, 1]], axis=1).astype(np.float32)
    bend_pairs, bend_len = [], []
    for opp in opposite.values():
        if len(opp) == 2 and not (opp[0][1] or opp[1][1]):
            p, q = opp[0][0], opp[1][0]
            bend_pairs.append((p, q))
            bend_len.append(float(np.linalg.norm(verts[p] - verts[q])))
    return edges, lengths, starts, np.array(bend_pairs, dtype=np.int32).reshape(-1, 2), np.array(bend_len, dtype=np.float32)


@wp.kernel
def predict(x: wp.array(dtype=wp.vec3), v: wp.array(dtype=wp.vec3), prev: wp.array(dtype=wp.vec3), gravity: float, dt: float, damp: float, vmax: float):
    i = wp.tid()
    vi = v[i] + wp.vec3(0.0, gravity, 0.0) * dt
    vi = vi * wp.exp(-damp * dt)
    speed = wp.length(vi)
    if speed > vmax:
        vi = vi * (vmax / speed)
    prev[i] = x[i]
    x[i] = x[i] + vi * dt
    v[i] = vi


@wp.kernel
def project_pairs(x: wp.array(dtype=wp.vec3), pairs: wp.array2d(dtype=wp.int32), rest: wp.array(dtype=float), stiffness: float):
    """One colour of constraints: no two share a particle, so the corrections are applied in place (Gauss-Seidel across colours)."""
    e = wp.tid()
    a = pairs[e, 0]
    b = pairs[e, 1]
    d = x[a] - x[b]
    length = wp.length(d)
    if length > 1.0e-7:
        corr = d * ((length - rest[e]) / length * 0.5 * stiffness)
        x[a] = x[a] - corr
        x[b] = x[b] + corr


@wp.kernel
def blend(rest: wp.array(dtype=float), first: wp.array(dtype=float), last: wp.array(dtype=float), t: float):
    """Sewing: a seam starts as long as the gap between its panels is and shrinks to the pattern's length."""
    e = wp.tid()
    rest[e] = first[e] + (last[e] - first[e]) * t


@wp.kernel
def apply_corrections(x: wp.array(dtype=wp.vec3), dx: wp.array(dtype=wp.vec3), count: wp.array(dtype=float), relax: float):
    i = wp.tid()
    if count[i] > 0.0:
        x[i] = x[i] + dx[i] / count[i] * relax
    dx[i] = wp.vec3(0.0, 0.0, 0.0)
    count[i] = 0.0


@wp.kernel
def push(v: wp.array(dtype=wp.vec3), index: wp.array(dtype=wp.int32), direction: wp.array(dtype=wp.vec3), dv: float):
    """Turns a collar's part by accelerating its vertices along their own directions."""
    k = wp.tid()
    i = index[k]
    v[i] = v[i] + direction[k] * dv


@wp.kernel
def pin(x: wp.array(dtype=wp.vec3), index: wp.array(dtype=wp.int32), start: wp.array(dtype=float), direction: wp.vec3, target: float, reached: float, strength: float):
    """Holds a vertex along `direction` at its starting value moved `reached` (0 to 1) of the way to `target`."""
    k = wp.tid()
    i = index[k]
    goal = start[k] + (target - start[k]) * reached
    x[i] = x[i] + direction * (goal - wp.dot(x[i], direction)) * strength


@wp.kernel
def repel(
    grid: wp.uint64,
    x: wp.array(dtype=wp.vec3),
    start: wp.array(dtype=wp.vec3),
    group: wp.array(dtype=wp.int32),
    radius: float,
    skip: float,
    dx: wp.array(dtype=wp.vec3),
    count: wp.array(dtype=float),
):
    i = wp.tid()
    p = x[i]
    query = wp.hash_grid_query(grid, p, radius * 2.0)
    j = int(0)  # noqa: UP018  a Warp variable the query writes to, not a literal
    while wp.hash_grid_query_next(query, j):
        if j > i:
            d = p - x[j]
            dist = wp.length(d)
            if dist < radius * 2.0 and dist > 1.0e-7:
                if group[i] != group[j] or wp.length(start[i] - start[j]) > skip:
                    corr = d / dist * (radius * 2.0 - dist) * 0.5
                    wp.atomic_add(dx, i, corr)
                    wp.atomic_add(dx, j, -corr)
                    wp.atomic_add(count, i, 1.0)
                    wp.atomic_add(count, j, 1.0)


@wp.kernel
def body_collide(x: wp.array(dtype=wp.vec3), prev: wp.array(dtype=wp.vec3), mesh: wp.uint64, thickness: float, friction: float, reach: float):
    i = wp.tid()
    p = x[i]
    sign = float(0.0)  # noqa: UP018  Warp variables the query writes to, not literals
    face = int(0)  # noqa: UP018
    u = float(0.0)  # noqa: UP018
    w = float(0.0)  # noqa: UP018
    if wp.mesh_query_point_sign_normal(mesh, p, reach, sign, face, u, w):
        closest = wp.mesh_eval_position(mesh, face, u, w)
        d = p - closest
        dist = wp.length(d)
        if dist > 1.0e-8:
            n = d / dist * sign
            if sign * dist < thickness:
                q = closest + n * thickness
                move = q - prev[i]
                tangent = move - n * wp.dot(move, n)
                x[i] = q - tangent * friction


@wp.kernel
def ground(x: wp.array(dtype=wp.vec3), prev: wp.array(dtype=wp.vec3), level: float, friction: float):
    """The floor: a hem that reaches it rests on it, where it would otherwise hang through the floor and bunch under the feet."""
    i = wp.tid()
    p = x[i]
    if p[1] < level:
        move = p - prev[i]
        x[i] = wp.vec3(prev[i][0] + move[0] * (1.0 - friction), level, prev[i][2] + move[2] * (1.0 - friction))


@wp.kernel
def bound_flare(x: wp.array(dtype=wp.vec3), limit: wp.array(dtype=float), centre_z: float):
    """A hem that rests on the floor is pressed from both panels at once and its corner at the side seam flicks up and out past the pattern's own width (4.3 cm on a
    skirt set): a vertex with a limit (non-negative) is brought back to it round the body's axis, its height left alone."""
    i = wp.tid()
    p = x[i]
    reach = limit[i]
    if reach >= 0.0:
        dz = p[2] - centre_z
        r = wp.sqrt(p[0] * p[0] + dz * dz)
        if r > reach and r > 1.0e-8:
            k = reach / r
            x[i] = wp.vec3(p[0] * k, p[1], centre_z + dz * k)


@wp.kernel
def finish(x: wp.array(dtype=wp.vec3), prev: wp.array(dtype=wp.vec3), v: wp.array(dtype=wp.vec3), dt: float, vmax: float):
    i = wp.tid()
    vi = (x[i] - prev[i]) / dt
    speed = wp.length(vi)
    if speed > vmax:
        vi = vi * (vmax / speed)
    v[i] = vi


def attachments(labels: dict, body: dict) -> list[tuple[list[int], tuple[float, float, float], float, bool]]:
    """(vertices, direction, target, kept) as GarmentCode holds them: the waist at its level, the collars at the neck width, the strapless top under the arm.

    The waist is `kept` for the whole drape, as a belt keeps a skirt or trousers up: released, a long skirt's weight stretches its waist over the hips and it falls to the floor."""
    out = []
    waist = body.get("_waist_level", body["height"] - body["head_l"] - body["waist_line"])
    neck = body["neck_w"] - 2
    rules = {
        "lower_interface": ((0.0, 1.0, 0.0), waist),
        "right_collar": ((1.0, 0.0, 0.0), -neck / 2),
        "left_collar": ((-1.0, 0.0, 0.0), -neck / 2),
        "strapless_top": ((0.0, 1.0, 0.0), body["height"] - body["head_l"] - body["armscye_depth"]),
    }
    for label, (direction, target) in rules.items():
        verts = labels.get(label) or []
        if verts:
            out.append(([int(i) for i in verts], direction, float(target), label == "lower_interface"))
    return out


def collar_turns(labels: dict, verts: np.ndarray, stitch=()) -> list[tuple[np.ndarray, np.ndarray]]:
    """A notched collar as tailored: each lapel folded back over the chest (out to its own side and forward), the back of the collar down and out over the
    neckline. Each part turns on its seams like a hinge: the push grows from nothing at the nearest seam vertex (`stitch`) to full at the free edge, so
    the seams stay on the neckline while the free edge folds over."""
    seams = verts[np.asarray(sorted(stitch), dtype=np.int64)] if len(stitch) else None

    def hinge(idx: np.ndarray) -> np.ndarray:
        if seams is None:
            return np.ones(len(idx))
        near = np.array([np.sqrt(((seams - p) ** 2).sum(1).min()) for p in verts[idx]])
        return near / near.max() if near.max() > 0 else np.ones(len(idx))

    out = []
    lapel = np.asarray(labels.get("lapel") or [], dtype=np.int64)
    if len(lapel):
        dirs = np.stack([np.sign(verts[lapel, 0]), np.zeros(len(lapel)), np.full(len(lapel), 0.5)], 1)
        out.append((lapel, dirs / np.linalg.norm(dirs, axis=1, keepdims=True) * hinge(lapel)[:, None]))
    fall = np.asarray(labels.get("collar_fall") or [], dtype=np.int64)
    if len(fall):
        down = np.array([0.0, -2.0, -1.0]) / np.sqrt(5.0)  # down and back: pushed whole it pulled the neckline off the neck; on the hinge only the free edge goes back
        out.append((fall, down[None, :] * hinge(fall)[:, None]))
    return out


def merge_pieces(pieces: list[dict]) -> dict:
    """One mesh from several garments: seam vertices, pattern lengths and labels with their indices moved past the garments before, and each vertex's garment number."""
    verts, faces, groups, stitch, labels, lens, panels = [], [], [], set(), {}, {}, []
    base = 0
    for number, piece in enumerate(pieces):
        n = len(piece["verts"])
        verts.append(piece["verts"])
        faces.append(piece["faces"] + base)
        groups.append(np.full(n, number, dtype=np.int32))
        panels += piece.get("panels") or [""] * n
        stitch |= {i + base for i in piece["stitch"]}
        for label, idx in (piece["labels"] or {}).items():
            labels.setdefault(label, []).extend(int(i) + base for i in idx or [])
        if piece["lens"] is not None:
            lens.update({(a + base, b + base): v for (a, b), v in piece["lens"].items()})
        base += n
    return {
        "verts": np.concatenate(verts),
        "faces": np.concatenate(faces).astype(np.int32),
        "groups": np.concatenate(groups),
        "panels": np.array(panels, dtype=object),
        "stitch": stitch,
        "labels": labels,
        "lens": lens if any(p["lens"] is not None for p in pieces) else None,
    }


WAIST_CENTRE_LIMIT = 2.0  # cm; a waist further off the body's middle than this is a pattern that is meant to be off it, and stays


def centre_waist(verts: np.ndarray, labels: dict, centre_x: float, limit: float = WAIST_CENTRE_LIMIT) -> np.ndarray:
    """`verts` moved sideways so the middle of the waist (the `lower_interface` vertices, between the two side seams) sits at `centre_x`, the body's middle.

    GarmentCode lays a skirt's back and front panels out at x offsets that leave the waist 0.4 cm off the body's middle; the side seam on the far side then closes
    short and holds its hem corner 4 cm off the floor, while the near side rests on it. Moved by no more than `limit`."""
    ring = labels.get("lower_interface") or []
    if not len(ring):
        return verts
    x = verts[np.asarray(ring, dtype=np.int64), 0]
    move = float(np.clip(centre_x - (x.min() + x.max()) / 2.0, -limit, limit))
    out = verts.copy()
    out[:, 0] += move
    return out


def spread_layers(verts: np.ndarray, groups: np.ndarray, centre_z: float, gap: float = LAYER_GAP) -> np.ndarray:
    """Each outer garment starts `gap` cm outside the garments under it wherever they overlap, so it does not begin inside one (a jacket hem inside a trouser waistband
    hangs on it); where nothing is under it, it stays put."""
    out = verts.copy()
    ybin, tbin = 1.0, np.pi / 30
    ny, nt = 240, 60

    def polar(p):
        radius = np.hypot(p[:, 0], p[:, 2] - centre_z)
        y = np.clip(p[:, 1] / ybin, 0, ny - 1.001)
        t = ((np.arctan2(p[:, 0], p[:, 2] - centre_z) + np.pi) / tbin) % nt
        return radius, y, t

    def smooth(grid):
        """The reach grown by three bins each way, then blurred: a surface that follows it changes smoothly, with no steps a cloth would fold along."""
        for _ in range(3):
            grid = np.maximum.reduce([np.roll(np.roll(grid, dy, axis=0), dt, axis=1) for dy in (-1, 0, 1) for dt in (-1, 0, 1)])
        for _ in range(6):
            grid = (np.roll(grid, 1, axis=0) + 2 * grid + np.roll(grid, -1, axis=0)) / 4
            grid = (np.roll(grid, 1, axis=1) + 2 * grid + np.roll(grid, -1, axis=1)) / 4
        return grid

    def lookup(grid, y, t):
        y0, t0 = y.astype(int), t.astype(int)
        fy, ft = y - y0, t - t0
        t1 = (t0 + 1) % nt
        return grid[y0, t0] * (1 - fy) * (1 - ft) + grid[y0 + 1, t0] * fy * (1 - ft) + grid[y0, t1] * (1 - fy) * ft + grid[y0 + 1, t1] * fy * ft

    for g in range(1, int(groups.max()) + 1 if len(groups) else 1):
        inner = out[groups < g]
        sel = np.flatnonzero(groups == g)
        if not len(inner) or not len(sel):
            continue
        r_in, y_in, t_in = polar(inner)
        reach = np.zeros((ny, nt))
        np.maximum.at(reach, (y_in.astype(int), t_in.astype(int)), r_in)
        near = smooth(reach)
        r, y, t = polar(out[sel])
        push = np.maximum(lookup(near, y, t) + gap - r, 0.0)
        radial = out[sel][:, [0, 2]] - np.array([0.0, centre_z])
        norm = np.maximum(np.linalg.norm(radial, axis=1, keepdims=True), 1e-6)
        out[np.ix_(sel, [0, 2])] += radial / norm * push[:, None]
    return out


def clear_floor(verts: np.ndarray, groups: np.ndarray, floor: float, pivot: float, clearance: float = GROUND_THICKNESS + 0.5) -> np.ndarray:
    """Squeezes a garment whose lowest point starts closer than `clearance` to the floor up, below `pivot` (the waist) only, to `clearance` above it.

    A hem pushed up by the floor rolls into a bunch."""
    out = verts.copy()
    for g in range(int(groups.max()) + 1 if len(groups) else 0):
        sel = groups == g
        low = float(out[sel][:, 1].min())
        target = floor + clearance
        if low >= target or low >= pivot:
            continue
        scale = (pivot - target) / (pivot - low)
        below = sel & (out[:, 1] < pivot)
        out[below, 1] = pivot - (pivot - out[below, 1]) * scale
    return out


OPENINGS = ("sleeve", "collar", "cuff", "lapel")  # panels that are not the garment's body
END_BAND = 2.5  # cm above the lowest point of a free end, the vertices that count as that end


def hull_perimeter(points: np.ndarray) -> float:
    """Length of the convex outline of 2D points, cm."""
    p = np.unique(np.round(points, 3), axis=0)
    if len(p) < 3:
        return 0.0
    p = p[np.lexsort((p[:, 1], p[:, 0]))]

    def chain(pts):
        out: list = []
        for q in pts:
            while len(out) >= 2 and (out[-1][0] - out[-2][0]) * (q[1] - out[-2][1]) - (out[-1][1] - out[-2][1]) * (q[0] - out[-2][0]) <= 0:
                out.pop()
            out.append(q)
        return out

    hull = chain(p)[:-1] + chain(p[::-1])[:-1]
    ring = np.array(hull)
    return float(np.linalg.norm(ring - np.roll(ring, 1, axis=0), axis=1).sum())


GIRTH_BAND = 1.0  # cm above and below the hem's height, the slice of what the garment goes over
ARM_REACH = 12.0  # cm from the sleeve's axis, the arm and no other part of the body
TORSO_REACH = 30.0  # cm either side of the middle; further out are arms


HAND_SHARE = 0.108  # of the body's height, wrist crease to fingertip


def sleeve_end(start: np.ndarray, final: np.ndarray, sleeve: np.ndarray, cuff: np.ndarray, body_v: np.ndarray | None) -> dict[str, float]:
    """One side's sleeve (`sleeve` its panels, `cuff` its cuff band's): `cuff` how far the sleeve's lowest band moved along the sleeve toward the shoulder,
    `cuff_girth` the arm's outline where the sleeve ends and `cuff_wrist` how far the sleeve stops short of the wrist (negative past it), cm.

    The arm's direction is the draped sleeve's longest extent; the hand is `HAND_SHARE` of the body's height back from the fingertip."""
    band = sleeve & (start[:, 1] < start[sleeve, 1].min() + END_BAND)
    top = sleeve & (start[:, 1] > start[sleeve, 1].max() - END_BAND)
    axis = start[top].mean(0) - start[band].mean(0)
    axis /= max(float(np.linalg.norm(axis)), 1e-9)
    out = {"cuff": float((final[band].mean(0) - start[band].mean(0)) @ axis)}
    cloth = final[sleeve | cuff]
    if body_v is None or len(cloth) < 3:
        return out
    centred = cloth - cloth.mean(0)
    reach = np.linalg.svd(centred, full_matrices=False)[2][0]
    side = np.sign(cloth[:, 0].mean()) or 1.0
    if reach[0] * side < 0:
        reach = -reach  # shoulder to hand
    along_cloth = cloth @ reach
    end = float(along_cloth.max())
    centre = cloth[along_cloth > end - END_BAND].mean(0)
    along = (body_v - centre) @ reach
    radial = body_v - centre - along[:, None] * reach
    arm = body_v[(np.abs(along) < GIRTH_BAND) & (np.linalg.norm(radial, axis=1) < ARM_REACH)]
    if len(arm) > 8:
        across = np.cross(reach, [0.0, 0.0, 1.0] if abs(reach[2]) < 0.9 else [1.0, 0.0, 0.0])
        across /= np.linalg.norm(across)
        plane = np.stack([(arm - centre) @ across, (arm - centre) @ np.cross(reach, across)], 1)
        out["cuff_girth"] = hull_perimeter(plane)
    mid = cloth.mean(0)
    along_arm = (body_v - mid) @ reach
    off_axis = np.linalg.norm(body_v - mid - along_arm[:, None] * reach, axis=1)
    hand = body_v[(np.sign(body_v[:, 0]) == side) & (off_axis < ARM_REACH)]  # the arm and hand only: a foot reaches further down the same direction
    tip = float((hand @ reach).max()) if len(hand) else end
    out["cuff_wrist"] = tip - HAND_SHARE * float(np.ptp(body_v[:, 1])) - end
    return out


def free_ends(
    start: np.ndarray,
    final: np.ndarray,
    panels: np.ndarray,
    groups: np.ndarray,
    names: list[str],
    body_v: np.ndarray | None = None,
    hem_at: dict[str, float] | None = None,
    floor: float = 0.0,
) -> dict[str, dict[str, float]]:
    """Where each garment's free ends ended against where its box mesh put them, cm.

    `hem` is how far the lowest band of the body panels rose, straight up (positive is shorter than drafted), `hem_y` where that band started and `girth` the
    outline of the body and the garments under this one at `hem_at` (default `hem_y`): a hem narrower than that cannot reach it and hangs up on the hips.
    `hem_floor` is how high that band ended above the floor.
    `cuff`, `cuff_girth` and `cuff_wrist` are each sleeve's (`sleeve_end`), the left and right averaged.
    A drape wraps the cloth over bust and shoulder, sleeves bunch while they are sewn and a hem stops where the body is as wide as it, so an end sits
    higher than the pattern's length says."""
    out: dict[str, dict[str, float]] = {}
    for g, name in enumerate(names):
        mine = (groups == g) & (panels != "")
        sleeve = np.array(["sleeve" in p and "cuff" not in p for p in panels]) & mine
        body = mine & ~np.array([any(w in p for w in OPENINGS) for p in panels])
        ends: dict[str, float] = {}
        if body.any():
            band = body & (start[:, 1] < start[body, 1].min() + END_BAND)
            ends["hem"] = float(np.median(final[band, 1]) - np.median(start[band, 1]))
            ends["hem_y"] = float(np.median(start[band, 1]))
            ends["hem_floor"] = float(np.median(final[band, 1])) - floor
            if body_v is not None:
                y = (hem_at or {}).get(name, ends["hem_y"])
                under = [body_v] + [final[groups == h] for h in range(g)]
                slab = np.concatenate(under)
                slab = slab[(np.abs(slab[:, 1] - y) < GIRTH_BAND) & (np.abs(slab[:, 0]) < TORSO_REACH)]
                ends["girth"] = hull_perimeter(slab[:, [0, 2]])
        cuff = np.array(["cuff" in p for p in panels]) & mine
        sides = [np.array([side in p for p in panels]) for side in ("left", "right")]
        sides = [side for side in sides if (side & sleeve).any()] or ([np.ones(len(panels), dtype=bool)] if sleeve.any() else [])
        cuffs = [sleeve_end(start, final, sleeve & side, cuff & side, body_v) for side in sides]
        for key in ("cuff", "cuff_girth", "cuff_wrist"):
            values = [c[key] for c in cuffs if key in c]
            if values:
                ends[key] = float(np.mean(values))
        out[name] = {k: round(v, 2) for k, v in ends.items()}
    return out


def flare_limits(rest_v: np.ndarray, centre_z: float, floor: float, band: float = FLARE_BAND, allowance: float = FLARE_ALLOWANCE) -> np.ndarray:
    """The furthest each vertex may sit from the body's axis (x = 0, z = `centre_z`): its radius in the box mesh `rest_v` plus `allowance`.

    -1 (no limit) above `band` cm over the floor."""
    radius = np.hypot(rest_v[:, 0], rest_v[:, 2] - centre_z)
    return np.where(rest_v[:, 1] < floor + band, radius + allowance, -1.0).astype(np.float32)


def simulate(
    cloth_v,
    faces,
    body_v,
    body_f,
    stitch,
    orig_lens,
    holds,
    steps: int,
    every: int = 0,
    device=None,
    log=print,
    floor: float = 0.0,
    groups=None,
    rest_v=None,
    stiff=None,
    turns=None,
):
    """Frames (the box position, every `every`-th frame, the last) and the number of frames run; stops early once the cloth has settled.

    Rest lengths come from `rest_v` (the box mesh, the pattern laid flat) when given, so a start moved off the box (layers spread, a long hem squeezed off the floor)
    eases back to the pattern's own lengths while the seams close instead of keeping the moved shape. Bending pairs whose vertices are all `stiff` bend at
    `COLLAR_BEND_STIFFNESS`. `turns` are (vertices, a direction for each, scaled by its share of the push): a collar's parts pushed over their seams into place (`collar_turns`)."""
    device = device or wp.get_preferred_device()
    n = len(cloth_v)
    edges, lengths, _, bend_pairs, bend_len = edge_tables(faces, cloth_v if rest_v is None else rest_v, stitch, orig_lens)
    starts = np.linalg.norm(cloth_v[edges[:, 0]] - cloth_v[edges[:, 1]], axis=1).astype(np.float32)
    firm = np.zeros(len(bend_pairs), dtype=bool) if stiff is None else np.asarray(stiff, dtype=bool)[bend_pairs].all(1) if len(bend_pairs) else np.zeros(0, dtype=bool)
    x = wp.array(cloth_v.astype(np.float32), dtype=wp.vec3, device=device)
    start = wp.array(cloth_v.astype(np.float32), dtype=wp.vec3, device=device)
    group = wp.array(np.zeros(n, dtype=np.int32) if groups is None else np.asarray(groups, dtype=np.int32), dtype=wp.int32, device=device)
    v = wp.zeros(n, dtype=wp.vec3, device=device)
    prev = wp.zeros(n, dtype=wp.vec3, device=device)
    dx = wp.zeros(n, dtype=wp.vec3, device=device)
    count = wp.zeros(n, dtype=float, device=device)
    edge_groups = [
        (
            wp.array(p, dtype=wp.int32, device=device),
            wp.array(s0, dtype=float, device=device),
            wp.array(s0, dtype=float, device=device),
            wp.array(r, dtype=float, device=device),
            len(p),
        )
        for p, r, s0 in colour(edges, lengths, starts)
    ]  # pairs, rest in use, rest at the start, rest at the end, size
    bend_groups = [
        (wp.array(p, dtype=wp.int32, device=device), wp.array(r, dtype=float, device=device), len(p), stiffness)
        for mask, stiffness in ((~firm, BEND_STIFFNESS), (firm, COLLAR_BEND_STIFFNESS))
        for p, r in colour(bend_pairs[mask], bend_len[mask])
    ]
    body = wp.Mesh(points=wp.array(body_v.astype(np.float32), dtype=wp.vec3, device=device), indices=wp.array(body_f.astype(np.int32).reshape(-1), dtype=wp.int32, device=device))
    grid = wp.HashGrid(128, 128, 128, device=device)
    pins = [
        (
            wp.array(np.asarray(idx, dtype=np.int32), dtype=wp.int32, device=device),
            wp.array((cloth_v[np.asarray(idx, dtype=np.int64)] @ np.asarray(direction)).astype(np.float32), dtype=float, device=device),
            wp.vec3(*direction),
            target,
            len(hold) > 3 and hold[3],
        )
        for hold in holds
        for idx, direction, target in [hold[:3]]
    ]
    turning = [
        (wp.array(np.asarray(idx, dtype=np.int32), dtype=wp.int32, device=device), wp.array(np.asarray(dirs, dtype=np.float32), dtype=wp.vec3, device=device), len(idx))
        for idx, dirs in (turns or [])
        if len(idx)
    ]
    centre_z = float(body_v[:, 2].mean())
    limit = wp.array(flare_limits(cloth_v if rest_v is None else rest_v, centre_z, floor), dtype=float, device=device)
    dt = 1.0 / FPS / SUBSTEPS
    frames = [cloth_v.astype(np.float32)]
    calm = 0
    last = cloth_v.astype(np.float32)
    frame = 0
    for frame in range(steps):
        gravity = GRAVITY * min(1.0, max(0.0, (frame - ZERO_GRAVITY_FRAMES) / GRAVITY_RAMP_FRAMES))
        if frame <= SEW_FRAMES:
            t = frame / SEW_FRAMES
            for _, rest, first, target, size in edge_groups:
                wp.launch(blend, dim=size, inputs=[rest, first, target, t * t * (3.0 - 2.0 * t)], device=device)
        hold = 0.0 if frame >= HOLD_FRAMES + RELEASE_FRAMES else (1.0 if frame < HOLD_FRAMES else 1.0 - (frame - HOLD_FRAMES) / RELEASE_FRAMES)
        for _ in range(SUBSTEPS):
            if SEW_FRAMES <= frame < HOLD_FRAMES:
                for index, dirs, size in turning:
                    wp.launch(push, dim=size, inputs=[v, index, dirs, TURN_ACCEL * dt], device=device)
            wp.launch(predict, dim=n, inputs=[x, v, prev, gravity, dt, DAMPING, MAX_SPEED], device=device)
            for _ in range(ITERATIONS):
                for pairs, rest, _, _, size in edge_groups:
                    wp.launch(project_pairs, dim=size, inputs=[x, pairs, rest, EDGE_STIFFNESS], device=device)
                for pairs, rest, size, stiffness in bend_groups:
                    wp.launch(project_pairs, dim=size, inputs=[x, pairs, rest, stiffness], device=device)
            reached = min(1.0, frame / PIN_RAMP_FRAMES)
            reached = reached * reached * (3.0 - 2.0 * reached)
            for index, start_value, direction, target, kept in pins:
                if hold > 0.0 or kept:
                    wp.launch(pin, dim=len(index), inputs=[x, index, start_value, direction, target, reached, PIN_STRENGTH * (1.0 if kept else hold)], device=device)
            grid.build(x, SELF_RADIUS * 2.0)
            wp.launch(repel, dim=n, inputs=[grid.id, x, start, group, SELF_RADIUS, SELF_SKIP, dx, count], device=device)
            wp.launch(apply_corrections, dim=n, inputs=[x, dx, count, 1.0], device=device)
            wp.launch(body_collide, dim=n, inputs=[x, prev, body.id, BODY_THICKNESS, BODY_FRICTION, 30.0], device=device)
            wp.launch(ground, dim=n, inputs=[x, prev, floor + GROUND_THICKNESS, GROUND_FRICTION], device=device)
            wp.launch(bound_flare, dim=n, inputs=[x, limit, centre_z], device=device)
            wp.launch(finish, dim=n, inputs=[x, prev, v, dt, MAX_SPEED], device=device)
        if frame % 10 == 9:
            now = x.numpy()
            if not np.isfinite(now).all():
                raise FloatingPointError("the drape blew up")
            moved = float(np.abs(now - last).max()) / 10
            last = now
            calm = calm + 10 if moved < STATIC_SPEED and frame > HOLD_FRAMES + RELEASE_FRAMES else 0
            if frame % 100 == 99:
                log(f" [frame {frame + 1}/{steps} moved {moved:.4f} cm/frame]")
            if calm >= STATIC_FRAMES:
                break
        if every > 0 and frame % every == every - 1:
            frames.append(x.numpy().astype(np.float32))
    final = x.numpy().astype(np.float32)
    if not np.isfinite(final).all():
        raise FloatingPointError("the drape blew up")
    frames.append(final)
    return np.stack(frames), frame + 1


def load_piece(folder: Path, shift: float) -> dict:
    name = folder.name
    verts, faces = read_obj(folder / f"{name}_boxmesh.obj")
    verts[:, 1] += shift
    stitch = set()
    panels = []
    for i, line in enumerate((folder / f"{name}_sim_segmentation.txt").read_text().splitlines()):
        label = line.split(",")[0]
        panels.append("" if label.startswith("stitch") else label)
        if label.startswith("stitch"):
            stitch.add(i)
    lens_path = folder / f"{name}_orig_lens.pickle"
    lens = pickle.loads(lens_path.read_bytes()) if lens_path.exists() else None  # noqa: S301  written by garment_box.py in the same job
    labels = yaml.safe_load((folder / f"{name}_vertex_labels.yaml").read_text()) or {}
    return {"verts": verts, "faces": faces, "stitch": stitch, "lens": lens, "labels": labels, "panels": panels}


def main(argv=None) -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("box")
    ap.add_argument("name")
    ap.add_argument("body_root")
    ap.add_argument("body")
    ap.add_argument("out")
    ap.add_argument("--steps", type=int, default=1000)
    ap.add_argument("--every", type=int, default=0)
    ap.add_argument("--hem-at", default="", help="name=y,... heights to read the girth under each garment at, instead of where its hem starts")
    a = ap.parse_args(argv)
    t0 = time.time()
    system = json.loads((Path(a.body_root) / "system.json").read_text())
    bodies = Path(system["bodies_default_path"])
    body_v, body_f = read_obj(bodies / f"{a.body}.obj")
    body_v = body_v * 100.0  # metres to cm
    body_info = yaml.safe_load((bodies / f"{a.body}.yaml").read_text())["body"]
    shift = float(-body_v[:, 1].min()) if body_v[:, 1].min() < 0 else 0.0
    body_v[:, 1] += shift
    merged = merge_pieces([load_piece(Path(a.box) / name, shift) for name in a.name.split(",")])
    merged["verts"] = centre_waist(merged["verts"], merged["labels"], float(body_v[:, 0].mean()))
    floor = float(body_v[:, 1].min())
    waist = body_info.get("_waist_level", body_info["height"] - body_info["head_l"] - body_info["waist_line"])
    cloth_v = spread_layers(merged["verts"], merged["groups"], float(body_v[:, 2].mean()))
    cloth_v = clear_floor(cloth_v, merged["groups"], floor, float(waist))
    frames, ran = simulate(
        cloth_v,
        merged["faces"],
        body_v,
        body_f,
        merged["stitch"],
        merged["lens"],
        attachments(merged["labels"], body_info),
        a.steps,
        a.every,
        floor=floor,
        groups=merged["groups"],
        rest_v=merged["verts"],
        stiff=np.array([any(w in p for w in STIFF_PANELS) for p in merged["panels"]]),
        turns=collar_turns(merged["labels"], cloth_v, merged["stitch"]),
    )
    np.savez_compressed(
        a.out,
        frames=frames,
        faces=merged["faces"].astype(np.int32),
        body_v=body_v.astype(np.float32),
        body_f=body_f.astype(np.int32),
        frame_s=np.full(ran, (time.time() - t0) / max(ran, 1), dtype=np.float32),
    )
    hem_at = {k: float(v) for k, v in (item.split("=") for item in a.hem_at.split(",") if item)}
    ends = free_ends(cloth_v, frames[-1], merged["panels"], merged["groups"], a.name.split(","), body_v, hem_at, floor)
    print(
        "RESULT",
        json.dumps({"name": a.name, "wall_s": round(time.time() - t0, 1), "frames": len(frames), "sim_frames": ran, "device": str(wp.get_preferred_device()), "ends": ends}),
    )


if __name__ == "__main__":
    main()
