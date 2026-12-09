"""Seam-free 3D value noise sampled at world positions (so texture detail has the same scale everywhere)."""

from __future__ import annotations

import numpy as np
from scipy import ndimage


class Noise3D:
    def __init__(self, seed: int, lattice: int = 48) -> None:
        rng = np.random.default_rng(seed)
        self.lattice = lattice
        self.values = rng.random((lattice, lattice, lattice)).astype(np.float32)

    def sample(self, points: np.ndarray, frequency: float) -> np.ndarray:
        """Smooth noise in [0, 1] at points (..., 3) in metres; frequency is cycles per metre."""
        flat = (points.reshape(-1, 3) * frequency).T.astype(np.float64)
        flat = flat + 1000.0
        out = ndimage.map_coordinates(self.values, flat, order=1, mode="grid-wrap")
        return out.reshape(points.shape[:-1]).astype(np.float32)

    def fbm(self, points: np.ndarray, frequency: float, octaves: int = 4, gain: float = 0.5) -> np.ndarray:
        total = np.zeros(points.shape[:-1], dtype=np.float32)
        amp, norm = 1.0, 0.0
        for k in range(octaves):
            total += amp * self.sample(points + k * 7.31, frequency * (2.0**k))
            norm += amp
            amp *= gain
        return total / norm


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _hash3(ix: np.ndarray, iy: np.ndarray, iz: np.ndarray, seed: int) -> np.ndarray:
    """Integer lattice hash to uint32."""
    with np.errstate(over="ignore"):
        h = (
            ix.astype(np.uint32) * np.uint32(73856093)
            ^ iy.astype(np.uint32) * np.uint32(19349663)
            ^ iz.astype(np.uint32) * np.uint32(83492791)
            ^ np.uint32(seed * 2654435761 % (1 << 32))
        )
        h ^= h >> np.uint32(15)
        h *= np.uint32(2246822519)
        h ^= h >> np.uint32(13)
        h *= np.uint32(3266489917)
        h ^= h >> np.uint32(16)
    return h


def worley(points: np.ndarray, cell: float, seed: int = 1, chunk: int = 400_000) -> tuple[np.ndarray, np.ndarray]:
    """Cellular noise at points (..., 3) in metres: distance to the nearest feature point (in cells) and that cell's random value in [0, 1]."""
    flat = points.reshape(-1, 3).astype(np.float32) / np.float32(cell)
    dist = np.empty(len(flat), dtype=np.float32)
    rnd = np.empty(len(flat), dtype=np.float32)
    scale = np.float32(1.0 / 4294967296.0)
    for lo in range(0, len(flat), chunk):
        p = flat[lo : lo + chunk]
        base = np.floor(p).astype(np.int64)
        best = np.full(len(p), 1e9, dtype=np.float32)
        best_r = np.zeros(len(p), dtype=np.float32)
        for dz in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    cx, cy, cz = base[:, 0] + dx, base[:, 1] + dy, base[:, 2] + dz
                    h = _hash3(cx, cy, cz, seed)
                    fx = (h & np.uint32(1023)).astype(np.float32) / 1024.0
                    fy = ((h >> np.uint32(10)) & np.uint32(1023)).astype(np.float32) / 1024.0
                    fz = ((h >> np.uint32(20)) & np.uint32(1023)).astype(np.float32) / 1024.0
                    d2 = (cx + fx - p[:, 0]) ** 2 + (cy + fy - p[:, 1]) ** 2 + (cz + fz - p[:, 2]) ** 2
                    better = d2 < best
                    best = np.where(better, d2, best)
                    best_r = np.where(better, _hash3(cx, cy, cz, seed + 7).astype(np.float32) * scale, best_r)
        dist[lo : lo + chunk] = np.sqrt(best)
        rnd[lo : lo + chunk] = best_r
    return dist.reshape(points.shape[:-1]), rnd.reshape(points.shape[:-1])
