"""Strand hair for an Anny head: hairlines, strand growth, coils, clumps, and the geometry the exporters share.

Strands are grown from roots on the scalp by a small integrator (a direction that relaxes towards a style
field, collision against the head and shoulders), cut to a style length, resampled to a fixed point count and
coiled. The Blender renderer turns the strands into hair curves (Principled Hair BSDF); the glTF writer turns them
into textured shells.
"""

from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
from scipy.spatial import cKDTree

from .body import BodyGeometry, vertex_normals
from .noise import smoothstep

UP = np.array([0.0, 1.0, 0.0])


@dataclass
class HeadFrame:
    centre: np.ndarray  # cranium centre
    eye_y: float
    top_y: float
    brow_y: float
    chin_y: float
    nose: np.ndarray
    scale: float  # head size against the average adult (1.0)
    radii: np.ndarray  # half extents of the cranium (x, y, z)


@dataclass
class Strands:
    points: np.ndarray  # (N, K, 3) metres, glTF frame
    radius: np.ndarray  # (N, K) metres
    clump: np.ndarray  # (N,) clump id
    root_normal: np.ndarray  # (N, 3)
    guide: np.ndarray | None = None  # (N, K, 3) smooth centrelines before coiling
    style: str = ""
    extras: dict = field(default_factory=dict)


@dataclass
class HairStyle:
    name: str
    kind: str  # afro, crop, bob, side
    strands: int
    points: int
    radius_mm: float
    coil_amp_mm: float = 0.0
    coil_wave_mm: float = 8.0
    clumps: int = 0
    clump_pull: float = 0.0
    params: dict = field(default_factory=dict)
    flyaway: float = 0.012  # share of strands that drift out of their lock
    shell_depth_cm: float = 1.0  # how far below the outermost strands the deepest shell sits, at most
    shell_layers: int = 3
    taper_deg: float = 3.0  # how far from its edge the hair volume sinks onto the scalp, in degrees round the head centre


# Hair styles by the name BodyParams.hair carries. The MakeHuman card meshes the old exporter used had these names.
STYLES: dict[str, HairStyle] = {
    "afro01": HairStyle(
        "afro01",
        "afro",
        46000,
        34,
        0.075,
        coil_amp_mm=2.4,
        coil_wave_mm=7.5,
        clumps=2600,
        clump_pull=0.35,
        params={"semi": (0.150, 0.185, 0.165, 0.130), "jitter": 0.34},
        shell_depth_cm=9.0,
        shell_layers=5,
        taper_deg=9.0,
    ),
    "short02": HairStyle(
        "short02",
        "crop",
        70000,
        12,
        0.060,
        coil_amp_mm=0.55,
        coil_wave_mm=3.0,
        clumps=4000,
        clump_pull=0.2,
        params={"top_cm": 2.4, "side_cm": 0.35},
        shell_depth_cm=1.6,
        shell_layers=3,
    ),
    "bob01": HairStyle(
        "bob01",
        "bob",
        52000,
        26,
        0.050,
        coil_amp_mm=1.5,
        coil_wave_mm=34.0,
        clumps=1500,
        clump_pull=0.6,
        flyaway=0.02,
        params={"jaw_drop": 0.012},
        shell_depth_cm=1.4,
        shell_layers=3,
        taper_deg=4.0,
    ),
    "short01": HairStyle(
        "short01", "side", 60000, 14, 0.050, coil_amp_mm=0.0, clumps=3200, clump_pull=0.4, params={"top_cm": 4.6, "side_cm": 0.9}, shell_depth_cm=2.2, shell_layers=3
    ),
    # a very short even cut with the sides taken to the skin
    "low_cut": HairStyle(
        "low_cut",
        "crop",
        70000,
        8,
        0.055,
        coil_amp_mm=0.45,
        coil_wave_mm=2.4,
        clumps=3000,
        clump_pull=0.15,
        params={"top_cm": 0.9, "side_cm": 0.25},
        shell_depth_cm=1.0,
        shell_layers=3,
    ),
    # skin-short sides blending up into a taller coiled top
    "fade": HairStyle(
        "fade",
        "crop",
        80000,
        12,
        0.058,
        coil_amp_mm=0.7,
        coil_wave_mm=3.2,
        clumps=4200,
        clump_pull=0.2,
        params={"top_cm": 3.4, "side_cm": 0.08},
        shell_depth_cm=1.8,
        shell_layers=3,
    ),
    # a rounded coiled crown of twists, smaller than an afro
    "twists": HairStyle(
        "twists",
        "afro",
        42000,
        30,
        0.08,
        coil_amp_mm=3.4,
        coil_wave_mm=10.0,
        clumps=1500,
        clump_pull=0.72,
        params={"semi": (0.128, 0.150, 0.140, 0.112), "jitter": 0.40},
        shell_depth_cm=6.5,
        shell_layers=5,
        taper_deg=8.0,
    ),
    "straight": HairStyle(
        "straight",
        "bob",
        58000,
        28,
        0.048,
        coil_amp_mm=0.0,
        clumps=1800,
        clump_pull=0.55,
        flyaway=0.025,
        params={"jaw_drop": -0.085},
        shell_depth_cm=1.4,
        shell_layers=3,
        taper_deg=4.0,
    ),
    "wavy": HairStyle(
        "wavy",
        "bob",
        58000,
        30,
        0.050,
        coil_amp_mm=6.0,
        coil_wave_mm=62.0,
        clumps=1800,
        clump_pull=0.5,
        flyaway=0.025,
        params={"jaw_drop": -0.07},
        shell_depth_cm=1.8,
        shell_layers=3,
        taper_deg=4.0,
    ),
    "locs": HairStyle(
        "locs",
        "locs",
        54000,
        30,
        0.075,
        coil_amp_mm=0.9,
        coil_wave_mm=46.0,
        clumps=240,
        clump_pull=0.93,
        flyaway=0.004,
        params={"jaw_drop": -0.11},
        shell_depth_cm=1.8,
        shell_layers=3,
        taper_deg=4.0,
    ),
    "braids": HairStyle(
        "braids",
        "braids",
        54000,
        34,
        0.060,
        coil_amp_mm=1.4,
        coil_wave_mm=7.0,
        clumps=170,
        clump_pull=0.96,
        flyaway=0.003,
        params={"jaw_drop": -0.19},
        shell_depth_cm=1.6,
        shell_layers=3,
        taper_deg=4.0,
    ),
}

