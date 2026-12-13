"""Hair cards for a character: curved patches laid in layers between the skull and the hair's outer surface, textured with coiled-hair clumps.

The outer surface is carved from the reference photos (`tools/character_hair.py`); each card is a small grid whose corners sit on one layer of that surface, so the cards follow the
head's real volume. Inner layers are darker, outer layers carry the highlights. The alpha-masked atlas is generated here (no third-party hair art).
"""

from __future__ import annotations

from dataclasses import dataclass

import cv2
import numpy as np

from .body import BodyGeometry
from .character import Character, head_frame

LAYERS = (0.28, 0.5, 0.74, 0.97, 1.12)
TILES = 4
TILE_PX = 512
GRID = 4  # vertices per card side


@dataclass
class HairCards:
    positions: np.ndarray  # (N, 3) float32
    normals: np.ndarray
    uv: np.ndarray  # glTF convention, v down
    indices: np.ndarray  # (M, 3) uint32
    atlas: np.ndarray  # (H, W, 4) uint8 RGBA


def _coil_tile(rng: np.random.Generator, radius: float, strands: int, shade: float, base_rgb: np.ndarray) -> np.ndarray:
    """One tile: a clump of coiled strands. RGBA uint8; alpha is hard-edged so the glTF alpha mask cuts clean."""
    n = TILE_PX
    colour = np.zeros((n, n, 3), np.float32)
    alpha = np.zeros((n, n), np.float32)
    t = np.linspace(0, 1, 64)
    for _ in range(strands):
        x0, y0 = rng.uniform(0.08, 0.92) * n, rng.uniform(0.1, 0.95) * n
        ang = rng.uniform(0, 2 * np.pi)
        run = rng.uniform(0.10, 0.30) * n
        r = radius * rng.uniform(0.7, 1.3)
        turns = rng.uniform(1.6, 3.4)
        phase = rng.uniform(0, 2 * np.pi)
        along = t * run
        px = x0 + np.cos(ang) * along - np.sin(ang) * r * np.sin(turns * 2 * np.pi * t + phase)
        py = y0 + np.sin(ang) * along + np.cos(ang) * r * np.cos(turns * 2 * np.pi * t + phase) * 0.8
        pts = np.stack([px, py], axis=1).astype(np.float32).reshape(-1, 1, 2)
        thick = int(rng.integers(3, 6))
        tone = shade * rng.uniform(0.7, 1.45)
        c = tuple(float(v) for v in np.clip(base_rgb * tone, 0, 1))
        layer = np.zeros((n, n, 3), np.float32)
        mask = np.zeros((n, n), np.uint8)
        cv2.polylines(layer, [np.round(pts * 4).astype(np.int32)], False, c, thickness=thick, lineType=cv2.LINE_AA, shift=2)
        cv2.polylines(mask, [np.round(pts * 4).astype(np.int32)], False, 255, thickness=thick, lineType=cv2.LINE_AA, shift=2)
        m = mask.astype(np.float32) / 255.0
        colour = colour * (1 - m[..., None]) + layer * m[..., None]
        alpha = np.maximum(alpha, m)
    # soft clump falloff towards the tile edge so cards do not show square borders
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    edge = np.clip(1.0 - np.maximum(np.abs(xx - n / 2), np.abs(yy - n / 2)) / (n / 2), 0, 1)
    alpha = alpha * np.clip(edge * 6.0, 0, 1)
    return np.dstack([np.clip(colour, 0, 1), alpha])


