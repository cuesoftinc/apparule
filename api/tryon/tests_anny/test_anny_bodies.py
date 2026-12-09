"""Garments on real Anny bodies. Run with `make test-anny` in an environment that has Anny and the CC0 assets."""

import os
from pathlib import Path

import numpy as np
import pytest
from scipy.spatial import cKDTree

from tryon.anny_body import PRESETS, build_anny_body
from tryon.body import ARM, TORSO
from tryon.clearance import uncovered
from tryon.fit import fit_report
from tryon.measure import MEN, WOMEN, landmarks, measure_body
from tryon.pipeline import make_outfit, tape_measures, write_outfit

ASSETS = Path(os.environ.get("TRYON_ASSETS", ""))


@pytest.fixture(scope="module", params=["f_average", "m_average"])
def body(request):
    sex, params = PRESETS[request.param]
    return build_anny_body(request.param, sex, params, 36.0 if sex == "male" else 28.0)


@pytest.fixture(scope="module")
def outfit(body):
    return make_outfit(body, ASSETS)


def dense_clearance(body, garment, per_face: int = 3, samples: int = 1_500_000) -> float:
    """Second method: cloth points on every face against a dense sample of the skin, signed by the sampled face's normal."""
    v, f = body.vertices, body.faces
    rng = np.random.default_rng(0)
    area = np.linalg.norm(np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]), axis=1)
    pick = rng.choice(len(f), samples, p=area / area.sum())
    r = rng.random((samples, 2))
    flip = r.sum(1) > 1.0
    r[flip] = 1.0 - r[flip]
    w = np.stack([1.0 - r.sum(1), r[:, 0], r[:, 1]], 1)
    pts = np.einsum("sk,skd->sd", w, v[f[pick]])
    fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    nrm = (fn / np.linalg.norm(fn, axis=1, keepdims=True))[pick]
    tree = cKDTree(pts)
    m = garment.mesh
    cloth = np.einsum("sk,fkd->fsd", rng.dirichlet(np.ones(3), per_face), m.vertices[m.faces]).reshape(-1, 3)
    cloth = np.concatenate([cloth, m.vertices[np.unique(m.faces)]])
    d, i = tree.query(cloth)
    return float((np.sign(((cloth - pts[i]) * nrm[i]).sum(1)) * d).min())


def test_body_is_an_adult_in_range(body):
    assert 150.0 < body.height < 195.0 and len(body.faces) > 20000


def test_arms_are_posed_as_mirror_images(body):
    j = body.joints
    for joint in ("upperarm01", "lowerarm01", "wrist"):
        left, right = j[f"{joint}.L"], j[f"{joint}.R"]
        assert np.abs(np.array([left[0] + right[0], left[1] - right[1], left[2] - right[2]])).max() < 0.3


def test_arm_rotations_are_small_and_the_same_on_both_sides(body):
    p = body.pose
    for bone in ("upperarm01", "lowerarm01"):
        left, right = np.linalg.norm(p[f"{bone}.L"]), np.linalg.norm(p[f"{bone}.R"])
        assert max(left, right) < 1.2 and abs(left - right) < 0.05


def test_measures_are_plausible(body):
    m = measure_body(body)
    assert set(WOMEN if body.sex == "female" else MEN) == set(m)
    assert 60.0 < m["waist"] < 100.0 and 85.0 < m["hip"] < 110.0 and 30.0 < m["thigh"] < 62.0


def test_outfit_clears_the_skin_by_two_methods(body, outfit):
    for g in outfit.garments:
        assert g.min_clearance > 0.0
        assert dense_clearance(body, g) > 0.0
        rep = fit_report(g, body)
        assert all(z.clearance_cm > 0.0 for z in rep if z.zone != "length")
        assert {z.label for z in rep if z.zone != "length"} <= {"fits", "loose"}


def test_a_stock_size_clears_the_skin_too(body):
    sex, other = ("female", "f_petite_curvy") if body.sex == "female" else ("male", "m_stocky")
    src = build_anny_body(other, *PRESETS[other], 36.0 if sex == "male" else 28.0)
    o = make_outfit(body, ASSETS, drafted_from=tape_measures(src), basis="stock size")
    for g in o.garments:
        assert g.min_clearance > 0.0 and dense_clearance(body, g) > 0.0


def test_kaftan_covers_the_shoulders_and_armholes(body, outfit):
    if body.sex != "male":
        pytest.skip("kaftan is a men's garment")
    from tryon.garment import kaftan_cover

    kaftan = next(g for g in outfit.garments if g.draft.kind == "kaftan")
    region = kaftan_cover(body, landmarks(body))
    bare = uncovered(body.vertices, body.normals(), region, kaftan.mesh.vertices, kaftan.mesh.faces)
    assert region.sum() > 1000 and len(bare) == 0
    shoulders = (body.groups == TORSO) | (body.groups == ARM)
    assert shoulders[region].all()


def test_the_kaftan_trunk_has_no_faces_turned_into_the_body(body, outfit):
    if body.sex != "male":
        pytest.skip("kaftan is a men's garment")
    kaftan = next(g for g in outfit.garments if g.draft.kind == "kaftan")
    v, f = kaftan.mesh.vertices, kaftan.mesh.faces
    fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    fn /= np.linalg.norm(fn, axis=1, keepdims=True) + 1e-12
    c = v[f].mean(1)
    axis = body.vertices[:, :2].mean(0)
    radial = np.concatenate([c[:, :2] - axis, np.zeros((len(c), 1))], 1)
    radial /= np.linalg.norm(radial, axis=1, keepdims=True) + 1e-9
    trunk = (c[:, 2] > body.floor_z + 0.45 * body.height) & (c[:, 2] < body.floor_z + 0.62 * body.height) & (np.abs(c[:, 0] - axis[0]) < 10.0)
    assert trunk.sum() > 500 and ((fn * radial).sum(1)[trunk] < -0.3).sum() == 0


def test_kaftan_hem_is_mid_calf(body, outfit):
    if body.sex != "male":
        pytest.skip("kaftan is a men's garment")
    kaftan = next(g for g in outfit.garments if g.draft.kind == "kaftan")
    lm = landmarks(body)
    hem = kaftan.mesh.vertices[:, 2].min()
    assert lm.ankle < hem < lm.knee
    assert abs(hem - 0.5 * (lm.knee + lm.ankle)) < 3.0


def test_the_trouser_leg_is_straight_from_the_thigh_line_down(body, outfit):
    if body.sex != "male":
        pytest.skip("trousers are drafted for men")
    zone = {z["zone"]: z for g in outfit.readout["garments"] if g["garment"] == "trousers" for z in g["fit"]}
    assert abs(zone["knee"]["garment_cm"] - zone["thigh"]["garment_cm"]) < 4.0


def test_outfit_writes_a_glb_and_a_readout(body, outfit, tmp_path):
    info = write_outfit(outfit, tmp_path, ASSETS)
    assert info["bytes"] > 1_000_000 and (tmp_path / f"{body.name}_readout.json").exists()
