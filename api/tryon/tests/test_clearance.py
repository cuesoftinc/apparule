import numpy as np
import pytest

from tryon.body import TORSO, Body
from tryon.clearance import BodySurface, garment_clearance, push_clear, stuck_faces, uncovered
from tryon.garment import LIMB_DEPTH, _runs_through_body

H = 5.0


def box_body(h: float = H) -> Body:
    """A closed cube of half-width h, outward wound."""
    v = np.array([[x, y, z] for x in (-h, h) for y in (-h, h) for z in (-h, h)], float)
    quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    f = []
    for a, b, c, d in quads:
        f += [(a, b, c), (a, c, d)]
    f = np.array(f)
    vol = np.einsum("ij,ij->i", v[f[:, 0]], np.cross(v[f[:, 1]], v[f[:, 2]])).sum() / 6.0
    if vol < 0:
        f = f[:, ::-1]
    return Body("box", v, f, np.full(8, TORSO), {}, {}, "male")


def box_sdf(p: np.ndarray, h: float = H) -> np.ndarray:
    q = np.abs(p) - h
    return np.linalg.norm(np.maximum(q, 0.0), axis=1) + np.minimum(q.max(1), 0.0)


def test_signed_distance_matches_the_analytic_box_everywhere():
    s = BodySurface(box_body())
    p = np.random.default_rng(1).uniform(-12.0, 12.0, (4000, 3))
    assert np.abs(s.signed(p) - box_sdf(p)).max() < 1e-6


@pytest.mark.parametrize(
    ("point", "expected"),
    [((8, 0, 0), 3.0), ((0, 0, 0), -5.0), ((4, 0, 0), -1.0), ((8, 8, 0), 18**0.5), ((8, 8, 8), 27**0.5), ((5.0, 0, 0), 0.0)],
)
def test_signed_distance_on_faces_edges_corners_and_inside(point, expected):
    assert BodySurface(box_body()).signed(np.array([point], float))[0] == pytest.approx(expected, abs=1e-6)


def test_a_face_interior_below_the_skin_is_read_though_its_vertices_are_clear():
    s = BodySurface(box_body())
    v = np.array([[6.5, 0, 0], [0, 6.5, 0], [0, 0, 6.5]], float)
    f = np.array([[0, 1, 2]])
    assert s.signed(v).min() == pytest.approx(1.5)
    assert garment_clearance(s, v, f) < 0.0


def fine_shell(n: int = 12, h: float = H) -> tuple[np.ndarray, np.ndarray]:
    """The box surface cut into n by n quads per face, outward wound."""
    g = np.linspace(-h, h, n + 1)
    u, w = np.meshgrid(g, g, indexing="ij")
    v, f = [], []
    for axis in range(3):
        for sign in (-1.0, 1.0):
            pts = np.zeros(((n + 1) ** 2, 3))
            pts[:, axis] = sign * h
            pts[:, (axis + 1) % 3], pts[:, (axis + 2) % 3] = u.ravel(), w.ravel()
            idx = sum(len(x) for x in v) + np.arange((n + 1) ** 2).reshape(n + 1, n + 1)
            a, b, c, d = idx[:-1, :-1], idx[1:, :-1], idx[1:, 1:], idx[:-1, 1:]
            tri = np.concatenate([np.stack([a, b, c], -1).reshape(-1, 3), np.stack([a, c, d], -1).reshape(-1, 3)])
            if sign < 0:
                tri = tri[:, ::-1]
            v.append(pts)
            f.append(tri)
    return np.concatenate(v), np.concatenate(f)


def test_push_clear_lifts_a_shell_inside_the_box_off_the_skin():
    s = BodySurface(box_body())
    v, f = fine_shell()
    out, moved, clear = push_clear(s, v * 0.8, f)
    assert moved > 100 and clear >= 0.2
    assert s.signed(out[np.unique(f)]).min() >= 0.39
    assert garment_clearance(s, out, f, per_face=8) > 0.0


def test_uncovered_finds_skin_under_a_gap_and_nothing_under_a_closed_shell():
    b = box_body()
    n = b.normals()
    region = np.ones(8, bool)
    big = Body("big", b.vertices * 1.4, b.faces, b.groups, {}, {}, "male")
    assert len(uncovered(b.vertices, n, region, big.vertices, big.faces)) == 0
    open_shell = big.faces[big.vertices[big.faces][:, :, 0].mean(1) < 6.0]  # the +x side removed
    bare = uncovered(b.vertices, n, region, big.vertices, open_shell)
    assert len(bare) > 0 and (b.vertices[bare][:, 0] > 0).all()


def test_a_face_that_spans_the_body_is_cut_and_a_face_outside_is_kept():
    s = BodySurface(box_body(10.0))
    v = np.array([[-12.0, 0.0, 0.0], [12.0, 0.0, 0.0], [0.0, 12.0, 0.0], [14.0, 14.0, 14.0], [15.0, 14.0, 14.0], [14.0, 15.0, 14.0]], float)
    f = np.array([[0, 1, 2], [3, 4, 5]])
    sd = s.signed(v)
    assert sd.min() > 0.0
    assert _runs_through_body(s, v, f, sd).tolist() == [True, False]
    assert s.signed(np.array([[0.0, 4.0, 0.0]]))[0] < -LIMB_DEPTH


def test_push_clear_never_moves_a_vertex_past_max_move_and_stuck_faces_finds_what_is_left():
    s = BodySurface(box_body(10.0))
    v = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [14.0, 0.0, 0.0], [14.0, 1.0, 0.0], [14.0, 0.0, 1.0]], float)
    f = np.array([[0, 1, 2], [3, 4, 5]])
    out, moved, _ = push_clear(s, v, f, max_move=3.0)
    assert moved >= 3 and np.linalg.norm(out - v, axis=1).max() <= 3.0 + 1e-9
    assert stuck_faces(s, out, f).tolist() == [True, False]
    assert not stuck_faces(s, v, f)[1]


def test_small_islands_marks_only_floating_scraps():
    from tryon.garment import small_islands

    strip = np.array([[i, i + 1, i + 2] for i in range(10)])
    scrap = np.array([[20, 21, 22]])
    faces = np.concatenate([strip, scrap])
    assert small_islands(faces, min_faces=5).tolist() == [False] * 10 + [True]
    assert not small_islands(strip, min_faces=5).any()
