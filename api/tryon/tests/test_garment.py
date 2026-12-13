import numpy as np
import pytest
from mannequin import leg_axes, torso_axes

from tryon.clearance import BodySurface, garment_clearance


def _outside_torso(g, sex, z_lo, z_hi):
    v = g.mesh.vertices
    used = np.unique(g.mesh.faces)
    v = v[used]
    sel = (v[:, 2] > z_lo) & (v[:, 2] < z_hi)
    ax = np.array([torso_axes(sex, z) for z in v[sel, 2]])
    f = (v[sel, 0] / ax[:, 0]) ** 2 + (v[sel, 1] / ax[:, 1]) ** 2
    return f, int(sel.sum())


def test_dress_does_not_enter_the_torso(dress):
    f, n = _outside_torso(dress, "female", -8.0, 40.0)
    assert n > 1000
    assert f.min() > 1.0


def _vertex_clearance(g, body):
    return BodySurface(body).signed(g.mesh.vertices[np.unique(g.mesh.faces)]).min()


def test_dress_clearance_is_reported_and_enough(dress, woman):
    assert dress.min_clearance > 0.0
    assert _vertex_clearance(dress, woman) > 0.15  # the push aims at 0.4 cm and is capped in how far it moves cloth


def test_kaftan_body_does_not_enter_the_torso(kaftan, man):
    body = [i for i, n in enumerate(kaftan.mesh.part_names) if n == "body"]
    sel = np.isin(kaftan.mesh.face_part, body)
    used = np.unique(kaftan.mesh.faces[sel])
    v = kaftan.mesh.vertices[used]
    v = v[(v[:, 2] > -8.0) & (v[:, 2] < 38.0)]
    ax = np.array([torso_axes("male", z) for z in v[:, 2]])
    assert len(v) > 1000
    assert ((v[:, 0] / ax[:, 0]) ** 2 + (v[:, 1] / ax[:, 1]) ** 2).min() > 1.0
    assert kaftan.min_clearance > 0.0 and _vertex_clearance(kaftan, man) > 0.15


def test_trousers_do_not_enter_the_legs(trousers, man):
    used = np.unique(trousers.mesh.faces)
    v = trousers.mesh.vertices[used]
    v = v[(v[:, 2] < -10.0) & (v[:, 2] > -99.0)]
    assert len(v) > 1000
    ax = np.array([leg_axes(z) for z in v[:, 2]])
    dx = np.abs(v[:, 0]) - 8.6
    f = (dx / ax[:, 0]) ** 2 + (v[:, 1] / ax[:, 1]) ** 2
    assert f.min() > 1.0
    assert trousers.min_clearance > 0.0 and _vertex_clearance(trousers, man) >= 0.39


def test_clearance_read_back_densely_agrees_with_the_reported_one(dress, woman):
    dense = garment_clearance(BodySurface(woman), dress.mesh.vertices, dress.mesh.faces, per_face=12, seed=7)
    assert dense > 0.0 and abs(dense - dress.min_clearance) < 0.2


def test_the_check_would_catch_a_garment_inside_the_body(dress, woman):
    shrunk = dress.mesh.vertices.copy()
    shrunk[:, :2] *= 0.8
    assert BodySurface(woman).signed(shrunk[np.unique(dress.mesh.faces)]).min() < 0.0
    f, _ = _outside_torso(type("G", (), {"mesh": type("M", (), {"vertices": shrunk, "faces": dress.mesh.faces})})(), "female", -8.0, 40.0)
    assert f.min() < 1.0


@pytest.mark.parametrize("name", ["dress", "kaftan", "trousers"])
def test_meshes_are_finite_and_outward_wound(name, request, woman, man):
    g = request.getfixturevalue(name)
    body = woman if name == "dress" else man
    v = g.mesh.vertices
    assert np.isfinite(v).all() and np.isfinite(g.mesh.uv_cm).all() and len(g.mesh.faces) > 5000
    n = g.mesh.normals()
    c = body.vertices[body.groups == 0].mean(0)
    used = np.unique(g.mesh.faces)
    used = used[g.mesh.part[used] == 0]  # the main part: dress, kaftan body
    keep = used[(v[used, 2] > -8.0) & (v[used, 2] < 40.0)]
    if name != "trousers":
        out = ((v[keep] - c)[:, :2] * n[keep][:, :2]).sum(1)
        assert (out > 0).mean() > 0.95


def test_dress_hem_stops_at_the_floor_when_drafted_longer_than_the_person(woman, measures_w):
    from tryon.draft import draft_dress
    from tryon.garment import build_dress

    long = dict(measures_w, gown_length=measures_w["gown_length"] + 25.0)
    g = build_dress(draft_dress(long), woman)
    assert g.mesh.vertices[:, 2].min() >= woman.floor_z


def test_dress_flares_into_folds(dress, woman):
    v = dress.mesh.vertices
    low = v[(v[:, 2] < -60.0)]
    mid = v[(v[:, 2] > 8.0) & (v[:, 2] < 12.0)]
    assert np.abs(low[:, 0]).max() > np.abs(mid[:, 0]).max()


def test_print_runs_on_across_every_seam_but_the_closing_one(kaftan):
    mesh = kaftan.mesh
    assert mesh.print_uv.shape == mesh.uv_cm.shape
    body = mesh.part_names.index("body")
    across = down = rows = 0
    for w in np.unique(mesh.welded):
        idx = np.where(mesh.welded == w)[0]
        if len(idx) != 2 or mesh.part[idx[0]] != body:
            continue
        rows += 1
        d = np.abs(mesh.print_uv[idx[0]] - mesh.print_uv[idx[1]])
        across += d[0] > 1e-3
        down += d[1] > 1e-3
    assert rows > 100 and down == 0
    assert across <= 0.55 * rows


def test_print_layout_is_edge_to_edge_and_starts_at_centre_front():
    from tryon.mesh import print_layout

    across = [np.array([[0.0, 10.0, 20.0]] * 2), np.array([[0.0, 10.0]] * 2), np.array([[0.0, 5.0, 10.0]] * 2)]
    xs = print_layout(across, [[0, 1, 2], [3, 4], [5, 6, 7]], 8)
    assert np.allclose([xs[0][0, 0], xs[1][0, 0], xs[2][0, 0]], [0.0, -20.0, -10.0])
    assert np.allclose(xs[1][0, -1], xs[2][0, 0]) and np.allclose(xs[2][0, -1], xs[0][0, 0])
