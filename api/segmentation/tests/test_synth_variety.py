import numpy as np

from benchmark.synth import variety as V
from benchmark.synth.render import Look


def test_the_clothes_mix_is_mostly_skin_and_fitted_and_every_draw_repeats_from_its_seed():
    styles = [V.draw_clothes(np.random.default_rng(i)).style for i in range(400)]
    assert sum(s in ("skin", "fitted") for s in styles) / 400 > 0.75
    assert V.draw_clothes(np.random.default_rng(3)) == V.draw_clothes(np.random.default_rng(3))


def test_a_front_pose_spreads_the_arms_and_a_side_pose_keeps_them_near_the_body():
    front = [V.draw_pose(np.random.default_rng(i), "front") for i in range(50)]
    side = [V.draw_pose(np.random.default_rng(i), "side") for i in range(50)]
    assert min(min(p.arm_deg) for p in front) >= 8 and max(max(p.arm_deg) for p in side) <= 12
    assert max(abs(p.yaw_deg) for p in front + side) < 12


def test_a_silhouette_fills_a_closed_triangle_mesh_and_degrading_it_keeps_the_person():
    v = np.array([[0.0, 0, 0], [0.4, 0, 0], [0.2, 0, 1.7], [0.2, 0.3, 0.8]])  # a tetrahedron as tall as a person
    faces = np.array([[0, 1, 2], [0, 1, 3], [1, 2, 3], [0, 2, 3]])
    mask = V.silhouette(v, faces, "front", Look(fill=0.85))
    assert mask.shape == (960, 720) and mask.sum() > 5000
    out = V.degrade(mask, np.random.default_rng(1))
    assert out.dtype == bool and 0.7 * mask.sum() < out.sum() < 1.5 * mask.sum()


def test_a_turned_body_keeps_its_height_and_moves_only_in_the_floor_plane():
    v = np.random.default_rng(0).normal(size=(20, 3))
    t = V.turned(v, 20.0)
    assert np.allclose(t[:, 2], v[:, 2]) and not np.allclose(t[:, :2], v[:, :2])
    assert np.allclose(V.turned(t, -20.0), v)


def test_clothes_push_a_body_outwards_and_skin_leaves_it_alone():
    v = np.array([[x, y, z] for x in (-0.1, 0.1) for y in (-0.1, 0.1) for z in np.linspace(0, 1.7, 6)])
    faces = np.array([[i, (i + 1) % len(v), (i + 2) % len(v)] for i in range(len(v))])
    region = np.ones(len(v), int)
    limbs = {"lowerarm": np.zeros(len(v), bool), "lowerleg": np.zeros(len(v), bool)}
    rng = np.random.default_rng(0)
    assert np.allclose(V.clothed(v, faces, region, limbs, V.Clothes("skin", 0, 0, False, False), rng), v)
    assert np.abs(V.clothed(v, faces, region, limbs, V.Clothes("loose", 5.0, 5.0, False, False), rng) - v).max() > 0.005
