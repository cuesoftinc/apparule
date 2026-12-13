"""tools/drape_open.py: the cloth drape on upstream Warp. Runs on the CPU with a handful of vertices; skipped unless Warp 1.20 or newer is installed."""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
import pytest

wp = pytest.importorskip("warp")
if tuple(int(p) for p in wp.__version__.split(".")[:2]) < (1, 20):
    pytest.skip("needs upstream Warp 1.20 or newer (requirements-drape.txt)", allow_module_level=True)
pytest.importorskip("yaml")

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import drape_open as d  # noqa: E402

CUBE_V = np.array([[x, y, z] for x in (-3.0, 3.0) for y in (0.0, 6.0) for z in (-3.0, 3.0)])
CUBE_F = np.array([[0, 1, 3], [0, 3, 2], [4, 6, 7], [4, 7, 5], [0, 4, 5], [0, 5, 1], [2, 3, 7], [2, 7, 6], [0, 2, 6], [0, 6, 4], [1, 5, 7], [1, 7, 3]], dtype=np.int32)


def sheet(n: int = 9, size: float = 12.0, height: float = 12.0):
    xs = np.linspace(-size / 2, size / 2, n)
    verts = np.array([[x, height, z] for x in xs for z in xs])
    faces = []
    for i in range(n - 1):
        for j in range(n - 1):
            a, b, c, e = i * n + j, i * n + j + 1, (i + 1) * n + j, (i + 1) * n + j + 1
            faces += [[a, b, e], [a, e, c]]
    return verts, np.array(faces, dtype=np.int32)


def test_colours_share_no_particle_and_cover_every_constraint():
    pairs = np.array([[0, 1], [1, 2], [2, 3], [3, 0], [0, 2]], dtype=np.int32)
    lengths = np.arange(5, dtype=np.float32)
    groups = d.colour(pairs, lengths)
    assert sum(len(p) for p, _ in groups) == 5
    for p, r in groups:
        assert len(set(p.ravel().tolist())) == p.size and len(p) == len(r)
    assert d.colour(np.zeros((0, 2), dtype=np.int32), np.zeros(0, dtype=np.float32)) == []


def test_a_seam_triangle_takes_its_lengths_from_the_pattern_and_the_rest_keep_theirs():
    verts = np.array([[0, 0, 0], [1, 0, 0], [0, 1, 0], [1, 1, 0], [5, 5, 0]], dtype=float)
    faces = np.array([[0, 1, 2], [1, 3, 2], [1, 3, 4]], dtype=np.int32)
    edges, rest, starts, bend_pairs, bend_len = d.edge_tables(faces, verts, {4}, {(1, 3): 0.25, (1, 4): 0.5, (3, 4): 0.5})
    table = {tuple(e): float(r) for e, r in zip(edges.tolist(), rest, strict=True)}
    assert table[(0, 1)] == pytest.approx(1.0) and table[(1, 3)] == pytest.approx(0.25) and table[(1, 4)] == pytest.approx(0.5)
    assert starts[edges.tolist().index([1, 4])] == pytest.approx(np.linalg.norm(verts[1] - verts[4]))
    assert len(bend_pairs) == 1 and set(bend_pairs[0]) == {0, 3} and bend_len[0] == pytest.approx(np.sqrt(2))


def test_the_holds_follow_garmentcode():
    body = {"height": 160.0, "head_l": 20.0, "waist_line": 30.0, "neck_w": 16.0, "armscye_depth": 12.0}
    labels = {"lower_interface": [1, 2], "right_collar": [3], "left_collar": [4], "strapless_top": [5], "right_armhole": [6]}
    holds = d.attachments(labels, body)
    assert [(v, dr, round(t, 1)) for v, dr, t in holds] == [
        ([1, 2], (0.0, 1.0, 0.0), 110.0),
        ([3], (1.0, 0.0, 0.0), -7.0),
        ([4], (-1.0, 0.0, 0.0), -7.0),
        ([5], (0.0, 1.0, 0.0), 128.0),
    ]
    assert d.attachments({}, body) == []


def test_a_sheet_dropped_on_a_body_comes_to_rest_on_it_and_never_inside_it():
    verts, faces = sheet()
    frames, ran = d.simulate(verts, faces, CUBE_V, CUBE_F, set(), None, [], steps=90, device="cpu", log=lambda *_: None)
    end = frames[-1]
    assert np.isfinite(end).all() and frames.shape[1:] == verts.shape
    over = (np.abs(end[:, 0]) < 3.0) & (np.abs(end[:, 2]) < 3.0)
    assert over.any() and end[over, 1].min() >= 6.0 + d.BODY_THICKNESS - 0.15
    inside = (np.abs(end[:, 0]) < 2.9) & (np.abs(end[:, 2]) < 2.9) & (end[:, 1] > 0.1) & (end[:, 1] < 5.9)
    assert not inside.any()
    assert end[:, 1].min() < 6.0  # the sheet hangs over the edges
    lengths = np.linalg.norm(end[faces[:, 0]] - end[faces[:, 1]], axis=1)
    start = np.linalg.norm(verts[faces[:, 0]] - verts[faces[:, 1]], axis=1)
    assert lengths.max() < start.max() * 1.3  # it stretches little


def test_a_held_sheet_stays_at_the_height_it_is_held_at():
    verts, faces = sheet(7, 8.0, 40.0)
    holds = [(list(range(len(verts))), (0.0, 1.0, 0.0), 40.0)]
    frames, _ = d.simulate(verts, faces, CUBE_V + np.array([100.0, 0, 0]), CUBE_F, set(), None, holds, steps=60, device="cpu", log=lambda *_: None)
    assert np.abs(frames[-1][:, 1] - 40.0).max() < 0.5
