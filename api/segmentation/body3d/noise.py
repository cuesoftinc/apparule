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