# The ids customers pick, where they differ from the style names above.
ALIASES = {"afro": "afro01", "bob": "bob01", "crop": "short02", "side_part": "short01"}
BALD = "bald"
BOB_KINDS = ("bob", "locs", "braids")  # hair that hangs: the bob's growth and the shell's hem


def resolve(name: str) -> HairStyle:
    return STYLES[ALIASES.get(name, name)]


def ids() -> tuple[str, ...]:
    """Every hair style id a body can wear, bald included, and the style names the presets use."""
    return (*ALIASES, *STYLES, BALD)


def head_frame(geom: BodyGeometry) -> HeadFrame:
    v = geom.vertices
    eye_ids = np.unique(geom.faces[geom.part == 1])
    eye_c = v[eye_ids].mean(axis=0)
    top = float(v[:, 1].max())
    head = v[(v[:, 1] > eye_c[1] - 0.04) & (np.abs(v[:, 0]) < 0.12)]
    radii = np.array([0.5 * (head[:, 0].max() - head[:, 0].min()), 0.5 * (top - (eye_c[1] - 0.03)), 0.5 * (head[:, 2].max() - head[:, 2].min())])
    crown = v[(v[:, 1] > eye_c[1] + 0.03)]
    centre = np.array([0.0, float(eye_c[1] + 0.005), float(0.5 * (crown[:, 2].max() + crown[:, 2].min()))])
    radii = np.array([radii[0], top - centre[1], 0.5 * float(head[:, 2].max() - head[:, 2].min())])
    near = v[(v[:, 1] > eye_c[1] - 0.06) & (v[:, 1] < eye_c[1] - 0.005) & (np.abs(v[:, 0]) < 0.02) & (v[:, 2] > eye_c[2])]
    nose = near[np.argmax(near[:, 2])] if len(near) else eye_c + np.array([0, -0.03, 0.03])
    chin = v[(np.abs(v[:, 0]) < 0.015) & (v[:, 2] > eye_c[2] - 0.02) & (v[:, 1] < eye_c[1] - 0.06) & (v[:, 1] > eye_c[1] - 0.2)]
    chin_y = float(chin[:, 1].min()) if len(chin) else float(eye_c[1] - 0.13)
    return HeadFrame(centre=centre, eye_y=float(eye_c[1]), top_y=top, brow_y=float(eye_c[1] + 0.028), chin_y=chin_y, nose=nose, scale=float((top - eye_c[1]) / 0.11), radii=radii)


