"""Hair for real-time viewers: a few thin shells grown over the strand cloud, textured with clumps and fibres.

The Cycles renderer uses the full strands; glTF has no strand primitive. Ribbons that follow the strands read as
spikes from outside (a ribbon seen along its length is edge on), so the viewers get surfaces instead: the outermost
extent of the strands in every direction from the head centre, repeated at a few depths below it. The texture carries
the clumps and fibres; vertex colour darkens the deeper shells and frays the border.
"""

from __future__ import annotations

import numpy as np
from scipy import ndimage

from .hair import BOB_KINDS, HairStyle, HeadFrame, Strands, hairline
from .noise import smoothstep

TILE = 512
AZIMUTH_CELLS, ELEVATION_CELLS = 144, 96
ELEVATION_RANGE = (np.radians(-85.0), np.radians(89.0))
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
        alpha = smoothstep(-0.9, 0.9, field) * 0.12 + 0.88  # far over the cut-off: alpha-to-coverage and mip levels pinhole a layer that sits near it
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
        alpha = smoothstep(-2.3, 0.2, wander) * 0.12 + 0.88  # nearly solid: a see-through layer shows the darker one under it, offset, as a plaid
        band = ndimage.gaussian_filter1d(rng.normal(size=(1, TILE)), 14.0, axis=1, mode="wrap")[0]
        band /= band.std()
        tone = 0.62 + 0.8 * smoothstep(-1.8, 1.8, wander + 0.5 * clump[None, :] + 0.12 * band[None, :])
    if kind in ("locs", "braids"):
        across = np.arange(TILE)[None, :]
        down = np.arange(TILE)[:, None]
        if kind == "braids":
            # plaits: chevrons that run down every braid, three strands side by side
            width = TILE / 8
            local = (across % width) / width
            chevron = np.abs(((down / 16.0) + np.where(local < 0.5, local, 1 - local) * 3.0) % 1.0 - 0.5) * 2.0
            tone = tone * (0.55 + 0.6 * smoothstep(0.1, 0.9, chevron))
        else:
            # ropes: wide rounded locs separated by thin gaps, rough along their length
            width = TILE / 6
            local = (across % width) / width
            rope = np.sin(np.pi * np.clip(local, 0, 1)) ** 0.6
            rough = ndimage.gaussian_filter(rng.normal(size=(TILE, TILE)), (3.0, 0.8), mode="wrap")
            rough /= rough.std()
            tone = tone * (0.45 + 0.75 * rope) * (0.85 + 0.15 * rough)
            alpha = np.clip(alpha * (0.5 + 0.5 * smoothstep(0.04, 0.2, local * (1 - local))), 0.0, 1.0)
    # where the layers cross, deep clump contrast reads as a plaid: it is shallower on straight and hanging hair, and shallower still the lighter the hair
    luma = float(base @ np.array([0.2126, 0.7152, 0.0722]))
    keep = 1.0 if kind == "afro" else 0.5 - 0.2 * float(smoothstep(0.12, 0.45, luma))
    tone = 1.0 + (tone - 1.0) * keep
    ripple = 0.15 if kind == "afro" else 0.03  # bands across the strands, crossing the clumps, are a plaid on straight hair
    streak = (1.0 - ripple) + ripple * np.sin(np.linspace(0, 2 * np.pi, TILE, endpoint=False))[:, None]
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


def _sigma(degrees: float) -> tuple[float, float]:
    """A Gaussian width in degrees as grid cells along azimuth and elevation."""
    return degrees / (360.0 / AZIMUTH_CELLS), degrees / (np.degrees(ELEVATION_RANGE[1] - ELEVATION_RANGE[0]) / ELEVATION_CELLS)


def _blur(field: np.ndarray, weight: np.ndarray, degrees: float) -> np.ndarray:
    """Gaussian smoothing of `field` over the cells that carry weight; azimuth wraps."""
    sigma = _sigma(degrees)
    num = ndimage.gaussian_filter(field * weight, sigma, mode=("wrap", "nearest"))
    den = ndimage.gaussian_filter(weight, sigma, mode=("wrap", "nearest"))
    return num / np.maximum(den, 1e-9)


def _fill(field: np.ndarray, known: np.ndarray) -> np.ndarray:
    """`field` where `known`, smoothly continued into the rest."""
    out = np.where(known > 0, field, 0.0)
    for degrees in (5.0, 14.0, 40.0):
        guess = _blur(out, (out > 0).astype(float), degrees)
        out = np.where(out > 0, out, guess)
    return out


def _normals(pos: np.ndarray, outward: np.ndarray) -> np.ndarray:
    """Unit surface normals of the (azimuth, elevation) grid `pos`, turned to face `outward`."""
    daz = np.roll(pos, -1, axis=0) - np.roll(pos, 1, axis=0)
    dei = np.gradient(pos, axis=1)
    n = np.cross(daz, dei)
    n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)
    flip = np.einsum("ijk,ijk->ij", n, outward) < 0
    return np.where(flip[..., None], -n, n)


