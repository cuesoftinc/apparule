"""UV baking and noise, which need scipy and OpenCV on top of numpy."""

import numpy as np
import pytest

from body3d.noise import Noise3D, smoothstep
from body3d.uvbake import bake_attributes, dilate, triangle_id_map


def test_triangle_id_map_covers_the_triangle_only():
    uv = np.array([[0.1, 0.1], [0.9, 0.1], [0.1, 0.9]])
    ids = triangle_id_map(uv, np.array([[0, 1, 2]]), 64)
    assert ids[10, 10] == 0
    assert ids[60, 60] == -1


def test_bake_interpolates_vertex_attributes():
    uv = np.array([[0.0, 0.0], [1.0, 0.0], [0.0, 1.0]])
    attributes = np.array([[0.0], [1.0], [0.0]])
    baked, covered = bake_attributes(uv, np.array([[0, 1, 2]]), attributes, 64)
    assert covered.sum() > 1500
    row = 56
    assert covered[row, 8] and covered[row, 48]
    assert baked[row, 8, 0] == pytest.approx(8.5 / 64, abs=0.02)
    assert baked[row, 48, 0] == pytest.approx(48.5 / 64, abs=0.02)


def test_dilate_fills_beyond_the_island():
    image = np.zeros((16, 16, 1), dtype=np.float32)
    covered = np.zeros((16, 16), dtype=bool)
    image[6:10, 6:10] = 1.0
    covered[6:10, 6:10] = True
    filled = dilate(image, covered)
    assert filled[5, 8, 0] == 1.0


def test_noise_is_deterministic_and_continuous():
    noise = Noise3D(seed=3)
    points = np.random.default_rng(0).uniform(0, 1, (200, 3)).astype(np.float32)
    first = noise.sample(points, 40.0)
    assert np.array_equal(first, Noise3D(seed=3).sample(points, 40.0))
    nearby = noise.sample(points + 1e-5, 40.0)
    assert np.abs(first - nearby).max() < 1e-2
    assert first.std() > 0.02


def test_smoothstep_clamps():
    x = np.array([-1.0, 0.5, 2.0])
    assert smoothstep(0.0, 1.0, x).tolist() == [0.0, 0.5, 1.0]
