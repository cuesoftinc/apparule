"""The fitted Anny body and the learned fit's training: needs torch and anny (requirements-benchmark.txt), so `make benchmark-test`."""

import json

import numpy as np
import pytest

from anny_fit import overlay
from anny_fit.body import DOWN_DEG, BodyBuilder
from anny_fit.dataset import FITTED, PARAMS, Arrays
from anny_fit.estimate import CaptureFit
from anny_fit.export import triangles, write_glb, write_obj
from anny_fit.regress import train_mlp
from anny_fit.tape import FittedBody
from anny_fit.train import augmented, choose_sources, split
from benchmark.fields import ALL_NAMES, TEMPLATES
from benchmark.synth.anny_body import arm_pose
from benchmark.synth.render import Look, render

MIDDLE = dict(gender=0.95, age=0.5, muscle=0.5, weight=0.6, proportions=0.5, cupsize=0.5, firmness=0.5, african=1 / 3, asian=1 / 3)


@pytest.fixture(scope="module")
def builder() -> BodyBuilder:
    return BodyBuilder()


@pytest.mark.parametrize("sex, stature", [("women", 163.0), ("men", 181.5)])
def test_a_fitted_body_has_the_typed_stature_and_every_measure_of_the_template(builder, sex, stature):
    params = builder.shape(sex, {**MIDDLE, "gender": 0.95 if sex == "women" else 0.05}, stature)
    body = builder.bodies.build(params, arm_pose(builder.bodies, params, 45.0))
    assert np.ptp(body.vertices[:, 2]) * 100 == pytest.approx(stature, abs=0.1)
    measures = builder.bodies.tape(body).measure(sex).cm
    assert set(measures) == set(TEMPLATES[sex]) and all(v > 0 for v in measures.values())


def test_the_fitted_parameters_are_clipped_and_the_race_shares_sum_to_one(builder):
    p = builder.phenotype("women", {**MIDDLE, "weight": 9.0, "age": -1.0, "african": 0.9, "asian": 0.8})
    assert (p["weight"], p["age"]) == (3.0, 0.0)
    assert p["african"] + p["asian"] + p["caucasian"] == pytest.approx(1.0)
    assert p["caucasian"] == pytest.approx(0.0)


def test_the_gender_is_the_fitted_one_kept_on_the_templates_side(builder):
    assert builder.phenotype("women", {**MIDDLE, "gender": 0.8})["gender"] == 0.8
    assert builder.phenotype("women", {**MIDDLE, "gender": 0.2})["gender"] == 0.5
    assert builder.phenotype("men", {**MIDDLE, "gender": 0.2})["gender"] == 0.2
    assert builder.phenotype("men", {**MIDDLE, "gender": 0.9})["gender"] == 0.5


def test_a_heavier_body_tapes_larger_at_the_same_stature(builder):
    def tape(weight: float) -> dict[str, float]:
        params = builder.shape("women", {**MIDDLE, "weight": weight}, 165.0)
        return builder.bodies.tape(builder.bodies.build(params, arm_pose(builder.bodies, params, 45.0))).measure("women").cm

    light, heavy = tape(0.3), tape(1.8)
    assert heavy["waist"] > light["waist"] + 15 and heavy["hip"] > light["hip"] + 15
    assert heavy["skirt_length"] == pytest.approx(light["skirt_length"], abs=4.0)


def test_the_mesh_files_are_the_rest_pose_and_load_back(builder, tmp_path):
    import trimesh

    vertices = builder.bodies.build(builder.shape("men", {**MIDDLE, "gender": 0.05}, 178.0)).vertices
    faces = triangles(builder.bodies.faces)
    write_obj(tmp_path / "b.obj", vertices, faces)
    write_glb(tmp_path / "b.glb", vertices, faces)
    obj = trimesh.load(tmp_path / "b.obj", process=False)
    glb = trimesh.load(tmp_path / "b.glb", force="mesh", process=False)
    assert obj.vertices.shape == glb.vertices.shape == vertices.shape and len(obj.faces) == len(glb.faces) == len(faces)
    assert np.ptp(obj.vertices[:, 2]) * 100 == pytest.approx(178.0, abs=0.2)  # obj: z up
    assert np.ptp(glb.vertices[:, 1]) * 100 == pytest.approx(178.0, abs=0.2)  # glb: y up
    assert glb.vertices[:, 2].mean() < glb.vertices[:, 2].max() and glb.bounds[1][2] > glb.bounds[0][2]  # the front faces +z


