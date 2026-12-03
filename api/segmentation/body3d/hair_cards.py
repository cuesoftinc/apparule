"""Hair for real-time viewers: alpha-masked ribbons that follow the strand guides, with a procedural fibre texture.

The Cycles renderer uses the full strands; glTF has no strand primitive, so the viewers get one ribbon per clump guide
(a few thousand, 4 to 12 points each) textured with many fine fibres (coiled for afro hair, straight or wavy otherwise).
"""

from __future__ import annotations

import numpy as np

from .hair import HairStyle, Strands

ATLAS_VARIANTS = 4
TILE_W, TILE_H = 256, 512


def fibre_atlas(kind: str, colour_srgb: tuple[int, int, int], seed: int = 5) -> np.ndarray:
    """(TILE_H, TILE_W * ATLAS_VARIANTS, 4) uint8 RGBA: fibres on a transparent ground, root (v = 0) at the top."""
    rng = np.random.default_rng(seed)
    out = np.zeros((TILE_H, TILE_W * ATLAS_VARIANTS, 4), dtype=np.float32)
    ys = np.arange(TILE_H, dtype=np.float32)[:, None]
    base = np.array(colour_srgb, dtype=np.float32) / 255.0
    coil = kind == "afro"
    for v in range(ATLAS_VARIANTS):
        alpha = np.zeros((TILE_H, TILE_W), dtype=np.float32)
        rgb = np.zeros((TILE_H, TILE_W, 3), dtype=np.float32)
        xs = np.arange(TILE_W, dtype=np.float32)[None, :]
        count = 110 if coil else 140
        for _ in range(count):
            x0 = rng.uniform(0.04, 0.96) * TILE_W
            length = rng.uniform(0.62, 1.0) * TILE_H
            if coil:
                wave = rng.uniform(16.0, 30.0)
                amp = rng.uniform(5.0, 11.0)
                phase = rng.uniform(0, 2 * np.pi)
                xf = x0 + amp * np.sin(2 * np.pi * ys / wave + phase) + 3.0 * np.sin(2 * np.pi * ys / 97.0 + phase * 1.7)
                width = 1.5
            else:
                xf = x0 + rng.uniform(-14, 14) * (ys / TILE_H) + rng.uniform(1.0, 3.0) * np.sin(2 * np.pi * ys / rng.uniform(80, 200) + rng.uniform(0, 6.28))
                width = 1.2
            d = np.abs(xs - xf)
            cover = np.clip(1.0 - (d - width * 0.5) / 0.8, 0.0, 1.0) * (ys < length) * np.clip((length - ys) / 40.0, 0.0, 1.0)
            tone = rng.uniform(0.65, 1.25)
            rgb = np.where(cover[..., None] > alpha[..., None], base[None, None, :] * tone, rgb)
            alpha = np.maximum(alpha, cover)
        shade = 0.55 + 0.45 * np.sqrt(ys / TILE_H)  # roots sit in shadow
        out[:, v * TILE_W : (v + 1) * TILE_W, :3] = np.clip(rgb * shade[..., None], 0, 1)
        out[:, v * TILE_W : (v + 1) * TILE_W, 3] = alpha
    out[..., :3] = np.where(out[..., 3:4] > 0, out[..., :3], base[None, None, :] * 0.6)
    return (out * 255.0 + 0.5).astype(np.uint8)


def build_cards(strands: Strands, style: HairStyle, head_centre: np.ndarray, seed: int = 11) -> dict[str, np.ndarray]:
    """One ribbon per clump guide: positions, normals, uv, indices."""
    rng = np.random.default_rng(seed)
    if strands.guide is None or style.cards <= 0:
        raise ValueError("strands carry no guides")
    first = np.unique(strands.clump, return_index=True)[1] if strands.clump.max() > 0 else np.arange(len(strands.points))
    pick = rng.permutation(first)[: style.cards]
    guide = strands.guide[pick].astype(np.float64)
    k = style.card_points
    sel = np.linspace(0, guide.shape[1] - 1, k).round().astype(int)
    g = guide[:, sel]
    n, _, _ = g.shape
    tangent = np.gradient(g, axis=1)
    tangent /= np.maximum(np.linalg.norm(tangent, axis=-1, keepdims=True), 1e-9)
    outward = g - head_centre
    outward /= np.maximum(np.linalg.norm(outward, axis=-1, keepdims=True), 1e-9)
    side = np.cross(tangent, outward)
    side /= np.maximum(np.linalg.norm(side, axis=-1, keepdims=True), 1e-9)
    normal = np.cross(side, tangent)
    t = np.linspace(0, 1, k)[None, :, None]
    half = 0.5 * style.card_width_cm * 1e-2 * (0.8 + 0.4 * rng.random((n, 1, 1))) * (1.0 - 0.45 * t**2)
    left, right = g - side * half, g + side * half
    pos = np.stack([left, right], axis=2).reshape(n, k * 2, 3)
    nrm = np.repeat(normal, 2, axis=1)
    v = np.repeat(np.linspace(0, 1, k)[None, :], n, axis=0)
    variant = rng.integers(0, ATLAS_VARIANTS, size=n)
    u0 = (variant / ATLAS_VARIANTS)[:, None]
    u_left = np.repeat(u0, k, axis=1)
    u_right = u_left + 1.0 / ATLAS_VARIANTS
    uv = np.stack([np.stack([u_left, u_right], axis=2).reshape(n, k * 2), np.repeat(v, 2, axis=1)], axis=-1)
    idx = []
    for seg in range(k - 1):
        a, b, c, d = 2 * seg, 2 * seg + 1, 2 * seg + 2, 2 * seg + 3
        idx.append([a, b, c])
        idx.append([b, d, c])
    idx = np.array(idx)
    offsets = (np.arange(n) * (2 * k))[:, None, None]
    indices = (idx[None] + offsets).reshape(-1, 3)
    return {
        "positions": pos.reshape(-1, 3).astype(np.float32),
        "normals": nrm.reshape(-1, 3).astype(np.float32),
        "uv": uv.reshape(-1, 2).astype(np.float32),
        "indices": indices.astype(np.uint32),
    }