_HL_PHI = np.array([0.0, 0.30, 0.80, 1.25, 1.55, 1.85, 2.30, 3.1416])
_HL_H = np.array([0.073, 0.071, 0.060, 0.040, 0.020, -0.025, -0.075, -0.095])


def hairline(frame: HeadFrame, phi: np.ndarray) -> np.ndarray:
    """Height above the eye line of the hairline at azimuth phi (0 front, +-pi back)."""
    return frame.eye_y + frame.scale * np.interp(np.abs(phi), _HL_PHI, _HL_H)


def azimuth(frame: HeadFrame, p: np.ndarray) -> np.ndarray:
    d = p - frame.centre
    return np.arctan2(d[..., 0], d[..., 2])


def scalp_weight(frame: HeadFrame, p: np.ndarray, soft: float = 0.012) -> np.ndarray:
    """1 on the scalp, falling to 0 over `soft` metres below the hairline."""
    line = hairline(frame, azimuth(frame, p))
    ok = (p[..., 1] > frame.eye_y + 0.01) | (np.abs(azimuth(frame, p)) > 1.55)  # below the eyes only behind the ears
    return smoothstep(line - soft, line + soft, p[..., 1]) * ok


@dataclass
class Surface:
    points: np.ndarray
    normals: np.ndarray
    tree: cKDTree

    def push_out(self, p: np.ndarray, clearance: float) -> np.ndarray:
        _, idx = self.tree.query(p, k=1)
        q, n = self.points[idx], self.normals[idx]
        signed = np.einsum("ij,ij->i", p - q, n)
        fix = np.clip(clearance - signed, 0.0, None)
        return p + n * fix[:, None]

    def nearest_normal(self, p: np.ndarray) -> np.ndarray:
        _, idx = self.tree.query(p, k=1)
        return self.normals[idx]


def build_surface(geom: BodyGeometry, floor_y: float = 1.25) -> Surface:
    faces = geom.faces[geom.part != 1]
    normals = vertex_normals(geom.vertices, faces)
    tri = geom.vertices[faces]
    centroid = tri.mean(axis=1)
    vn = normals[faces].mean(axis=1)
    vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-9)
    pts = np.concatenate([geom.vertices, centroid])
    nrm = np.concatenate([normals, vn])
    keep = pts[:, 1] > floor_y
    return Surface(pts[keep], nrm[keep], cKDTree(pts[keep]))


def _unit(a: np.ndarray) -> np.ndarray:
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)


def sample_roots(geom: BodyGeometry, frame: HeadFrame, count: int, rng: np.random.Generator) -> tuple[np.ndarray, np.ndarray]:
    faces = geom.faces[geom.part != 1]
    normals = vertex_normals(geom.vertices, faces)
    tri = geom.vertices[faces]
    area = 0.5 * np.linalg.norm(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), axis=1)
    cen = tri.mean(axis=1)
    weight = scalp_weight(frame, cen, soft=0.02) * area
    prob = weight / weight.sum()
    pick = rng.choice(len(faces), size=count, p=prob)
    r1, r2 = rng.random(count), rng.random(count)
    flip = r1 + r2 > 1.0
    r1, r2 = np.where(flip, 1 - r1, r1), np.where(flip, 1 - r2, r2)
    w = np.stack([1 - r1 - r2, r1, r2], axis=1)
    p = np.einsum("ij,ijk->ik", w, tri[pick])
    n = _unit(np.einsum("ij,ijk->ik", w, normals[faces[pick]]))
    return p, n


