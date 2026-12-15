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
    assert [(v, dr, round(t, 1), kept) for v, dr, t, kept in holds] == [
        ([1, 2], (0.0, 1.0, 0.0), 110.0, True),  # the waist is kept for the whole drape
        ([3], (1.0, 0.0, 0.0), -7.0, False),
        ([4], (-1.0, 0.0, 0.0), -7.0, False),
        ([5], (0.0, 1.0, 0.0), 128.0, False),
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


def piece(n_verts: int, stitch=(), labels=None, lens=None):
    verts = np.arange(n_verts * 3, dtype=float).reshape(n_verts, 3)
    return {"verts": verts, "faces": np.array([[0, 1, 2]], dtype=np.int32), "stitch": set(stitch), "labels": labels, "lens": lens}


def test_separate_garments_merge_into_one_mesh_with_their_indices_moved_past_the_garments_before():
    a = piece(4, stitch={1}, labels={"lower_interface": [0, 2]}, lens={(0, 1): 2.0})
    b = piece(5, stitch={3}, labels={"right_collar": [1], "lower_interface": [4]}, lens={(1, 2): 3.0})
    m = d.merge_pieces([a, b])
    assert len(m["verts"]) == 9 and m["groups"].tolist() == [0] * 4 + [1] * 5
    assert m["faces"].tolist() == [[0, 1, 2], [4, 5, 6]]
    assert m["stitch"] == {1, 7}
    assert m["labels"] == {"lower_interface": [0, 2, 8], "right_collar": [5]}
    assert m["lens"] == {(0, 1): 2.0, (5, 6): 3.0}
    assert d.merge_pieces([piece(3, labels=None)])["lens"] is None


def test_an_outer_garment_starts_outside_the_one_under_it_by_a_smooth_push_and_stays_put_elsewhere():
    angles = np.linspace(0, 2 * np.pi, 72, endpoint=False)
    ring = [[10.0 * np.sin(t), y, 10.0 * np.cos(t)] for y in np.arange(40.0, 70.0, 1.0) for t in angles]
    inner = np.array(ring)
    column = np.array([[0.0, y, 8.0] for y in np.arange(50.0, 60.0, 0.5)])
    far = np.array([[0.0, 120.0, 6.0], [30.0, 50.0, 0.0]])
    verts = np.concatenate([inner, column, far])
    groups = np.array([0] * len(inner) + [1] * (len(column) + 2))
    out = d.spread_layers(verts, groups, centre_z=0.0, gap=1.5)
    n = len(inner)
    assert out[:n].tolist() == inner.tolist()
    pushed = out[n : n + len(column)]
    assert (np.hypot(pushed[:, 0], pushed[:, 2]) >= 11.4).all()  # out to the inner's reach plus the gap
    assert np.abs(np.diff(np.hypot(pushed[:, 0], pushed[:, 2]))).max() < 0.6  # no step between neighbours
    assert out[-2:].tolist() == far.tolist()  # above it, and further out than it, nothing moves
    assert d.spread_layers(verts, np.zeros(len(verts), dtype=int), 0.0).tolist() == verts.tolist()


def test_a_hem_that_starts_under_the_floor_is_squeezed_up_to_clear_it_and_the_waist_does_not_move():
    verts = np.array([[0.0, 100.0, 0.0], [0.0, 50.0, 0.0], [0.0, -9.0, 0.0], [0.0, 120.0, 0.0]])
    out = d.clear_floor(verts, np.zeros(4, dtype=int), floor=0.0, pivot=100.0, clearance=2.0)
    assert out[:, 1].min() == pytest.approx(2.0)
    assert out[0, 1] == 100.0 and out[3, 1] == 120.0
    assert out[1, 1] > 50.0 and out[1, 1] < 100.0  # in between, in order


def test_a_hem_that_already_clears_the_floor_is_not_touched_and_each_garment_is_judged_alone():
    verts = np.array([[0.0, 100.0, 0.0], [0.0, 5.0, 0.0], [0.0, 90.0, 0.0], [0.0, -4.0, 0.0]])
    groups = np.array([0, 0, 1, 1])
    out = d.clear_floor(verts, groups, floor=0.0, pivot=100.0, clearance=2.0)
    assert out[:2].tolist() == verts[:2].tolist()
    assert out[3, 1] == pytest.approx(2.0)


def test_cloth_of_two_garments_is_kept_apart_where_the_cloth_of_one_garment_that_starts_close_is_not():
    """Two sheets 0.5 cm apart start closer than the skip distance: with different garment numbers they push apart, with one number they are neighbours."""
    a, faces = sheet(7, 6.0, 12.0)
    b = a + np.array([0.0, 0.5, 0.0])
    verts = np.concatenate([a, b])
    both = np.concatenate([faces, faces + len(a)])
    holds = [(list(range(len(verts))), (0.0, 1.0, 0.0), 12.0)]

    def gap(groups):
        end = d.simulate(verts, both, CUBE_V + np.array([100.0, 0, 0]), CUBE_F, set(), None, holds, steps=60, device="cpu", log=lambda *_: None, groups=groups)[0][-1]
        return float(end[len(a) :, 1].mean() - end[: len(a), 1].mean())

    assert gap(np.repeat([0, 1], len(a))) > 0.6
    assert gap(np.zeros(len(verts), dtype=int)) < 0.6


def test_a_hold_moves_its_vertices_to_the_target_gently_and_never_jumps_them():
    verts, faces = sheet(7, 8.0, 40.0)
    holds = [(list(range(len(verts))), (0.0, 1.0, 0.0), 52.0)]
    first = d.simulate(verts, faces, CUBE_V + np.array([100.0, 0, 0]), CUBE_F, set(), None, holds, steps=2, every=1, device="cpu", log=lambda *_: None)[0]
    assert first[1][:, 1].max() < 41.0  # the first frame has barely moved
    end = d.simulate(verts, faces, CUBE_V + np.array([100.0, 0, 0]), CUBE_F, set(), None, holds, steps=90, device="cpu", log=lambda *_: None)[0][-1]
    assert np.abs(end[:, 1] - 52.0).max() < 0.5


def test_a_hem_and_a_cuff_that_rose_are_reported_in_centimetres_along_their_own_direction():
    names = ["jacket"]
    # a torso panel hanging from y=100 down to y=60, and a sleeve panel running out and down from (10, 100) to (50, 70)
    torso = np.array([[0.0, y, 0.0] for y in (100.0, 80.0, 60.0, 60.5)])
    sleeve = np.array([[10.0, 100.0, 0.0], [30.0, 85.0, 0.0], [50.0, 70.0, 0.0], [50.5, 70.5, 0.0]])
    start = np.concatenate([torso, sleeve, [[5.0, 5.0, 5.0]]])
    panels = np.array(["ftorso"] * 4 + ["left_sleeve_f"] * 4 + [""], dtype=object)
    groups = np.zeros(9, dtype=int)
    final = start.copy()
    final[2:4, 1] += 9.0  # the hem rose 9 cm
    final[6:8] += np.array([-6.0, 4.5, 0.0])  # the cuff moved 7.5 cm toward the shoulder
    ends = d.free_ends(start, final, panels, groups, names)["jacket"]
    assert ends["hem"] == pytest.approx(9.0, abs=0.01)
    assert ends["cuff"] == pytest.approx(7.5 * np.dot([-6.0, 4.5], [-40.0, 30.0]) / (7.5 * 50.0), abs=0.2)
    still = d.free_ends(start, start, panels, groups, names)["jacket"]
    assert (still["hem"], still["cuff"]) == (0.0, 0.0)


def test_the_girth_under_a_hem_is_the_outline_of_the_body_and_the_garments_under_it():
    ring = np.array([[10.0 * np.cos(t), 85.0, 10.0 * np.sin(t)] for t in np.linspace(0, 2 * np.pi, 40, endpoint=False)])
    assert d.hull_perimeter(ring[:, [0, 2]]) == pytest.approx(2 * np.pi * 10.0, rel=0.02)
    start = np.concatenate([ring + [0, 0, 0], ring * [1.5, 1, 1.5] + [0, 0, 0]])
    panels = np.array([""] * 40 + ["ftorso"] * 40, dtype=object)
    groups = np.array([0] * 40 + [1] * 40)
    out = d.free_ends(start, start, panels, groups, ["under", "over"], body_v=ring * [0.5, 1, 0.5])
    assert out["over"]["girth"] == pytest.approx(2 * np.pi * 10.0, rel=0.02)  # the garment under it, not the body inside that
    assert out["over"]["hem_y"] == 85.0


def test_each_sleeve_is_measured_on_its_own_side_against_its_wrist():
    # two arms out and down from shoulders at x = +-15, fingertips at x = +-60; the body is 100 cm tall, so the hand is 10.8 cm long
    body = np.array([[s * x, 100.0 - (x - 15.0), 0.0] for s in (-1.0, 1.0) for x in np.linspace(15.0, 60.0, 46)] + [[0.0, 0.0, 0.0]])
    left = np.array([[15.0 + t, 100.0 - t, 0.0] for t in np.linspace(0.0, 30.0, 31)])  # shoulder to 30 cm down the arm
    right = left * [-1.0, 1.0, 1.0]
    start = np.concatenate([left, right])
    panels = np.array(["left_sleeve_f"] * 31 + ["right_sleeve_f"] * 31, dtype=object)
    out = d.free_ends(start, start, panels, np.zeros(62, dtype=int), ["top"], body_v=body)["top"]
    tip = 45.0 * np.sqrt(2)  # along the arm, from the shoulder to the fingertip
    assert out["cuff"] == 0.0
    assert out["cuff_wrist"] == pytest.approx(tip - 10.8 - 30.0 * np.sqrt(2), abs=0.3)  # the sleeve stops that far short of the wrist, on each side


def test_a_start_moved_off_the_box_eases_back_to_the_box_lengths():
    verts, faces = sheet(5, 8.0, 40.0)
    squeezed = verts * [0.5, 1.0, 1.0]  # the start pressed to half its width
    holds = [(list(range(len(verts))), (0.0, 1.0, 0.0), 40.0)]
    away = CUBE_V + np.array([100.0, 0, 0])
    kept = d.simulate(squeezed, faces, away, CUBE_F, set(), None, holds, steps=60, device="cpu", log=lambda *_: None)[0][-1]
    eased = d.simulate(squeezed, faces, away, CUBE_F, set(), None, holds, steps=60, device="cpu", log=lambda *_: None, rest_v=verts)[0][-1]
    assert np.ptp(kept[:, 0]) == pytest.approx(4.0, abs=0.3) and np.ptp(eased[:, 0]) > 7.0


def test_a_stiff_panel_holds_its_shape_where_plain_cloth_folds():
    verts, faces = sheet()
    _, _, _, pairs, flat = d.edge_tables(faces, verts, set(), None)

    def bent(end):
        return float(np.abs(np.linalg.norm(end[pairs[:, 0]] - end[pairs[:, 1]], axis=1) - flat).mean())

    limp = d.simulate(verts, faces, CUBE_V, CUBE_F, set(), None, [], steps=90, device="cpu", log=lambda *_: None)[0][-1]
    firm = d.simulate(verts, faces, CUBE_V, CUBE_F, set(), None, [], steps=90, device="cpu", log=lambda *_: None, stiff=np.ones(len(verts), dtype=bool))[0][-1]
    assert bent(firm) < 0.8 * bent(limp)  # draped over the same box, it folds less


def test_a_notched_collar_turns_its_lapels_out_over_the_chest_and_its_back_down():
    verts = np.array([[-6.0, 130.0, 10.0], [6.0, 130.0, 10.0], [0.0, 150.0, -8.0]])
    (lapel, out), (fall, down) = d.collar_turns({"lapel": [0, 1], "collar_fall": [2]}, verts)
    assert lapel.tolist() == [0, 1] and fall.tolist() == [2]
    assert out[0][0] < 0 < out[1][0] and (out[:, 2] > 0).all()  # each to its own side, and forward
    assert down[0][1] < 0 and down[0][2] < 0 and np.linalg.norm(out, axis=1) == pytest.approx([1.0, 1.0])
    assert d.collar_turns({}, verts) == []


def test_a_collar_part_turns_on_its_seam_like_a_hinge():
    verts = np.array([[0.0, 150.0 - t, -8.0] for t in range(5)])  # vertex 0 is on the neckline seam, vertex 4 the free edge
    ((_, down),) = d.collar_turns({"collar_fall": [1, 2, 3, 4]}, verts, {0})
    push = np.linalg.norm(down, axis=1)
    assert push.tolist() == pytest.approx([0.25, 0.5, 0.75, 1.0])  # nothing at the seam, all of it at the free edge


def test_the_wrist_is_read_on_the_arm_and_not_on_a_foot_further_along_the_same_direction():
    arm = [[x, 100.0 - (x - 15.0), 0.0] for x in np.linspace(15.0, 60.0, 46)]
    foot = [[20.0, -60.0, 0.0]]  # far along the arm's direction, nowhere near the arm
    body = np.array(arm + foot + [[0.0, 100.0, 0.0]])
    sleeve = np.array([[15.0 + t, 100.0 - t, 0.0] for t in np.linspace(0.0, 30.0, 31)])
    out = d.free_ends(sleeve, sleeve, np.array(["left_sleeve_f"] * 31, dtype=object), np.zeros(31, dtype=int), ["top"], body_v=body)["top"]
    assert out["cuff_wrist"] == pytest.approx(15.0 * np.sqrt(2) - d.HAND_SHARE * 160.0, abs=0.3)


def test_a_hem_corner_kicked_out_past_the_pattern_is_brought_back_to_its_width_and_keeps_its_height():
    ring = np.array([[28.0 * np.sin(t), 0.0, 28.0 * np.cos(t)] for t in np.linspace(0, 2 * np.pi, 24, endpoint=False)])
    limit = d.flare_limits(ring, centre_z=0.0, floor=0.0)
    assert limit.tolist() == pytest.approx([28.0 + d.FLARE_ALLOWANCE] * 24, abs=1e-4)
    kicked = ring.copy()
    kicked[5] = [(28.0 + 4.3) * np.sin(1.0), 9.0, (28.0 + 4.3) * np.cos(1.0)]  # the 4.3 cm kick on a skirt set's side seam
    x = d.wp.array(kicked.astype(np.float32), dtype=d.wp.vec3, device="cpu")
    d.wp.launch(d.bound_flare, dim=len(kicked), inputs=[x, d.wp.array(limit, dtype=float, device="cpu"), 0.0], device="cpu")
    out = x.numpy()
    reach = np.hypot(out[:, 0], out[:, 2])
    assert reach.max() <= 28.0 + d.FLARE_ALLOWANCE + 1e-3  # no vertex is further out than the pattern plus the allowance
    assert out[5, 1] == pytest.approx(9.0) and np.allclose(np.delete(out, 5, 0), np.delete(ring, 5, 0), atol=1e-4)  # only the kicked one moved, and not in height


def test_the_flare_bound_leaves_cloth_above_the_band_and_the_waist_free():
    rest = np.array([[30.0, 5.0, 0.0], [30.0, d.FLARE_BAND + 20.0, 0.0]])
    assert d.flare_limits(rest, centre_z=0.0, floor=0.0).tolist() == pytest.approx([30.0 + d.FLARE_ALLOWANCE, -1.0])


def test_a_hem_resting_on_the_floor_never_flares_past_the_pattern_in_a_drape():
    angles = np.linspace(0, 2 * np.pi, 16, endpoint=False)
    rows = [3.0, 2.0, 1.0]
    verts = np.array([[8.0 * np.sin(t), 20.0 + 3.0 * (r - 1.0), 8.0 * np.cos(t)] for r in rows for t in angles])
    faces = []
    for r in range(len(rows) - 1):
        for i in range(len(angles)):
            a, b = r * len(angles) + i, r * len(angles) + (i + 1) % len(angles)
            faces += [[a, b, a + len(angles)], [b, b + len(angles) + 0, a + len(angles)]]
    faces = np.array(faces, dtype=np.int32)
    kicked = verts.copy()
    kicked[-4, [0, 2]] *= 1.0 + 4.3 / 8.0  # a hem vertex starts 4.3 cm out
    frames, _ = d.simulate(kicked, faces, CUBE_V + np.array([100.0, 0, 0]), CUBE_F, set(), None, [], steps=60, device="cpu", rest_v=verts, floor=0.0, log=lambda *_: None)
    low = np.hypot(frames[-1][:, 0], frames[-1][:, 2] - CUBE_V[:, 2].mean())
    assert (low[-len(angles) :] <= 8.0 + d.FLARE_ALLOWANCE + 1e-2).all()


def test_a_skirt_laid_out_off_the_bodys_middle_is_moved_so_its_waist_is_centred_on_it():
    verts = np.array([[-24.2, 110.0, 0.0], [25.1, 110.0, 0.0], [-40.0, 2.0, 0.0], [40.8, 2.0, 0.0]])
    out = d.centre_waist(verts, {"lower_interface": [0, 1]}, 0.0)
    assert (out[0, 0] + out[1, 0]) / 2 == pytest.approx(0.0)  # the waist's middle is on the body's
    assert np.allclose(out[:, 1:], verts[:, 1:]) and np.allclose(out[:, 0] - verts[:, 0], -0.45)  # all of it moved together, sideways only


def test_a_garment_without_a_waist_or_far_off_the_middle_stays_where_the_pattern_put_it():
    verts = np.array([[-5.0, 100.0, 0.0], [45.0, 100.0, 0.0]])
    assert d.centre_waist(verts, {}, 0.0) is verts
    assert d.centre_waist(verts, {"lower_interface": [0, 1]}, 0.0)[0, 0] == pytest.approx(-5.0 - d.WAIST_CENTRE_LIMIT)  # off by 20 cm: moved by the limit at most
