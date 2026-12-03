"""The fitted Anny body and the learned fit's training: needs torch and anny (requirements-benchmark.txt), so `make benchmark-test`."""

import json

import numpy as np
import pytest

from anny_fit import overlay
from anny_fit.body import BodyBuilder, write_glb, write_obj
from anny_fit.dataset import PARAMS, Arrays
from anny_fit.fit import FITTED
from anny_fit.regress import train_mlp
from anny_fit.train import choose_sources, split
from benchmark.fields import ALL_NAMES, TEMPLATES
from benchmark.synth.anny_body import arm_pose
from benchmark.synth.render import Look, render

MIDDLE = dict(age=0.5, muscle=0.5, weight=0.6, proportions=0.5, cupsize=0.5, firmness=0.5, african=1 / 3, asian=1 / 3)


@pytest.fixture(scope="module")
def builder() -> BodyBuilder:
    return BodyBuilder()


@pytest.mark.parametrize("sex, stature", [("women", 163.0), ("men", 181.5)])
def test_a_fitted_body_has_the_typed_stature_and_every_measure_of_the_template(builder, sex, stature):
    body = builder.build(sex, MIDDLE, stature, 45.0)
    assert body.stature_cm == pytest.approx(stature, abs=0.1)
    measures = body.measures(sex)
    assert measures is not None and set(measures) == set(TEMPLATES[sex])
    assert all(v > 0 for v in measures.values())


def test_the_fitted_parameters_are_clipped_and_the_race_shares_sum_to_one(builder):
    p = builder.phenotype("women", {**MIDDLE, "weight": 9.0, "age": -1.0, "african": 0.9, "asian": 0.8})
    assert (p["weight"], p["age"]) == (3.0, 0.0)
    assert p["african"] + p["asian"] + p["caucasian"] == pytest.approx(1.0)
    assert p["caucasian"] == pytest.approx(0.0)
    assert p["gender"] == 0.95 and builder.phenotype("men", MIDDLE)["gender"] == 0.05


def test_a_heavier_body_tapes_larger_at_the_same_stature(builder):
    light = builder.build("women", {**MIDDLE, "weight": 0.3}, 165.0, 45.0).measures("women")
    heavy = builder.build("women", {**MIDDLE, "weight": 1.8}, 165.0, 45.0).measures("women")
    assert heavy["waist"] > light["waist"] + 15 and heavy["hip"] > light["hip"] + 15
    assert heavy["skirt_length"] == pytest.approx(light["skirt_length"], abs=4.0)


def test_the_mesh_files_are_the_rest_pose_and_load_back(builder, tmp_path):
    import trimesh

    params = builder.bodies.fit_height({**builder.phenotype("men", MIDDLE)}, 178.0)
    vertices, faces = builder.rest(params)
    write_obj(tmp_path / "b.obj", vertices, faces)
    write_glb(tmp_path / "b.glb", vertices, faces)
    obj = trimesh.load(tmp_path / "b.obj", process=False)
    glb = trimesh.load(tmp_path / "b.glb", force="mesh", process=False)
    assert obj.vertices.shape == glb.vertices.shape == vertices.shape and len(obj.faces) == len(glb.faces) == len(faces)
    assert np.ptp(obj.vertices[:, 2]) * 100 == pytest.approx(178.0, abs=0.2)  # obj: z up
    assert np.ptp(glb.vertices[:, 1]) * 100 == pytest.approx(178.0, abs=0.2)  # glb: y up
    assert glb.vertices[:, 2].mean() < glb.vertices[:, 2].max() and glb.bounds[1][2] > glb.bounds[0][2]  # the front faces +z


def test_the_fit_result_writes_the_obj_glb_and_json(builder, tmp_path):
    from anny_fit.fit import FitResult

    body = builder.build("women", MIDDLE, 165.0, 45.0)
    taped = body.measures("women")
    result = FitResult("women", 165.0, taped, {n: 1.0 for n in taped}, {n: "mesh" for n in taped}, body.params, 45.0, taped, taped, {n: 0.0 for n in taped}, body)
    paths = result.write_body(tmp_path / "out", builder)
    assert all(p.is_file() and p.stat().st_size > 0 for p in paths.values())
    meta = json.loads(paths["json"].read_text())
    assert meta["method"] == "anny_fit_v1" and meta["height_cm"] == 165.0 and "weight" in meta["phenotype"]


def test_the_outline_of_the_right_body_agrees_with_its_own_picture(builder):
    params = builder.bodies.fit_height({**builder.phenotype("women", MIDDLE)}, 165.0)
    for view, deg in (("front", 45.0), ("side", 8.0)):
        posed = builder.bodies.build(params, arm_pose(builder.bodies, params, deg))
        photo = render(posed.vertices, builder.bodies.faces, view, builder.bodies.region, Look(), (480, 640))
        wall = np.array(Look().wall_bgr) * np.linspace(1.0, 0.94, photo.shape[0])[:, None, None]  # the renderer darkens the wall towards the floor
        mask = np.abs(photo - wall).sum(axis=2) > 36
        sil = overlay.silhouette(posed.vertices, builder.bodies.faces, view, mask)
        assert overlay.overlap(sil, mask) > 0.9, view
        assert overlay.draw_outline(photo, sil).shape == photo.shape


def test_the_mlp_learns_a_known_function_and_ignores_missing_targets():
    rng = np.random.default_rng(0)
    x = rng.normal(size=(400, 6))
    y = np.stack([x[:, 0] * 3 + 10, x[:, 1] - x[:, 2] ** 2, x[:, 3]], axis=1)
    y[::5, 2] = np.nan
    net = train_mlp(x, y, hidden=(32,), members=2, epochs=60, dropout=0.0, input_noise=0.0, lr=5e-3)
    test = rng.normal(size=(100, 6))
    truth = np.stack([test[:, 0] * 3 + 10, test[:, 1] - test[:, 2] ** 2, test[:, 3]], axis=1)
    assert np.abs(net.predict(test) - truth).mean(axis=0).max() < 0.5


def _arrays(n: int) -> Arrays:
    rng = np.random.default_rng(3)
    return Arrays(
        [f"s{i}" for i in range(n)],
        np.arange(n) % 2,
        rng.uniform(150, 190, n),
        rng.normal(size=(n, 8)),
        rng.uniform(20, 100, (n, len(ALL_NAMES))),
        rng.uniform(0, 1, (n, len(PARAMS))),
        rng.uniform(30, 60, (n, 2)),
    )


def test_the_held_out_split_is_disjoint_and_repeatable():
    a = _arrays(40)
    train, val = split(a, 0.1, 7)
    again = split(a, 0.1, 7)[1]
    assert len(val) == 4 and not set(train.ids) & set(val.ids) and val.ids == again.ids


def test_each_measure_takes_the_route_with_the_lowest_held_out_error():
    truth = np.full((6, len(ALL_NAMES)), 50.0)
    direct, mesh = truth + 3.0, truth + 1.0
    mesh[:, 1] = truth[:, 1] + 9.0  # the tape is far off on measure 1
    direct[:, 2], mesh[:, 2] = truth[:, 2] + 2.0, truth[:, 2] - 2.0  # equal and opposite on measure 2: the mean is exact
    sources, scores = choose_sources(direct, mesh, truth)
    assert (sources[ALL_NAMES[0]], sources[ALL_NAMES[1]], sources[ALL_NAMES[2]]) == ("mesh", "direct", "mean")
    assert scores[ALL_NAMES[2]]["mean"] == pytest.approx(0.0)


def test_the_fitted_parameter_names_are_phenotype_columns():
    assert set(FITTED) <= set(PARAMS)