def _resample(dense: np.ndarray, length: np.ndarray, count: int, chunk: int = 4000) -> np.ndarray:
    """dense (N, S, 3) polylines cut at arc length `length` (N,) and resampled to `count` equal steps."""
    out = np.empty((len(dense), count, 3))
    for lo in range(0, len(dense), chunk):
        d = dense[lo : lo + chunk]
        ln = length[lo : lo + chunk]
        seg = np.linalg.norm(np.diff(d, axis=1), axis=2)
        arc = np.concatenate([np.zeros((len(d), 1)), np.cumsum(seg, axis=1)], axis=1)
        target = np.linspace(0.0, 1.0, count)[None, :] * np.minimum(ln, arc[:, -1])[:, None]
        idx = np.clip((arc[:, None, :] <= target[:, :, None]).sum(axis=2) - 1, 0, arc.shape[1] - 2)
        rows = np.arange(len(d))[:, None]
        a0, a1 = arc[rows, idx], arc[rows, idx + 1]
        t = np.clip((target - a0) / np.maximum(a1 - a0, 1e-9), 0.0, 1.0)
        out[lo : lo + chunk] = d[rows, idx] * (1 - t[..., None]) + d[rows, idx + 1] * t[..., None]
    return out


def _smooth_noise(rng: np.random.Generator, n: int, steps: int, scale: float) -> np.ndarray:
    """(n, steps, 3) smooth random walk of unit-ish size used to bend strands."""
    knots = rng.normal(size=(n, max(2, int(scale)) + 1, 3))
    x = np.linspace(0, knots.shape[1] - 1, steps)
    i0 = np.clip(np.floor(x).astype(int), 0, knots.shape[1] - 2)
    t = (x - i0)[None, :, None]
    t = t * t * (3 - 2 * t)
    return knots[:, i0] * (1 - t) + knots[:, i0 + 1] * t


def _grow(
    root: np.ndarray,
    d0: np.ndarray,
    steps: int,
    step_len: float,
    surface: Surface,
    target_fn,
    clearance: float,
    turn: float,
) -> np.ndarray:
    n = len(root)
    path = np.empty((n, steps + 1, 3))
    path[:, 0] = root
    p = root.copy()
    d = d0.copy()
    w = 1.0 - np.exp(-step_len / max(turn, 1e-4))
    for k in range(1, steps + 1):
        tgt = target_fn(p, k / steps, d)
        d = _unit(d * (1 - w) + tgt * w)
        p = surface.push_out(p + d * step_len, clearance)
        path[:, k] = p
    return path


