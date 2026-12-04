"""Underwear as real garment meshes: the body surface clipped along smooth boundaries, lifted off the skin, with a knit fabric tile.

Briefs for everyone (a high-cut brief on female bodies, trunks on male bodies) and a bandeau top on female bodies. The meshes
follow the body exactly, so they fit any shape; the clip line is where a smooth function of position crosses zero.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .body import BodyGeometry, vertex_normals
from .noise import smoothstep
from .params import UNDERWEAR_COLOURS, BodyParams

FABRIC_SRGB = UNDERWEAR_COLOURS["ivory"]
TILE_METRES = 0.02  # one knit tile covers 2 cm square


@dataclass
class Garment:
    name: str
    positions: np.ndarray  # (V, 3) one vertex per face corner
    normals: np.ndarray
    uv: np.ndarray
    faces: np.ndarray  # (F, 3)
    hem: np.ndarray | None = None  # (V,) 1 on the open fabric, falling towards the cut edge (the folded hem)


def clip_mesh(
    vertices: np.ndarray, faces: np.ndarray, f: np.ndarray, attrs: dict[str, np.ndarray] | None = None
) -> tuple[np.ndarray, np.ndarray, dict[str, np.ndarray], np.ndarray]:
    """Keep the part of the mesh where f >= 0. Returns vertices, faces, interpolated attrs and f at the new vertices."""
    attrs = attrs or {}
    fv = f[faces]
    inside = fv >= 0
    count = inside.sum(axis=1)
    keep_full = faces[count == 3]
    new_verts = [vertices]
    new_f = [f]
    new_attrs = {k: [v] for k, v in attrs.items()}
    edge_index: dict[tuple[int, int], int] = {}
    next_id = len(vertices)
    out_faces = [keep_full]

    def cut(a: np.ndarray, b: np.ndarray) -> np.ndarray:
        nonlocal next_id
        ids = np.empty(len(a), dtype=np.int64)
        lo, hi = np.minimum(a, b), np.maximum(a, b)
        keys = lo.astype(np.int64) * (len(vertices) + 1) + hi
        uniq, first, inv = np.unique(keys, return_index=True, return_inverse=True)
        unknown = [i for i, k in enumerate(uniq) if int(k) not in edge_index]
        if unknown:
            sel = first[unknown]
            pa, pb = a[sel], b[sel]
            fa, fb = f[pa], f[pb]
            t = (fa / (fa - fb))[:, None]
            new_verts.append(vertices[pa] * (1 - t) + vertices[pb] * t)
            new_f.append(np.zeros(len(sel)))
            for k, v in attrs.items():
                new_attrs[k].append(v[pa] * (1 - t) + v[pb] * t)
            for j, u in enumerate(unknown):
                edge_index[int(uniq[u])] = next_id + j
            next_id += len(sel)
        table = np.array([edge_index[int(k)] for k in uniq])
        ids[:] = table[inv]
        return ids

    # one vertex inside: a triangle; two inside: a quad (two triangles)
    one = faces[count == 1]
    if len(one):
        ins = inside[count == 1]
        order = np.argsort(~ins, axis=1, kind="stable")  # inside vertex first
        rows = np.arange(len(one))[:, None]
        v = one[rows, order]
        e1, e2 = cut(v[:, 0], v[:, 1]), cut(v[:, 0], v[:, 2])
        out_faces.append(np.stack([v[:, 0], e1, e2], axis=1))
    two = faces[count == 2]
    if len(two):
        ins = inside[count == 2]
        order = np.argsort(ins, axis=1, kind="stable")  # outside vertex first
        rows = np.arange(len(two))[:, None]
        v = two[rows, order]
        e1, e2 = cut(v[:, 0], v[:, 1]), cut(v[:, 0], v[:, 2])
        out_faces.append(np.stack([v[:, 1], v[:, 2], e2], axis=1))
        out_faces.append(np.stack([v[:, 1], e2, e1], axis=1))
    all_faces = np.concatenate(out_faces) if out_faces else np.zeros((0, 3), dtype=np.int64)
    verts = np.concatenate(new_verts)
    ff = np.concatenate(new_f)
    ff[: len(vertices)] = f
    cut_attrs = {k: np.concatenate(v) for k, v in new_attrs.items()}
    return verts, all_faces, cut_attrs, ff


def _compact(verts: np.ndarray, faces: np.ndarray, *arrays: np.ndarray):
    used = np.unique(faces)
    remap = -np.ones(len(verts), dtype=np.int64)
    remap[used] = np.arange(len(used))
    return (verts[used], remap[faces], *[a[used] for a in arrays])


def _corner_mesh(p: np.ndarray, n: np.ndarray, faces: np.ndarray, centre_z: float, edge: np.ndarray) -> Garment:
    """One vertex per face corner with cylindrical knit UVs that stay continuous across the angle seam."""
    ang = np.arctan2(p[:, 0], p[:, 2] - centre_z)
    a = ang[faces]
    ref = a[:, :1]
    a = np.where(a - ref > np.pi, a - 2 * np.pi, np.where(a - ref < -np.pi, a + 2 * np.pi, a))
    radius = 0.16
    u = a * radius / TILE_METRES
    v = p[faces][..., 1] / TILE_METRES
    pos = p[faces].reshape(-1, 3)
    nrm = n[faces].reshape(-1, 3)
    uv = np.stack([u.reshape(-1), v.reshape(-1)], axis=1)
    hem = 0.80 + 0.20 * smoothstep(0.0, 0.016, edge[faces].reshape(-1))
    # weld corners that share a position and a UV: only the angle seam keeps its duplicates
    key = np.concatenate([np.round(faces.reshape(-1, 1) * 1.0), np.round(uv * 1e3)], axis=1)
    _, first, inverse = np.unique(key, axis=0, return_index=True, return_inverse=True)
    idx = inverse.reshape(-1, 3)
    return Garment("", pos[first], nrm[first], uv[first], idx, hem[first].astype(np.float32))


def subdivide(vertices: np.ndarray, faces: np.ndarray, normals: np.ndarray, rounds: int = 1) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Split every triangle in four at its edge midpoints (the surface does not move), so a clip line follows its function closely."""
    for _ in range(rounds):
        edges = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
        uniq, inv = np.unique(edges, axis=0, return_inverse=True)
        mid = len(vertices)
        vertices = np.concatenate([vertices, 0.5 * (vertices[uniq[:, 0]] + vertices[uniq[:, 1]])])
        normals = np.concatenate([normals, 0.5 * (normals[uniq[:, 0]] + normals[uniq[:, 1]])])
        count = len(faces)
        m01, m12, m20 = (mid + inv[i * count : (i + 1) * count] for i in range(3))
        a, b, c = faces[:, 0], faces[:, 1], faces[:, 2]
        faces = np.concatenate([np.stack([a, m01, m20], 1), np.stack([m01, b, m12], 1), np.stack([m20, m12, c], 1), np.stack([m01, m12, m20], 1)])
    return vertices, faces, normals