def make_atlas(radius_px: float, strands: int, seed: int, base_rgb: tuple[int, int, int]) -> np.ndarray:
    rng = np.random.default_rng(seed)
    base = np.array(base_rgb, np.float32) / 255.0
    atlas = np.zeros((len(LAYERS) * TILE_PX, TILES * TILE_PX, 4), np.uint8)
    for row, f in enumerate(LAYERS):
        shade = 0.40 + 0.80 * min(f, 1.0)
        for col in range(TILES):
            tile = _coil_tile(rng, radius_px, strands, shade, base)
            rgb = (np.clip(tile[..., :3], 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)  # sRGB texture
            a = (tile[..., 3] > 0.5).astype(np.uint8) * 255
            atlas[row * TILE_PX : (row + 1) * TILE_PX, col * TILE_PX : (col + 1) * TILE_PX] = np.dstack([rgb, a])
    return atlas


N_EL, N_AZ = 56, 120  # the hair hull grid's elevations and azimuths (the same grid tools/character_hair.py writes)
EL_MIN = np.radians(-12.0)


def _lookup(grid: np.ndarray, d: np.ndarray) -> np.ndarray:
    """Bilinear lookup of an (el, az) grid at unit directions d (n, 3); azimuth 0 faces +z."""
    el = np.arcsin(np.clip(d[:, 1], -1, 1))
    az = np.mod(np.arctan2(d[:, 0], d[:, 2]), 2 * np.pi)
    fe = np.clip((el - EL_MIN) / (np.pi / 2 - EL_MIN) * (N_EL - 1), 0, N_EL - 1 - 1e-6)
    fa = az / (2 * np.pi) * N_AZ
    e0, a0 = np.floor(fe).astype(int), np.floor(fa).astype(int)
    te, ta = fe - e0, fa - a0
    a1 = (a0 + 1) % N_AZ
    a0 = a0 % N_AZ
    return grid[e0, a0] * (1 - te) * (1 - ta) + grid[e0 + 1, a0] * te * (1 - ta) + grid[e0, a1] * (1 - te) * ta + grid[e0 + 1, a1] * te * ta


def build_cards(geom: BodyGeometry, ch: Character, seed: int = 11, rgb: tuple[int, int, int] | None = None) -> HairCards | None:
    spec = ch.hair
    if spec is None:
        return None
    rng = np.random.default_rng(seed)
    origin, unit = head_frame(geom)
    centre = origin + spec["centre_local"] * unit
    hull = spec["hull"] * unit
    skull = spec["skull"] * unit
    face_ids = np.nonzero(geom.head_face & (geom.part == 0))[0]
    tri = geom.vertices[geom.faces[face_ids]]
    area = np.linalg.norm(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), axis=1) / 2
    centroid = tri.mean(axis=1)
    d = centroid - centre
    d /= np.linalg.norm(d, axis=1, keepdims=True)
    length = np.clip(_lookup(hull, d) - _lookup(skull, d), 0, None) * np.clip((np.arcsin(d[:, 1]) + 0.21) / 0.3, 0, 1) * spec.get("length_scale", 1.0)
    # hair coverage from the photos, looked up at the face's head-atlas position
    from .headuv import corner_uv

    uv = corner_uv(geom.vertices, geom.faces[face_ids], origin, unit).mean(axis=1)
    cov_img = spec["coverage"].copy()
    edge = max(1, cov_img.shape[1] * 40 // 1024)  # no photo sees the back of the head: the atlas seam strip takes the coverage beside it
    cov_img[:, :edge] = cov_img[:, edge : edge + 1]
    cov_img[:, -edge:] = cov_img[:, -edge - 1 : -edge]
    ch_h, ch_w = cov_img.shape
    cu = np.clip(np.mod(uv[:, 0], 1.0) * (ch_w - 1), 0, ch_w - 1).astype(int)
    cv = np.clip((1.0 - uv[:, 1]) * (ch_h - 1), 0, ch_h - 1).astype(int)
    coverage = cov_img[cv, cu].astype(np.float32) / 255.0
    el = np.arcsin(d[:, 1])
    weight = area * (coverage > 0.35) * (length > spec["min_length_m"]) * (el > np.radians(-6.0))
    if weight.sum() <= 0:
        return None
    prob = weight / weight.sum()
    positions, normals, uvs, indices = [], [], [], []
    base = 0
    card_w = spec["card_m"]
    grow = spec.get("length_scale", 1.0)
    total = int(spec["cards_per_layer"])
    for layer, f in enumerate(LAYERS):
        count = int(total * (0.8, 1.0, 1.0, 1.3, 0.55)[layer])
        picks = rng.choice(len(face_ids), size=count, p=prob)
        r1, r2 = rng.random(count), rng.random(count)
        flip = r1 + r2 > 1
        r1, r2 = np.where(flip, 1 - r1, r1), np.where(flip, 1 - r2, r2)
        tv = tri[picks]
        pts = tv[:, 0] + (tv[:, 1] - tv[:, 0]) * r1[:, None] + (tv[:, 2] - tv[:, 0]) * r2[:, None]
        d0 = pts - centre
        d0 /= np.linalg.norm(d0, axis=1, keepdims=True)
        up = np.array([0.0, 1.0, 0.0])
        t1 = np.cross(d0, up)
        t1 /= np.maximum(np.linalg.norm(t1, axis=1, keepdims=True), 1e-6)
        t2 = np.cross(t1, d0)
        theta = rng.uniform(0, np.pi, count)  # random in-plane rotation of the card
        ax = np.cos(theta)[:, None] * t1 + np.sin(theta)[:, None] * t2
        ay = -np.sin(theta)[:, None] * t1 + np.cos(theta)[:, None] * t2
        radius_here = np.maximum(_lookup(skull, d0), 0.05)
        half = (card_w * rng.uniform(0.8, 1.25, count) / 2)[:, None] / radius_here[:, None]
        s = np.linspace(-1, 1, GRID)
        gx, gy = np.meshgrid(s, s)
        for k in range(count):
            dirs = d0[k] + (gx.reshape(-1, 1) * ax[k] + gy.reshape(-1, 1) * ay[k]) * half[k]
            dirs /= np.linalg.norm(dirs, axis=1, keepdims=True)
            lk = np.clip(_lookup(hull, dirs) - _lookup(skull, dirs), 0, None) * np.clip((np.arcsin(dirs[:, 1]) + 0.21) / 0.3, 0, 1) * grow
            rad = _lookup(skull, dirs) + f * lk + 0.0015 * (layer + 1)
            p = centre + dirs * rad[:, None]
            positions.append(p)
            normals.append(dirs)
            col = int(rng.integers(TILES))
            u = (col + 0.02 + 0.96 * (gx.reshape(-1) * 0.5 + 0.5)) / TILES
            v = (layer + 0.02 + 0.96 * (gy.reshape(-1) * 0.5 + 0.5)) / len(LAYERS)
            uvs.append(np.stack([u, v], axis=1))
            idx = np.arange(GRID * GRID).reshape(GRID, GRID) + base
            quad = np.stack([idx[:-1, :-1], idx[:-1, 1:], idx[1:, 1:], idx[1:, :-1]], axis=-1).reshape(-1, 4)
            indices.append(np.concatenate([quad[:, [0, 1, 2]], quad[:, [0, 2, 3]]]))
            base += GRID * GRID
    return HairCards(
        positions=np.concatenate(positions).astype(np.float32),
        normals=np.concatenate(normals).astype(np.float32),
        uv=np.concatenate(uvs).astype(np.float32),
        indices=np.concatenate(indices).astype(np.uint32),
        atlas=make_atlas(spec["coil_radius_px"], spec["strands"], spec["atlas_seed"], rgb or tuple(spec["rgb"])),
    )