def _frames(c: np.ndarray, n_ref: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    t = np.gradient(c, axis=1)
    t = _unit(t)
    ref = np.broadcast_to(n_ref[:, None, :], t.shape)
    u = np.cross(t, ref)
    bad = np.linalg.norm(u, axis=-1, keepdims=True) < 1e-4
    u = np.where(bad, np.cross(t, np.array([1.0, 0.0, 0.0])), u)
    u = _unit(u)
    v = np.cross(t, u)
    return t, u, v


def _coil(c: np.ndarray, root_n: np.ndarray, amp: float, wave: float, rng: np.random.Generator, ramp: float) -> np.ndarray:
    n, k, _ = c.shape
    seg = np.linalg.norm(np.diff(c, axis=1), axis=2)
    s = np.concatenate([np.zeros((n, 1)), np.cumsum(seg, axis=1)], axis=1)
    _, u, v = _frames(c, root_n)
    wavelength = wave * (0.75 + 0.5 * rng.random((n, 1)))
    theta = 2 * np.pi * s / wavelength + rng.random((n, 1)) * 2 * np.pi
    a = amp * (0.7 + 0.6 * rng.random((n, 1))) * smoothstep(0.0, ramp, s / np.maximum(s[:, -1:], 1e-9))
    return c + a[..., None] * (np.cos(theta)[..., None] * u + np.sin(theta)[..., None] * v)


def _clump(points: np.ndarray, root: np.ndarray, count: int, pull: float, rng: np.random.Generator) -> tuple[np.ndarray, np.ndarray]:
    n, k, _ = points.shape
    if count <= 0 or pull <= 0:
        return points, np.zeros(n, dtype=np.int32)
    centres = rng.choice(n, size=min(count, n), replace=False)
    tree = cKDTree(root[centres])
    _, cid = tree.query(root, k=1)
    guide = points[centres][cid]
    t = np.linspace(0.0, 1.0, k)[None, :, None]
    pull_t = pull * smoothstep(0.05, 0.9, t)
    spread = 0.25 + 0.5 * rng.random((n, 1, 1))
    return points * (1 - pull_t) + (guide + (points[:, :1] - guide[:, :1]) * spread) * pull_t, cid.astype(np.int32)


def scalp_show(style: str | None) -> float:
    """How much of the scalp shows as dark hair root colour through the hair: short cuts a lot, long hair a little."""
    if style is None or style == BALD or ALIASES.get(style, style) not in STYLES:
        return 0.0
    return {"afro": 0.9, "crop": 0.75, "side": 0.5, "bob": 0.3, "locs": 0.35, "braids": 0.5}.get(resolve(style).kind, 0.0)


def generate(geom: BodyGeometry, style: HairStyle | str, seed: int = 7, strand_scale: float = 1.0) -> Strands:
    """Strands for `style` on this body, in the glTF frame (metres)."""
    if isinstance(style, str):
        style = resolve(style)
    rng = np.random.default_rng(seed)
    frame = head_frame(geom)
    surface = build_surface(geom)
    n = max(200, int(style.strands * strand_scale))
    root, rn = sample_roots(geom, frame, n, rng)
    phi = azimuth(frame, root)
    h = root[:, 1] - frame.eye_y
    maker = {"afro": _afro, "crop": _crop, "bob": _bob, "side": _side, "locs": _bob, "braids": _bob}[style.kind]
    cl, _ = maker(style, frame, surface, root, rn, phi, h, rng)
    centre_line = cl.copy()
    soft = scalp_weight(frame, root, soft=0.02)
    shrink = (0.3 + 0.7 * smoothstep(0.25, 0.9, soft))[:, None, None]
    cl = root[:, None, :] + (cl - root[:, None, :]) * shrink
    centre_line = root[:, None, :] + (centre_line - root[:, None, :]) * shrink
    pts = cl
    clearance = 0.0012
    if style.coil_amp_mm > 0:
        pts = _coil(pts, rn, style.coil_amp_mm * 1e-3, style.coil_wave_mm * 1e-3, rng, 0.12)
    pts = _clump(pts, root, style.clumps, style.clump_pull, rng)[0] if style.clumps else pts
    fly_ids = np.zeros(n, dtype=bool)
    if style.kind != "afro":
        # flyaways: a few strands leave their lock and drift, so the outline is never a clean edge
        k = pts.shape[1]
        ramp = (np.linspace(0.0, 1.0, k) ** 1.6)[None, :, None]
        fly_ids = rng.random(n) < style.flyaway
        fly = fly_ids[:, None, None]
        pts = pts + _smooth_noise(rng, n, k, 4) * (0.012 * ramp) * fly
    flat = pts.reshape(-1, 3)
    pushed = surface.push_out(flat, clearance)
    pts = pushed.reshape(pts.shape)
    pts[:, 0] = root
    cid = _clump(np.zeros((n, 2, 3)), root, style.clumps, 1.0, np.random.default_rng(seed + 1))[1] if style.clumps else np.zeros(n, dtype=np.int32)
    radius = np.full((n, pts.shape[1]), style.radius_mm * 1e-3) * (1.0 - 0.55 * np.linspace(0, 1, pts.shape[1]) ** 2)[None, :]
    radius *= 0.8 + 0.4 * rng.random((n, 1))
    return Strands(
        points=pts.astype(np.float32),
        radius=radius.astype(np.float32),
        clump=cid,
        root_normal=rn.astype(np.float32),
        guide=centre_line.astype(np.float32),
        style=style.name,
        extras={"frame": frame, "flyaway": fly_ids},
    )


# ---- styles ----------------------------------------------------------------------------------------------------------------


def _ellipsoid_exit(p: np.ndarray, d: np.ndarray, centre: np.ndarray, semi: np.ndarray) -> np.ndarray:
    """Distance from p along d to the surface of the ellipsoid (centre, semi axes); 0 where p is outside it."""
    q = (p - centre) / semi
    e = d / semi
    a = np.einsum("ij,ij->i", e, e)
    b = np.einsum("ij,ij->i", q, e)
    c = np.einsum("ij,ij->i", q, q) - 1.0
    disc = np.clip(b * b - a * c, 0.0, None)
    t = (-b + np.sqrt(disc)) / np.maximum(a, 1e-12)
    return np.clip(t, 0.0, None)


def _afro(style, frame, surface, root, rn, phi, h, rng):
    sx, sy, sz_back, sz_front = style.params["semi"]
    s = frame.scale
    centre = frame.centre + np.array([0.0, 0.012 * s, 0.0])
    radial = _unit(root - centre)
    jitter = style.params["jitter"]
    noise = _smooth_noise(rng, len(root), 3, 2)
    d0 = _unit(radial * 0.8 + rn * 0.25 + UP * 0.12 + noise[:, 1] * jitter)
    semi = np.where((root[:, 2] > centre[2])[:, None], np.array([sx, sy, sz_front]), np.array([sx, sy, sz_back])) * s
    start = root + rn * 0.003
    reach = _ellipsoid_exit(start, d0, centre, semi)
    front_cut = smoothstep(0.55, 0.0, np.abs(phi)) * smoothstep(frame.eye_y + 0.115, frame.eye_y + 0.07, root[:, 1])
    length = np.clip(reach * (0.78 + 0.22 * rng.random(len(root))), 0.012, 0.16) * (1 - 0.35 * front_cut)
    steps = 40
    step_len = 0.17 / steps

    def target(p, t, d):
        r = _unit(p - centre)
        return _unit(r + UP * 0.1)

    dense = _grow(root, d0, steps, step_len, surface, target, 0.0014, 0.06)
    return _resample(dense, length, style.points), None


def _crop(style, frame, surface, root, rn, phi, h, rng):
    s = frame.scale
    top_len = style.params["top_cm"] * 1e-2
    side_len = style.params["side_cm"] * 1e-2
    height_t = smoothstep(frame.eye_y + 0.02 * s, frame.eye_y + 0.125 * s, root[:, 1]) ** 1.4
    fade_back = smoothstep(frame.eye_y - 0.01, frame.eye_y + 0.07 * s, root[:, 1])
    length = side_len + (top_len - side_len) * np.minimum(height_t * 1.1, 1.0) * (0.7 + 0.5 * rng.random(len(root)))
    length *= 0.75 + 0.25 * fade_back
    d0 = _unit(rn * 0.8 + UP * 0.15 + _smooth_noise(rng, len(root), 3, 2)[:, 1] * 0.25)
    steps = 8
    step_len = 0.035 / steps

    def target(p, t, d):
        n = surface.nearest_normal(p)
        return _unit(n * 0.7 + d * 0.6)

    dense = _grow(root, d0, steps, step_len, surface, target, 0.0008, 0.02)
    return _resample(dense, length, style.points), None


def _side(style, frame, surface, root, rn, phi, h, rng):
    """Short side-parted cut: the top is combed across from a part, the sides lie down, the front lifts a little."""
    s = frame.scale
    top_len = style.params["top_cm"] * 1e-2
    side_len = style.params["side_cm"] * 1e-2
    height_t = smoothstep(frame.eye_y + 0.06 * s, frame.eye_y + 0.10 * s, root[:, 1])
    front_t = smoothstep(1.6, 0.2, np.abs(phi))
    length = side_len + (top_len - side_len) * height_t * (0.88 + 0.24 * rng.random(len(root)))
    length *= 0.9 + 0.2 * front_t * height_t
    part_x = -0.040 * s
    side = np.ones(len(root))  # the whole top sweeps one way, so no ridge forms at the part
    length *= np.where(root[:, 0] > part_x, 1.0, 0.62)  # behind the part the hair is cut shorter
    sideways = np.stack([side, np.zeros_like(side), np.zeros_like(side)], axis=1)
    forward = np.array([0.0, 0.0, 1.0])
    wave = _smooth_noise(rng, len(root), 30, 5)
    steps = 40
    step_len = 0.075 / steps

    def comb(p):
        top_w = smoothstep(frame.eye_y + 0.05 * s, frame.eye_y + 0.09 * s, p[:, 1])[:, None]
        return _unit(sideways * top_w * 0.8 + forward * 0.35 * top_w * front_t[:, None] - UP * (1.0 - top_w) * 0.9 - UP * 0.30 * top_w + sideways * 0.15)

    d0 = _unit(rn * 0.55 + comb(root) * 0.8)

    def target(p, t, d):
        n = surface.nearest_normal(p)
        tangent = comb(p)
        tangent = tangent - n * np.einsum("ij,ij->i", tangent, n)[:, None]
        return _unit(tangent * 1.0 + n * 0.10 + wave[:, min(int(t * 29), 29)] * 0.10)

    dense = _grow(root, d0, steps, step_len, surface, target, 0.0022 + 0.003, 0.012)
    out = _resample(dense, length, style.points)
    # volume: lift the middle of every strand off the scalp
    k = np.linspace(0, 1, style.points)
    lift = (0.0028 * np.sin(np.pi * np.clip(k * 1.15, 0, 1)) * (0.5 + 0.5 * height_t[:, None]))[..., None]
    nrm = surface.nearest_normal(out.reshape(-1, 3)).reshape(out.shape)
    return out + nrm * lift, None


def _bob(style, frame, surface, root, rn, phi, h, rng):
    """A bob: hair hugs the skull, sweeps round to the sides above the ears, then drops in a bell to the jaw; a short side-swept fringe above the brows."""
    n = len(root)
    s = frame.scale
    cx, cy, cz = frame.centre
    rx, ry, rz = frame.radii
    fringe = (np.abs(phi) < 0.55) & (h > 0.045 * s)
    jaw_y = frame.chin_y + 0.02 * s + style.params["jaw_drop"] * s
    y_end = np.full(n, jaw_y) + 0.014 * s * np.clip(np.abs(phi) / 1.5, 0, 1) - 0.03 * s * smoothstep(2.0, 3.1, np.abs(phi))
    y_end += rng.normal(scale=0.0025, size=n)
    y_end[fringe] = frame.brow_y + 0.020 * s + 0.010 * rng.random(int(fringe.sum()))
    part = 0.30
    dirn = np.where(phi > part, 1.0, -1.0)
    sweep_target = dirn * 1.50
    front_sector = (np.abs(phi) < 1.25) & ~fringe
    phi_t = np.where(front_sector, sweep_target, phi)
    phi_t = np.where(fringe, phi - 0.45, phi_t)  # the fringe sweeps to the wearer's right
    a_hold = np.where(front_sector, 0.38, 0.10)
    a_hold = np.where(fringe, 0.0, a_hold)
    layer = rng.random(n)
    k = style.points
    u = np.linspace(0.0, 1.0, k)[None, :]
    sm = lambda x: x * x * (3 - 2 * x)  # noqa: E731
    sweep_w = sm(np.clip(u / np.maximum(a_hold[:, None], 0.05), 0, 1))
    sweep_w = np.where(fringe[:, None], sm(u), sweep_w)
    phi_u = phi[:, None] + (phi_t - phi)[:, None] * sweep_w
    drop_w = sm(np.clip((u - a_hold[:, None]) / np.maximum(1.0 - a_hold[:, None], 1e-3), 0, 1))
    y0 = root[:, 1]
    y_u = y0[:, None] + (y_end - y0)[:, None] * drop_w
    # the fringe falls straight forward and down
    y_eff = np.maximum(y_u, cy - 0.02)
    t_y = np.clip((y_eff - cy) / ry, -0.98, 0.98)
    cross = np.sqrt(1.0 - t_y * t_y)
    below = np.clip((cy - y_u) / 0.12, 0.0, 1.0)
    thick = (0.007 + 0.013 * layer)[:, None] + 0.008 * below + 0.003 * np.sin(np.pi * u)
    curl = 0.016 * sm(np.clip((u - 0.9) / 0.1, 0, 1)) * (1 - fringe)[:, None]
    ax = rx * cross + thick - curl
    az = rz * cross + thick - curl
    # strands rooted high on the head start from the real scalp point and blend into the shell
    px = cx + ax * np.sin(phi_u)
    pz = cz + az * np.cos(phi_u)
    path = np.stack([px, y_u, pz], axis=-1)
    blend = sm(np.clip(u / 0.25, 0, 1))[..., None]
    path = root[:, None, :] * (1 - blend) + path * blend
    path[:, 0] = root
    flat = path.reshape(-1, 3)
    for _ in range(2):
        flat = surface.push_out(flat, 0.0035)
    return flat.reshape(path.shape), None