def test_the_fit_writes_the_obj_glb_and_json(builder, tmp_path):
    params = builder.shape("women", MIDDLE, 165.0)
    rest = builder.bodies.build(params)
    fitted = FittedBody(rest.vertices, rest.vertices, {}, 1.0)
    taped = builder.bodies.tape(builder.bodies.build(params, arm_pose(builder.bodies, params, DOWN_DEG))).measure("women").cm  # the tape needs straight arms
    result = CaptureFit("women", 165.0, taped, {n: 1.0 for n in taped}, {n: "mesh" for n in taped}, taped, taped, {n: 0.0 for n in taped}, 1.0, shape=params, body=fitted)
    paths = result.write_body(tmp_path / "out", builder.bodies.faces)
    assert all(p.is_file() and p.stat().st_size > 0 for p in paths.values())
    meta = json.loads(paths["json"].read_text())
    assert meta["method"] == "anny_fit_v1" and meta["measure_names"] == list(taped) and meta["source"] == {n: "mesh" for n in taped}
    # ruling C71: nothing of the person's body goes to disk in clear text but the mesh itself
    assert not {"sex", "height_cm", "phenotype", "measures_cm"} & meta.keys()
    assert not any(str(v) in paths["json"].read_text() for v in (165.0, *taped.values()))
    with pytest.raises(ValueError, match="no body"):
        CaptureFit("women", 165.0, {}, {}, {}, {}, None, {}, 1.0).write_body(tmp_path / "none", builder.bodies.faces)


def test_the_outline_of_the_right_body_agrees_with_its_own_picture(builder):
    # the overlay's camera is the refinement's; this checks the silhouette fill and the IoU helper on a rendered photo
    params = builder.bodies.fit_height({**builder.phenotype("women", MIDDLE)}, 165.0)
    posed = builder.bodies.build(params, arm_pose(builder.bodies, params, 45.0))
    photo = render(posed.vertices, builder.bodies.faces, "front", builder.bodies.region, Look(), (480, 640))
    wall = np.array(Look().wall_bgr) * np.linspace(1.0, 0.94, photo.shape[0])[:, None, None]  # the renderer darkens the wall towards the floor
    mask = np.abs(photo - wall).sum(axis=2) > 36
    from benchmark.synth.render import camera

    cam = camera(posed.vertices, "front", Look(), (480, 640))
    px, py, _ = cam.project(posed.vertices)
    sil = overlay.silhouette(np.stack([px, py], axis=1), builder.bodies.faces, (480, 640))
    assert overlay.overlap(sil, mask) > 0.9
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
        rng.uniform(45, 110, n),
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
    assert set(FITTED) <= set(PARAMS) and "gender" in FITTED


def test_every_training_capture_is_shown_at_its_exact_and_at_typed_heights():
    a = _arrays(20)
    x, y = augmented(a, 2, 5)
    assert len(x) == len(y) == 60
    heights = x[:, -4]  # the height is the last feature before the sex flag and the two weight inputs
    assert np.allclose(heights[:20], a.height_cm) and (heights[20:40] != a.height_cm).any() and np.abs(heights[20:] - np.tile(a.height_cm, 2)).max() <= 2.0 + 1.3
    assert np.allclose(y[:20], y[20:40])  # the targets stay the truth


def test_a_weight_is_typed_on_every_second_typed_draw_and_the_exact_copy():
    a = _arrays(20)
    x, _ = augmented(a, 4, 5)
    typed = x[:, -1].reshape(5, 20)  # the flag: the exact copy, then four typed-height draws
    assert typed.tolist() == [[1.0] * 20, [0.0] * 20, [1.0] * 20, [0.0] * 20, [1.0] * 20]
    weights = x[:, -2].reshape(5, 20)
    assert (np.abs(weights[0] - a.masses) <= 2.5 + 1.5 + 1.3).all() and (weights[1] == 70.0).all()


def test_the_skinning_kernel_cache_key_does_not_depend_on_the_hosts_cpu_features():
    import warp

    from anny_fit import body  # noqa: F401  # sets the flags on import

    assert "-march=native" not in warp.config.cpu_compiler_flags.split()
