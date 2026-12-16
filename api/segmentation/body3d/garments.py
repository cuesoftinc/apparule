"""Clothes as real garment meshes: the body surface clipped along smooth boundaries, lifted off the skin, with a jersey fabric tile.

Every body wears a fitted short-sleeve t-shirt and mid-thigh shorts. The meshes follow the body, so they fit any shape; the clip
line is where a smooth function of position crosses zero, and the cloth bridges small hollows instead of clinging to them.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .body import BodyGeometry, vertex_normals
from .noise import smoothstep
from .params import CLOTHING_COLOURS, BodyParams

FABRIC_SRGB = CLOTHING_COLOURS["grey"]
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


def _axis_mapping(p: np.ndarray, origin: np.ndarray, axis: np.ndarray, mirror: bool) -> tuple[np.ndarray, np.ndarray]:
    """Angle round an axis and distance along it, for knit UVs that follow a limb; mirror folds the left and right limbs together."""
    q = p.copy()
    if mirror:
        q[:, 0] = np.abs(q[:, 0])
    rel = q - origin
    along = rel @ axis
    perp = rel - along[:, None] * axis
    e1 = np.array([0.0, 0.0, 1.0]) - axis * axis[2]
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(axis, e1)
    return np.arctan2(perp @ e2, perp @ e1), along


def _corner_mesh(
    p: np.ndarray, n: np.ndarray, faces: np.ndarray, centre_z: float, edge: np.ndarray, limbs: list[tuple[np.ndarray, np.ndarray, np.ndarray, float]] | None = None
) -> Garment:
    """One vertex per face corner with cylindrical knit UVs that stay continuous across the angle seam.

    The trunk is mapped round the vertical axis; each limb (a face mask, an origin, an axis and a radius) is mapped round its own
    axis so the weave keeps its size on sleeves and legs. Faces on a mapping border keep their own corners, so that border is a seam.
    """
    a = np.arctan2(p[:, 0], p[:, 2] - centre_z)[faces]
    v = p[faces][..., 1] / TILE_METRES
    radius = np.full(len(faces), 0.16)
    for mask, origin, axis, limb_radius in limbs or []:
        limb_ang, limb_along = _axis_mapping(p, origin, axis, mirror=True)
        a = np.where(mask[:, None], limb_ang[faces], a)
        v = np.where(mask[:, None], limb_along[faces] / TILE_METRES, v)
        radius = np.where(mask, limb_radius, radius)
    ref = a[:, :1]
    a = np.where(a - ref > np.pi, a - 2 * np.pi, np.where(a - ref < -np.pi, a + 2 * np.pi, a))
    u = a * radius[:, None] / TILE_METRES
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


def _smooth(vertices: np.ndarray, faces: np.ndarray, rounds: int = 16, weight: float = 0.5) -> np.ndarray:
    """Umbrella Laplacian smoothing of a mesh (a tailor's pattern ignores small hollows)."""
    from scipy import sparse

    n = len(vertices)
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    adj = sparse.coo_matrix((np.ones(len(edges)), (edges[:, 0], edges[:, 1])), shape=(n, n)).tocsr()
    adj = ((adj + adj.T) > 0).astype(np.float64)
    deg = np.asarray(adj.sum(axis=1)).reshape(-1)
    out = vertices.copy()
    for _ in range(rounds):
        mean = (adj @ out) / np.maximum(deg, 1.0)[:, None]
        out = np.where((deg > 0)[:, None], out + weight * (mean - out), out)
    return out


def _hollow_fill(vertices: np.ndarray, faces: np.ndarray, normals: np.ndarray, cap: float = 0.010) -> np.ndarray:
    """How far cloth stretched flat bridges each hollow of the body (under the bust, the waist, the armpit), in metres."""
    smooth = _smooth(vertices, faces)
    return np.clip(np.einsum("ij,ij->i", smooth - vertices, normals), 0.0, cap)


def build_garments(
    geom: BodyGeometry,
    rings: dict,
    params: BodyParams,
    only: frozenset[str] | None = None,
    snug: bool = False,
    tee_to_waist: bool = False,
) -> list[Garment]:
    """A fitted short-sleeve t-shirt and mid-thigh shorts for every body; head, hands, forearms, shins and feet stay bare.

    `only` keeps just the named pieces (Try On wears a base piece only where the sold garment does not cover). `snug` is the base layer under another garment:
    it lies 1.5 to 3 mm off the skin, with no hollow fill, so the cloth drawn over it (about 5 mm off the skin) always stays outside it. `tee_to_waist` ends the tee
    at the waist, for trousers or a skirt worn over it, so its hem never shows through them."""
    from .rings import _crotch_height

    faces = geom.faces[geom.part != 1]
    verts = geom.vertices
    normals = vertex_normals(verts, faces)
    height = float(verts[:, 1].max())
    crotch_y = _crotch_height(verts, faces, height)
    heads = geom.bone_heads
    centre_z = float(heads["pelvis.L"][2])
    reach = float(np.abs(rings["hip"].loop[:, 0]).max()) + 0.05  # the hands hang at hip height in the A-pose and stay bare
    fill = _hollow_fill(verts, faces, normals)

    # torso half width by height, from the chest, waist and hip girths (the arms are not part of those loops)
    levels = sorted((float(rings[k].loop[:, 1].mean()), float(np.abs(rings[k].loop[:, 0]).max())) for k in ("chest", "waist", "hip"))
    level_y, level_x = (np.array(a) for a in zip(*levels, strict=True))

    # short sleeve: a plane across the upper arm, 45% of the way to the elbow
    shoulder, elbow = heads["upperarm01.L"], heads["lowerarm01.L"]
    arm_axis = (elbow - shoulder) / np.linalg.norm(elbow - shoulder)
    sleeve_end = 0.45 * float(np.linalg.norm(elbow - shoulder))
    # mid-thigh shorts: a plane across the thigh, midway between the crotch and the knee
    hip_joint, knee = heads["upperleg01.L"], heads["lowerleg01.L"]
    leg_axis = (knee - hip_joint) / np.linalg.norm(knee - hip_joint)
    leg_end = float(np.dot(np.array([hip_joint[0], 0.5 * (crotch_y + knee[1]), hip_joint[2]]) - hip_joint, leg_axis))
    neck_loop = rings["neck"].loop
    neck_c = neck_loop.mean(axis=0)
    neck_r = float(np.hypot(neck_loop[:, 0] - neck_c[0], neck_loop[:, 2] - neck_c[2]).max()) + 0.03  # the crew neck clears the throat
    neck_rim = float(heads["neck01"][1]) - 0.01
    tee_hem = crotch_y + 0.04 * height
    if tee_to_waist:
        tee_hem = max(tee_hem, float(rings["waist"].loop[:, 1].mean()) - 0.02 * height)
    shorts_top = crotch_y + 0.085 * height

    def tee_field(v: np.ndarray) -> np.ndarray:
        x, y, z = v[:, 0], v[:, 1], v[:, 2]
        ax = np.abs(x)
        radius = np.hypot(x - neck_c[0], z - neck_c[2])
        front = smoothstep(0.15, 0.9, (z - neck_c[2]) / np.maximum(radius, 1e-6))
        along = (np.stack([ax, y, z], axis=1) - shoulder) @ arm_axis
        side = np.interp(y, level_y, level_x) + 0.02
        body_or_sleeve = np.maximum(side - ax, sleeve_end - along)
        # crew neck: a round bowl round the neck, 4.5 cm deep at the front and 1 cm at the back
        depth = 0.012 + 0.033 * front
        collar = neck_rim - depth * np.sqrt(np.clip(1.0 - (radius / neck_r) ** 2, 0.0, 1.0)) - y
        return np.minimum.reduce([body_or_sleeve, y - tee_hem, collar])

    def shorts_field(v: np.ndarray) -> np.ndarray:
        x, y, z = v[:, 0], v[:, 1], v[:, 2]
        ax = np.abs(x)
        along = (np.stack([ax, y, z], axis=1) - hip_joint) @ leg_axis
        return np.minimum.reduce([leg_end - along, shorts_top - y, reach - ax])

    band = 0.012

    # shorts a shade deeper than the tee, so the two read apart; the tee rides 3 mm above the shorts wherever they overlap
    def sleeve_uv(c: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, float]:
        return np.abs(c[:, 0]) > np.interp(c[:, 1], level_y, level_x) + 0.02, shoulder, arm_axis, 0.05

    def leg_uv(c: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, float]:
        return c[:, 1] < crotch_y, hip_joint, leg_axis, 0.08

    pieces = [("shorts", shorts_field, 0.0045, 0.5, 0.78, leg_uv), ("tee", tee_field, 0.0075, 1.0, 1.0, sleeve_uv)]
    if snug:  # the tee rides 1.5 mm above the shorts where they overlap
        pieces = [("shorts", shorts_field, 0.0015, 0.0, 0.78, leg_uv), ("tee", tee_field, 0.0030, 0.0, 1.0, sleeve_uv)]
    garments: list[Garment] = []
    for name, field, base_lift, fill_scale, shade, limb in pieces:
        if only is not None and name not in only:
            continue
        # only the faces near the clip line are refined; edge midpoints lie on the old edges, so no cracks open
        f0 = field(verts)[faces]
        near = (f0.min(axis=1) < band) & (f0.max(axis=1) > -band)
        carried = np.concatenate([normals, (fill * fill_scale)[:, None]], axis=1)  # normal and hollow fill ride together
        sv, sf_near, sn = subdivide(verts, faces[near], carried, rounds=2)
        sv, sf, sn = conform(sv, sn, faces[~near], sf_near, rounds=2)
        cv, cf, attrs, ff = clip_mesh(sv, sf, field(sv), {"normal": sn})
        cv, cf, carried_out, ff = _compact(cv, cf, attrs["normal"], ff)
        n, stretch = carried_out[:, :3], carried_out[:, 3]
        n = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        tri = cv[cf]
        fn = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
        flip = np.einsum("ij,ij->i", fn, n[cf].mean(axis=1)) < 0
        cf[flip] = cf[flip][:, ::-1]
        edge = 1.0 - smoothstep(0.0, 0.012, ff)
        lift = base_lift + stretch + (0.0 if snug else 0.0008) * edge
        cv = cv + n * lift[:, None]
        centroid = cv[cf].mean(axis=1)
        g = _corner_mesh(cv, n, cf, centre_z, ff, [limb(centroid)])
        g.hem = (g.hem * shade).astype(np.float32)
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