def _hem_height(body: np.ndarray, centre: np.ndarray) -> np.ndarray:
    """Per azimuth column, the height below which hanging hair ends: a low percentile of the strand tips, smoothed round the head."""
    tips = body[:, -1]
    az = np.arctan2(tips[:, 0] - centre[0], tips[:, 2] - centre[2])
    column = np.clip(((az + np.pi) / (2 * np.pi) * AZIMUTH_CELLS).astype(int), 0, AZIMUTH_CELLS - 1)
    low = np.full(AZIMUTH_CELLS, np.nan)
    for c in range(AZIMUTH_CELLS):
        y = tips[column == c, 1]
        if len(y) >= 6:
            low[c] = np.percentile(y, 4.0)
    known = ~np.isnan(low)
    if not known.any():
        return np.full(AZIMUTH_CELLS, tips[:, 1].min())
    x = np.arange(AZIMUTH_CELLS)
    low = np.interp(x, x[known], low[known], period=AZIMUTH_CELLS)
    return ndimage.gaussian_filter1d(low, _sigma(7.0)[0], mode="wrap")


def build_shells(strands: Strands, style: HairStyle, frame: HeadFrame) -> tuple[dict[str, np.ndarray], dict[str, np.ndarray]]:
    """(shells, lining): positions, normals, uv, colours (rgba) and indices; the shells are the outward layers, the lining is one dark surface wound inwards.

    Every layer is one grid over (azimuth, elevation) about the head centre. A smooth coverage field decides where hair
    is: it becomes the vertex alpha, so an edge is the contour of a smooth field and never a staircase of cells. Towards
    the hairline and the sides of the face the layers sink onto the scalp, and at a hem they roll into the lining, so
    no edge opens onto the dark inside.
    """
    centre = frame.centre
    layers = max(1, min(style.shell_layers, len(LAYER_SHADE)))
    flyaway = strands.extras.get("flyaway")
    body = strands.points if flyaway is None else strands.points[~flyaway]  # flyaways leave the outline to the strand render
    outer, count, _ = _cell_stats(body, centre)
    _, _, roots = _cell_stats(body[:, :1], centre)
    seen = (count >= 1).astype(float)
    has_root = np.isfinite(roots).astype(float)
    lo, hi = ELEVATION_RANGE
    el = lo + (np.arange(ELEVATION_CELLS) + 0.5) / ELEVATION_CELLS * (hi - lo)
    az = -np.pi + (np.arange(AZIMUTH_CELLS + 1) + 0.5) / AZIMUTH_CELLS * 2 * np.pi  # the last column repeats the first, so the texture can wrap
    wrap = np.arange(AZIMUTH_CELLS + 1) % AZIMUTH_CELLS
    cell_az = az[:AZIMUTH_CELLS]
    hanging = style.kind in ("afro", *BOB_KINDS)
    reach = _fill(_blur(outer, seen, 3.5), seen) if hanging else _blur(outer, seen, 3.5)
    scalp = _blur(np.where(has_root > 0, roots, 0.0), has_root, 12.0)
    reach = np.maximum(reach, scalp + 0.004)
    direction = np.stack(
        [np.cos(el)[None, :] * np.sin(cell_az)[:, None], np.broadcast_to(np.sin(el)[None, :], (AZIMUTH_CELLS, ELEVATION_CELLS)), np.cos(el)[None, :] * np.cos(cell_az)[:, None]],
        axis=-1,
    )
    smooth = lambda field, degrees: ndimage.gaussian_filter(field, _sigma(degrees), mode=("wrap", "nearest"))  # noqa: E731

    # where hair grows: above the hairline, then (for hair that hangs) wherever strands pass
    on_scalp = centre + direction * scalp[..., None]
    behind_ear = smoothstep(np.radians(84.0), np.radians(94.0), np.abs(cell_az))[:, None]
    below_eye = smoothstep(frame.eye_y + 0.004, frame.eye_y + 0.016, on_scalp[..., 1])
    above_line = smoothstep(-0.012, 0.012, on_scalp[..., 1] - hairline(frame, cell_az)[:, None])
    grows = smooth(above_line * np.maximum(below_eye, behind_ear), 3.0)
    hangs = smoothstep(0.3, 0.7, smooth(seen, 6.0))
    if style.kind == "afro":
        window = smoothstep(np.radians(105.0), np.radians(92.0), np.abs(cell_az))[:, None] * (1.0 - grows)  # the face and ears stay open
        open_cover = np.maximum(grows, 1.0 - window)
        # a round volume: the hem stops at the jaw, a little lower at the back
        edge = np.radians(-28.0) - np.radians(10.0) * smoothstep(np.radians(110.0), np.radians(150.0), np.abs(cell_az))
        cover = open_cover * (1.0 - smoothstep(edge[:, None], edge[:, None] - np.radians(8.0), el[None, :]))
    elif style.kind in BOB_KINDS:
        open_cover = np.maximum(grows, hangs)
        hem_y = _hem_height(body, centre)[:, None]
        cover = np.maximum(grows, hangs * smoothstep(hem_y - 0.004, hem_y + 0.006, centre[1] + reach * np.sin(el)[None, :]))
    else:
        open_cover = cover = grows
    front = smoothstep(np.radians(115.0), np.radians(80.0), np.abs(cell_az))[:, None]  # sides of the face: the volume closes onto the scalp
    sink = 1.0 - front * (1.0 - smoothstep(0.5, 0.97, smooth(open_cover, style.taper_deg)))
    roll = smoothstep(0.5, 0.97, smooth(cover, style.taper_deg * 0.7))  # a hem rolls into the lining
    alpha = smoothstep(0.12, 0.88, smooth(cover, 1.5))  # a ramp of a few cells, so the alpha contour is not quantised to one cell
    lining_alpha = smoothstep(0.12, 0.88, smooth(open_cover, 1.5)) if style.kind == "afro" else alpha
    depth = np.clip(reach - scalp, 0.004, style.shell_depth_cm * 1e-2)
    drawn = cover > 0.5
    mean_reach = float(reach[drawn].mean()) if drawn.any() else 0.1
    tile_cm = 9.0 if style.kind == "afro" else 5.0
    reps_u = max(1, round(2 * np.pi * mean_reach / (tile_cm * 1e-2)))
    reps_v = max(1, round((hi - lo) * mean_reach / (tile_cm * 1e-2)))

    parts: dict[bool, dict[str, list[np.ndarray]]] = {False: {k: [] for k in KEYS}, True: {k: [] for k in KEYS}}
    verts_per_layer = (AZIMUTH_CELLS + 1) * ELEVATION_CELLS
    ids = np.arange(verts_per_layer).reshape(AZIMUTH_CELLS + 1, ELEVATION_CELLS)
    quad = np.stack([ids[:-1, :-1], ids[1:, :-1], ids[:-1, 1:], ids[1:, 1:]], axis=-1)

    def triangles(coverage: np.ndarray) -> np.ndarray:
        live = (coverage > 0.0)[wrap]
        ok = np.stack([live[:-1, :-1], live[1:, :-1], live[:-1, 1:], live[1:, 1:]], axis=-1).any(axis=-1)
        q = quad[ok]
        return np.concatenate([q[:, [0, 1, 2]], q[:, [1, 3, 2]]])

    tri_shell, tri_lining = triangles(alpha), triangles(lining_alpha)
    lining_offset = np.maximum(reach - depth * 0.95 - scalp, 0.0)
    # one more surface under the deepest layer, wound inwards and dark: what shows through a gap is hair, not the sky
    for k in range(layers + 1):
        lining = k == layers
        f = 0.95 if lining else (0.0 if layers == 1 else 0.9 * k / (layers - 1))
        offset = np.maximum(reach - depth * f - scalp, 0.0)
        offset = lining_offset if lining else lining_offset + (offset - lining_offset) * roll
        radius = scalp + 0.0015 * (k + 1) + offset * sink
        grid = (centre + direction * radius[..., None])[wrap]
        normal = _normals(grid[:AZIMUTH_CELLS], direction)
        normal = np.concatenate([normal, normal[:1]])
        u = (az + np.pi) / (2 * np.pi) * reps_u + 0.37 * k
        v = (el - lo) / (hi - lo) * reps_v + 0.21 * k
        shade = LINING_SHADE if lining else (LAYER_SHADE[k] if layers > 1 else 1.0)
        shade_grid = (shade * (0.62 + 0.38 * sink))[wrap]  # hair is darker where it meets the scalp
        part = parts[lining]
        base = sum(len(a) for a in part["positions"])
        part["positions"].append(grid.reshape(-1, 3))
        part["normals"].append((-normal if lining else normal).reshape(-1, 3))
        part["uv"].append(np.stack(np.broadcast_arrays(u[:, None], v[None, :]), axis=-1).reshape(-1, 2))
        part["colours"].append(np.stack([shade_grid] * 3 + [(lining_alpha if lining else alpha)[wrap]], axis=-1).reshape(-1, 4))
        part["indices"].append((tri_lining[:, ::-1] if lining else tri_shell) + base)
    return tuple(_compact({key: np.concatenate(part[key]) for key in KEYS}) for part in (parts[False], parts[True]))  # type: ignore[return-value]


def _compact(part: dict[str, np.ndarray]) -> dict[str, np.ndarray]:
    """Drop the vertices no triangle uses, flatten the indices and store the colours as 8-bit normalised RGBA."""
    flat = part["indices"].reshape(-1)
    used, inverse = np.unique(flat, return_inverse=True)
    out = {key: part[key][used].astype(np.float32) for key in ("positions", "normals", "uv")}
    out["colours"] = (np.clip(part["colours"][used], 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)
    out["indices"] = inverse.astype(np.uint32)
    return out
