"""Tape-measure truth on shapes of known size (pure numpy, no Anny)."""

import numpy as np
import pytest

from benchmark.body_truth import JOINTS, BodyTape
from benchmark.slicing import Loop, Mesh, arc_down, hull_perimeter, loop_around, polyline_length

UP = np.array([0.0, 0.0, 1.0])


def cylinder(radius: float, height: float, sides: int = 256, centre=(0.0, 0.0), z0: float = 0.0) -> tuple[np.ndarray, np.ndarray]:
    """A closed prism with `sides` flat faces, standing on z0."""
    a = np.linspace(0, 2 * np.pi, sides, endpoint=False)
    ring = np.stack([centre[0] + radius * np.cos(a), centre[1] + radius * np.sin(a)], axis=1)
    verts = np.concatenate([np.c_[ring, np.full(sides, z0)], np.c_[ring, np.full(sides, z0 + height)], [[*centre, z0], [*centre, z0 + height]]])
    bottom, top = 2 * sides, 2 * sides + 1
    faces = []
    for i in range(sides):
        j = (i + 1) % sides
        faces += [(i, j, sides + j), (i, sides + j, sides + i), (bottom, j, i), (top, sides + i, sides + j)]
    return verts, np.array(faces)


def polygon_perimeter(radius: float, sides: int) -> float:
    return 2 * sides * radius * np.sin(np.pi / sides)


def tape(vertices: np.ndarray, faces: np.ndarray) -> BodyTape:
    return BodyTape(vertices, faces, {j: np.zeros(3) for j in JOINTS})


def test_hull_perimeter_of_a_cylinder_section_is_its_circumference():
    v, f = cylinder(0.15, 1.0)
    (loop,) = Mesh(v, f).section([0, 0, 0.5], UP)
    assert hull_perimeter(loop, UP) == pytest.approx(polygon_perimeter(0.15, 256), rel=1e-6)
    assert hull_perimeter(loop, UP) == pytest.approx(2 * np.pi * 0.15, rel=1e-3)


def test_a_cut_through_two_cylinders_gives_two_loops_and_the_tape_picks_the_one_it_surrounds():
    v1, f1 = cylinder(0.05, 1.0, centre=(-0.3, 0.0))
    v2, f2 = cylinder(0.12, 1.0, centre=(0.3, 0.0))
    mesh = Mesh(np.concatenate([v1, v2]), np.concatenate([f1, f2 + len(v1)]))
    loops = mesh.section([0, 0, 0.4], UP)
    assert len(loops) == 2
    thin = loop_around(loops, UP, np.array([-0.3, 0.0, 0.4]))
    assert hull_perimeter(thin, UP) == pytest.approx(2 * np.pi * 0.05, rel=1e-3)
    assert loop_around(loops, UP, np.array([0.0, 0.0, 0.4])) is None


def test_a_limb_is_taped_square_to_its_axis_even_when_it_leans():
    v, f = cylinder(0.05, 0.6)
    tilt = np.radians(35)
    rot = np.array([[1, 0, 0], [0, np.cos(tilt), -np.sin(tilt)], [0, np.sin(tilt), np.cos(tilt)]])
    v = v @ rot.T
    axis = rot @ UP
    girth = tape(v, f).limb_girth(rot @ np.array([0.0, 0.0, 0.3]), axis)
    assert girth == pytest.approx(2 * np.pi * 0.05, rel=1e-3)
    # a horizontal tape on the same leaning limb reads longer, which is why limbs are cut square
    assert tape(v, f).limb_girth(rot @ np.array([0.0, 0.0, 0.3]), UP) > girth * 1.1


def test_trunk_girth_reads_the_loop_around_the_body_centre():
    v, f = cylinder(0.14, 1.7)
    t = tape(v, f)
    assert t.trunk_girth(0.9) == pytest.approx(2 * np.pi * 0.14, rel=1e-3)
    assert t.trunk_girth(2.5) is None  # above the body


def test_stature_is_the_height_of_the_mesh():
    v, f = cylinder(0.14, 1.7, z0=-0.8)
    assert tape(v, f).stature == pytest.approx(1.7)


def test_arc_down_follows_the_front_face_from_the_top_to_the_height():
    y = np.array([-0.1, -0.1, 0.1, 0.1])
    z = np.array([1.0001, 0.0, 0.0, 1.0])
    loop = Loop(np.stack([np.zeros(4), y, z], axis=1))  # a flat section, front at -y
    assert arc_down(loop, 1.5, 0.4, 1, -1.0) == pytest.approx(1.0001 - 0.4, abs=1e-6)


def test_arc_down_starts_on_the_front_crossing_of_the_start_height():
    # the loop crosses the start height at the back (1.0) and the front (0.9999): the tape starts on the front
    y = np.array([0.1, 0.1, -0.1, -0.1])
    z = np.array([1.0, 0.0, 0.0, 0.9999])
    loop = Loop(np.stack([np.zeros(4), y, z], axis=1))
    assert arc_down(loop, 1.5, 0.4, 1, -1.0) == pytest.approx(0.9999 - 0.4, abs=1e-3)


def test_arc_down_goes_down_the_front_not_over_the_top():
    # a loop whose back top is the highest point: starting there and ending on the front would cross the head
    y = np.array([0.1, 0.1, -0.1, -0.1, -0.1])
    z = np.array([1.0, 0.0, 0.0, 0.5, 0.99])
    loop = Loop(np.stack([np.zeros(5), y, z], axis=1))
    assert arc_down(loop, 1.5, 0.2, 1, -1.0) == pytest.approx(0.99 - 0.2, abs=1e-3)


def test_polyline_length():
    assert polyline_length(np.array([[0, 0, 0], [3, 4, 0], [3, 4, 12]])) == pytest.approx(17.0)
