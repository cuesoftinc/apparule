"""Hair for real-time viewers: a few thin shells grown over the strand cloud, textured with clumps and fibres.

The Cycles renderer uses the full strands; glTF has no strand primitive. Ribbons that follow the strands read as
spikes from outside (a ribbon seen along its length is edge on), so the viewers get surfaces instead: the outermost
extent of the strands in every direction from the head centre, repeated at a few depths below it. The texture carries
the clumps and fibres; vertex colour darkens the deeper shells and frays the border.
"""

from __future__ import annotations

import numpy as np
from scipy import ndimage

from .hair import HairStyle, HeadFrame, Strands, hairline
from .noise import smoothstep

TILE = 512
AZIMUTH_CELLS, ELEVATION_CELLS = 120, 80
ELEVATION_RANGE = (np.radians(-70.0), np.radians(89.0))
LAYER_SHADE = (1.0, 0.85, 0.72, 0.62, 0.55)
LINING_SHADE = 0.28
KEYS = ("positions", "normals", "uv", "colours", "indices")
ALPHA_CUTOFF = 0.4


def hair_texture(kind: str, colour_srgb: tuple[int, int, int], seed: int = 5) -> np.ndarray:
    """(TILE, TILE, 4) uint8 RGBA, seamless: clumps and fibres (coiled frizz for afro hair), fibres run down the image."""
    rng = np.random.default_rng(seed)
    base = np.array(colour_srgb, dtype=np.float32) / 255.0
    if kind == "afro":
        coarse = ndimage.gaussian_filter(rng.normal(size=(TILE, TILE)), 7.0, mode="wrap")
        fine = ndimage.gaussian_filter(rng.normal(size=(TILE, TILE)), 1.6, mode="wrap")
        field = 0.75 * coarse / coarse.std() + 0.65 * fine / fine.std()
        alpha = smoothstep(-0.9, 0.9, field) * 0.5 + 0.46  # never under the cut-off, so no layer has holes to look through
        tone = 0.6 + 0.95 * smoothstep(-1.2, 1.6, field + 0.5 * rng.normal(size=field.shape))
    else:
        columns = rng.normal(size=(1, TILE))
        clump = ndimage.gaussian_filter1d(columns, 5.0, axis=1, mode="wrap")[0]
        clump /= clump.std()
        fibre = ndimage.gaussian_filter1d(rng.normal(size=(1, TILE)), 0.8, axis=1, mode="wrap")[0]
        fibre /= fibre.std()
        drift = ndimage.gaussian_filter(rng.normal(size=(TILE, TILE)), (24.0, 1.0), mode="wrap")
        drift /= drift.std()
        wander = 0.55 * clump[None, :] + 0.65 * fibre[None, :] + 0.5 * drift
        alpha = smoothstep(-2.3, 0.2, wander) * 0.62 + 0.32
        band = ndimage.gaussian_filter1d(rng.normal(size=(1, TILE)), 14.0, axis=1, mode="wrap")[0]
        band /= band.std()
        tone = 0.62 + 0.8 * smoothstep(-1.8, 1.8, wander + 0.5 * clump[None, :] + 0.12 * band[None, :])
    streak = 0.85 + 0.15 * np.sin(np.linspace(0, 2 * np.pi, TILE, endpoint=False))[:, None]
    rgb = np.clip(base[None, None, :] * (tone * streak)[..., None] * 1.25, 0.0, 1.0)
    out = np.dstack([rgb, alpha])
    return (np.clip(out, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)


def _cell_stats(points: np.ndarray, centre: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Per (azimuth, elevation) cell around `centre`: the largest radius, the point count and the smallest radius."""
    d = points.reshape(-1, 3) - centre
    r = np.linalg.norm(d, axis=1)
    az = np.arctan2(d[:, 0], d[:, 2])
    el = np.arcsin(np.clip(d[:, 1] / np.maximum(r, 1e-9), -1.0, 1.0))
    lo, hi = ELEVATION_RANGE
    ia = np.clip(((az + np.pi) / (2 * np.pi) * AZIMUTH_CELLS).astype(int), 0, AZIMUTH_CELLS - 1)
    ie = np.clip(((el - lo) / (hi - lo) * ELEVATION_CELLS).astype(int), 0, ELEVATION_CELLS - 1)
    flat = ia * ELEVATION_CELLS + ie
    size = AZIMUTH_CELLS * ELEVATION_CELLS
    outer = np.zeros(size)
    inner = np.full(size, np.inf)
    np.maximum.at(outer, flat, r)
    np.minimum.at(inner, flat, r)
    count = np.bincount(flat, minlength=size)
    shape = (AZIMUTH_CELLS, ELEVATION_CELLS)
    return outer.reshape(shape), count.reshape(shape), inner.reshape(shape)


def _blur(field: np.ndarray, weight: np.ndarray, sigma: float) -> np.ndarray:
    """Gaussian smoothing of `field` over the cells that carry weight; azimuth wraps."""
    num = ndimage.gaussian_filter(field * weight, sigma, mode=("wrap", "nearest"))
    den = ndimage.gaussian_filter(weight, sigma, mode=("wrap", "nearest"))
    return num / np.maximum(den, 1e-9)


def _fill(field: np.ndarray, known: np.ndarray) -> np.ndarray:
    """`field` where `known`, smoothly continued into the rest."""
    out = np.where(known > 0, field, 0.0)
    for sigma in (3.0, 9.0, 27.0):
        guess = _blur(out, (out > 0).astype(float), sigma)
        out = np.where(out > 0, out, guess)
    return out


def build_shells(strands: Strands, style: HairStyle, frame: HeadFrame) -> tuple[dict[str, np.ndarray], dict[str, np.ndarray]]:
    """(shells, lining): positions, normals, uv, colours (rgba) and indices; the shells are the outward layers, the lining is one dark surface wound inwards."""
    centre = frame.centre
    layers = max(1, min(style.shell_layers, len(LAYER_SHADE)))
    flyaway = strands.extras.get("flyaway")
    body = strands.points if flyaway is None else strands.points[~flyaway]  # flyaways leave the outline to the strand render
    outer, count, _ = _cell_stats(body, centre)
    _, _, roots = _cell_stats(body[:, :1], centre)
    has_hair = (count >= 2).astype(float)
    has_root = np.isfinite(roots).astype(float)
    lo, hi = ELEVATION_RANGE
    az = (np.arange(AZIMUTH_CELLS + 1) / AZIMUTH_CELLS) * 2 * np.pi - np.pi
    el = lo + (np.arange(ELEVATION_CELLS) + 0.5) / ELEVATION_CELLS * (hi - lo)
    az_mid = az + np.pi / AZIMUTH_CELLS
    wrap = np.arange(AZIMUTH_CELLS + 1) % AZIMUTH_CELLS
    cell_az = (np.arange(AZIMUTH_CELLS) + 0.5) / AZIMUTH_CELLS * 2 * np.pi - np.pi
    if style.kind == "afro":
        # Radial strands leave the front of the volume empty; it is hair all the way round the face.
        front = smoothstep(np.radians(135.0), np.radians(105.0), np.abs(cell_az))[:, None] * smoothstep(np.radians(-36.0), np.radians(-14.0), el)[None, :]
        has_hair = np.maximum(has_hair, front)
        # the hem stops at the jaw round the sides and front; only the back hangs lower
        cut = smoothstep(np.radians(-34.0), np.radians(-46.0), el)[None, :] * smoothstep(np.radians(155.0), np.radians(125.0), np.abs(cell_az))[:, None]
        has_hair = has_hair * (1.0 - cut)
        reach = _fill(_blur(outer, (count >= 2).astype(float), 1.4), (count >= 2).astype(float))
    else:
        reach = _blur(outer, has_hair, 1.4)
    scalp = _blur(np.where(has_root > 0, roots, 0.0), has_root, 6.0)
    cover = ndimage.gaussian_filter(has_hair, 2.0, mode=("wrap", "nearest"))
    drawn = cover > 0.12
    depth = np.clip(reach - scalp, 0.004, style.shell_depth_cm * 1e-2)

    direction = np.stack(
        [np.cos(el)[None, :] * np.sin(az_mid)[:, None], np.broadcast_to(np.sin(el)[None, :], (AZIMUTH_CELLS + 1, ELEVATION_CELLS)), np.cos(el)[None, :] * np.cos(az_mid)[:, None]],
        axis=-1,
    )
    fade = smoothstep(0.12, 0.85, cover)[wrap]
    mean_reach = float(reach[drawn].mean()) if drawn.any() else 0.1
    tile_cm = 9.0 if style.kind == "afro" else 5.0
    reps_u = max(1, round(2 * np.pi * mean_reach / (tile_cm * 1e-2)))
    reps_v = max(1, round((hi - lo) * mean_reach / (tile_cm * 1e-2)))
    hairline_y = hairline(frame, az_mid)[:, None]

    parts: dict[bool, dict[str, list[np.ndarray]]] = {False: {k: [] for k in KEYS}, True: {k: [] for k in KEYS}}
    verts_per_layer = (AZIMUTH_CELLS + 1) * ELEVATION_CELLS
    ids = np.arange(verts_per_layer).reshape(AZIMUTH_CELLS + 1, ELEVATION_CELLS)
    quad = np.stack([ids[:-1, :-1], ids[1:, :-1], ids[:-1, 1:], ids[1:, 1:]], axis=-1)
    # one more surface under the deepest layer, wound inwards and dark: what shows through a gap is hair, not the sky
    for k in range(layers + 1):
        lining = k == layers
        f = 0.95 if lining else (0.0 if layers == 1 else 0.9 * k / (layers - 1))
        radius = (reach - depth * f)[wrap]
        pos = centre + direction * radius[..., None]
        ok = (cover > (0.12 if lining else 0.12 + 0.1 * k))[wrap]
        if style.kind == "afro":
            # the face stays open: inside the cranium's width, in front, below the hairline
            ok = ok & ~((np.abs(pos[..., 0] - centre[0]) < frame.radii[0] * 0.92) & (pos[..., 2] > centre[2]) & (pos[..., 1] < hairline_y))
        quad_ok = np.stack([ok[:-1, :-1], ok[1:, :-1], ok[:-1, 1:], ok[1:, 1:]], axis=-1).all(axis=-1)
        q = quad[quad_ok]
        tri = np.concatenate([q[:, [0, 1, 2]], q[:, [1, 3, 2]]])
        u = (az + np.pi) / (2 * np.pi) * reps_u + 0.37 * k
        v = (el - lo) / (hi - lo) * reps_v + 0.21 * k
        shade = LINING_SHADE if lining else (LAYER_SHADE[k] if layers > 1 else 1.0)
        part = parts[lining]
        base = sum(len(a) for a in part["positions"])
        part["positions"].append(pos.reshape(-1, 3))
        part["normals"].append((-direction if lining else direction).reshape(-1, 3))
        part["uv"].append(np.stack(np.broadcast_arrays(u[:, None], v[None, :]), axis=-1).reshape(-1, 2))
        part["colours"].append(np.stack([np.full_like(fade, shade)] * 3 + [fade], axis=-1).reshape(-1, 4))
        part["indices"].append((tri[:, ::-1] if lining else tri) + base)
    return tuple(_compact({key: np.concatenate(part[key]) for key in KEYS}) for part in (parts[False], parts[True]))  # type: ignore[return-value]


def _compact(part: dict[str, np.ndarray]) -> dict[str, np.ndarray]:
    """Drop the vertices no triangle uses, flatten the indices and store the colours as 8-bit normalised RGBA."""
    flat = part["indices"].reshape(-1)
    used, inverse = np.unique(flat, return_inverse=True)
    out = {key: part[key][used].astype(np.float32) for key in ("positions", "normals", "uv")}
    out["colours"] = (np.clip(part["colours"][used], 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)
    out["indices"] = inverse.astype(np.uint32)
    return out
