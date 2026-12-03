import numpy as np

from tryon.geometry import RING_COLUMNS, hull_perimeter, hull_radial, plane_section, ring_perimeter


def circle(r, n=360, c=(0.0, 0.0)):
    t = np.linspace(0, 2 * np.pi, n, endpoint=False)
    return np.stack([c[0] + r * np.cos(t), c[1] + r * np.sin(t)], axis=1)


def test_hull_perimeter_of_circle():
    assert abs(hull_perimeter(circle(10.0)) - 2 * np.pi * 10.0) < 0.05


def test_hull_perimeter_ignores_interior_points():
    pts = np.concatenate([circle(10.0), circle(4.0)])
    assert abs(hull_perimeter(pts) - 2 * np.pi * 10.0) < 0.05


def test_hull_perimeter_needs_three_points():
    assert hull_perimeter(np.zeros((2, 2))) == 0.0


def test_hull_radial_of_ellipse():
    t = np.linspace(0, 2 * np.pi, 720, endpoint=False)
    ell = np.stack([12.0 * np.cos(t), 8.0 * np.sin(t)], axis=1)
    c, r, per = hull_radial(ell, RING_COLUMNS)
    assert np.allclose(c, 0.0, atol=0.05)
    assert abs(r[0] - 12.0) < 0.05 and abs(r[RING_COLUMNS // 4] - 8.0) < 0.05
    assert abs(ring_perimeter(r) - per) < 0.3


def test_plane_section_of_a_box():
    v = np.array([[x, y, z] for x in (-1.0, 1.0) for y in (-1.0, 1.0) for z in (0.0, 4.0)])
    f = np.array([[0, 1, 3], [0, 3, 2], [4, 6, 7], [4, 7, 5], [0, 4, 5], [0, 5, 1], [2, 3, 7], [2, 7, 6], [0, 2, 6], [0, 6, 4], [1, 5, 7], [1, 7, 3]])
    pts = plane_section(v, f, np.ones(len(f), bool), np.array([0.0, 0.0, 2.0]), np.array([0.0, 0.0, 1.0]))
    assert len(pts) > 0 and np.allclose(pts[:, 2], 2.0)
    assert np.allclose(np.abs(pts[:, :2]).max(), 1.0)


def test_plane_section_honours_face_mask():
    v = np.array([[0.0, 0.0, -1.0], [1.0, 0.0, 1.0], [0.0, 1.0, 1.0]])
    f = np.array([[0, 1, 2]])
    out = plane_section(v, f, np.array([False]), np.zeros(3), np.array([0.0, 0.0, 1.0]))
    assert len(out) == 0