def conform(vertices: np.ndarray, normals: np.ndarray, coarse: np.ndarray, refined: np.ndarray, rounds: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Split the coarse faces that touch a `subdivide`d edge so that every vertex on that edge is shared (no T-junction pinholes)."""
    scale = 1e7
    used = np.unique(refined)
    lookup = {tuple(k): int(i) for k, i in zip(np.round(vertices[used] * scale).astype(np.int64), used, strict=True)}
    steps = [k / 2**rounds for k in range(1, 2**rounds)]

    def along(p: int, q: int) -> list[int]:
        found = []
        for t in steps:
            hit = lookup.get(tuple(np.round((vertices[p] + (vertices[q] - vertices[p]) * t) * scale).astype(np.int64)))
            if hit is not None:
                found.append(hit)
        return found

    keep, extra = [], []
    new_vertices, new_normals = [], []
    for face in coarse:
        a, b, c = (int(i) for i in face)
        ring: list[int] = []
        for p, q in ((a, b), (b, c), (c, a)):
            ring.append(p)
            ring.extend(along(p, q))
        if len(ring) == 3:
            keep.append(face)
            continue
        centre = len(vertices) + len(new_vertices)
        new_vertices.append(vertices[[a, b, c]].mean(axis=0))
        new_normals.append(normals[[a, b, c]].mean(axis=0))
        extra.extend([centre, ring[i], ring[(i + 1) % len(ring)]] for i in range(len(ring)))
    if new_vertices:
        vertices = np.concatenate([vertices, np.array(new_vertices)])
        normals = np.concatenate([normals, np.array(new_normals)])
    faces = np.concatenate([refined, np.array(keep, dtype=refined.dtype).reshape(-1, 3), np.array(extra, dtype=refined.dtype).reshape(-1, 3)])
    return vertices, faces, normals


def build_garments(geom: BodyGeometry, rings: dict, params: BodyParams) -> list[Garment]:
    from .rings import _crotch_height

    faces = geom.faces[geom.part != 1]
    verts = geom.vertices
    normals = vertex_normals(verts, faces)
    height = float(verts[:, 1].max())
    crotch_y = _crotch_height(verts, faces, height)
    female = params.gender >= 0.5
    centre_z = float(geom.bone_heads["pelvis.L"][2])
    reach = float(np.abs(rings["hip"].loop[:, 0]).max()) + 0.05  # the hands hang at hip height in the A-pose and stay bare
    chest = rings["chest"]
    c_y = float(chest.loop[:, 1].mean())
    torso_half = float(np.abs(chest.loop[:, 0]).max()) + 0.004

    def briefs_field(v: np.ndarray) -> np.ndarray:
        x, y, z = v[:, 0], v[:, 1], v[:, 2]
        front = smoothstep(-0.01, 0.04, z - centre_z)
        ax = np.abs(x)
        if female:
            top = crotch_y + 0.078 * height - 0.026 * front * np.exp(-((x / 0.10) ** 2))
            leg_line = crotch_y - 0.012 + 1.22 * np.clip(ax - 0.018, 0.0, None) - 0.032 * (1.0 - front)
            f_leg = y - leg_line
        else:
            top = crotch_y + 0.088 * height - 0.022 * front * np.exp(-((x / 0.10) ** 2))
            hem = crotch_y - 0.088 + 0.010 * np.exp(-((ax / 0.06) ** 2)) - 0.012 * (1.0 - front)
            f_leg = y - hem
        return np.minimum.reduce([f_leg, top - y, reach - ax])

    def band_field(v: np.ndarray) -> np.ndarray:
        x, y, z = v[:, 0], v[:, 1], v[:, 2]
        front = smoothstep(-0.01, 0.04, z - centre_z)
        lo = c_y - 0.056 * height + 0.012 * front * np.exp(-((x / 0.07) ** 2))
        return np.minimum.reduce([y - lo, c_y + 0.038 * height - y, torso_half - np.abs(x)])

    band = 0.012
    pieces = [("briefs", briefs_field)]
    if female:
        pieces.append(("bandeau", band_field))
    garments: list[Garment] = []
    for name, field in pieces:
        # only the faces near the clip line are refined; edge midpoints lie on the old edges, so no cracks open
        f0 = field(verts)[faces]
        near = (f0.min(axis=1) < band) & (f0.max(axis=1) > -band)
        sv, sf_near, sn = subdivide(verts, faces[near], normals, rounds=2)
        sv, sf, sn = conform(sv, sn, faces[~near], sf_near, rounds=2)
        cv, cf, attrs, ff = clip_mesh(sv, sf, field(sv), {"normal": sn})
        cv, cf, n, ff = _compact(cv, cf, attrs["normal"], ff)
        n = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        tri = cv[cf]
        fn = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
        flip = np.einsum("ij,ij->i", fn, n[cf].mean(axis=1)) < 0
        cf[flip] = cf[flip][:, ::-1]
        edge = 1.0 - smoothstep(0.0, 0.012, ff)
        lift = 0.0024 + 0.0008 * edge
        cv = cv + n * lift[:, None]
        g = _corner_mesh(cv, n, cf, centre_z, ff)
        g.name = name
        garments.append(g)
    return garments


def knit_tile(size: int = 256, colour_srgb: tuple[int, int, int] = FABRIC_SRGB, seed: int = 3) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Tileable cotton-jersey knit: albedo (uint8 sRGB), tangent-space normal (uint8) and occlusion-roughness-metal (uint8)."""
    rng = np.random.default_rng(seed)
    wales, courses = 16, 20
    yy, xx = np.meshgrid((np.arange(size) + 0.5) / size, (np.arange(size) + 0.5) / size, indexing="ij")
    gx = xx * wales
    gy = yy * courses
    fy = gy - np.floor(gy)
    # each stitch is a V of two slanted legs; the rows interlock by half a wale
    shift = (np.floor(gy) % 2) * 0.5
    fxs = (gx + shift) - np.floor(gx + shift)
    left = 0.28 + 0.2 * fy
    right = 0.72 - 0.2 * fy
    width = 0.17
    leg = np.maximum(np.exp(-(((fxs - left) / width) ** 2)), np.exp(-(((fxs - right) / width) ** 2)))
    h = leg * (0.55 + 0.45 * np.sin(np.pi * fy) ** 0.7)

    # periodic fibre noise so the tile stays seamless
    def periodic_noise(freq: int, amp: float) -> np.ndarray:
        phase = rng.random((4,)) * 2 * np.pi
        return amp * (
            np.sin(2 * np.pi * freq * xx + phase[0]) * np.sin(2 * np.pi * (freq + 3) * yy + phase[1])
            + np.sin(2 * np.pi * (freq + 5) * (xx + yy) + phase[2]) * np.sin(2 * np.pi * (freq * 2) * (xx - yy) + phase[3])
        )

    fuzz = periodic_noise(37, 0.12) + periodic_noise(61, 0.08)
    h = np.clip(h + fuzz * 0.5, 0.0, 1.4)
    gxn = np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)
    gyn = np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)
    strength = 2.2
    nx, ny = -gxn * strength, gyn * strength
    nz = np.ones_like(nx)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    normal = np.stack([nx * inv, ny * inv, nz * inv], axis=-1)
    normal_img = ((normal * 0.5 + 0.5) * 255.0 + 0.5).astype(np.uint8)
    base = np.array(colour_srgb, dtype=np.float32) / 255.0
    shade = 0.80 + 0.22 * np.clip(h, 0, 1.2) + 0.03 * fuzz
    albedo = np.clip(base[None, None, :] * shade[..., None], 0, 1)
    albedo_img = (albedo * 255.0 + 0.5).astype(np.uint8)
    occl = np.clip(0.78 + 0.28 * np.clip(h, 0, 1), 0, 1)
    rough = np.full_like(h, 0.88)
    orm = np.stack([occl, rough, np.zeros_like(h)], axis=-1)
    orm_img = (np.clip(orm, 0, 1) * 255.0 + 0.5).astype(np.uint8)
    return albedo_img, normal_img, orm_img
