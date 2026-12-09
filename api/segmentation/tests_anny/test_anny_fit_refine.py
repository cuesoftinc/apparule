"""The refinement of the arms and cameras to a given Anny body, and the tape on the result. Needs torch and anny (requirements-benchmark.txt): `make benchmark-test`."""

import math

import numpy as np
import pytest
import torch

from anny_fit import camera as cam
from anny_fit import overlay
from anny_fit.body import ARM_BONES, DOWN_DEG, FitModel, rotation_matrices
from anny_fit.estimate import pose_and_tape
from anny_fit.observations import Observation, clean_mask, contour_points
from anny_fit.refine import RefineConfig, pseudo_huber, vertex_normals
from anny_fit.tape import FittedBody, build_shape, tape_measure
from benchmark.synth.anny_body import arm_pose
from benchmark.synth.render import Look
from benchmark.synth.render import camera as render_camera

SIZE = (480, 640)
MIDDLE = dict(gender=1.0, age=0.5, muscle=0.5, weight=0.6, height=0.5, proportions=0.5, cupsize=0.5, firmness=0.5, african=1 / 3, asian=1 / 3, caucasian=1 / 3)


@pytest.fixture(scope="module")
def model() -> FitModel:
    return FitModel()


@pytest.fixture(scope="module")
def body(model):
    params = model.bodies.fit_height(dict(MIDDLE), 165.0)
    return params, model.bodies.build(params, arm_pose(model.bodies, params, 45.0))


def test_the_camera_projects_like_the_renderer_that_makes_the_photos(model, body):
    _, b = body
    v = b.vertices
    rc = render_camera(v, "front", Look(), SIZE)
    dist = -float(rc.cam @ rc.fwd)
    vc = cam.ViewCamera(
        yaw=torch.zeros(1),
        ppx=torch.tensor([(rc.cx - SIZE[0] / 2) / SIZE[0]], dtype=torch.float32),
        ppy=torch.tensor([(rc.cy - SIZE[1] / 2) / SIZE[1]], dtype=torch.float32),
        distance=torch.tensor([dist], dtype=torch.float32),
        height=torch.tensor([rc.cam[2] - v[:, 2].min()], dtype=torch.float32),
        pitch=torch.zeros(1),
        vfov=torch.tensor([math.radians(60.0)], dtype=torch.float32),
    )
    vt = torch.tensor(v, dtype=torch.float32)[None]
    mine = cam.project(vt, "front", vc, vt[..., 2].amin(-1), SIZE)[0].numpy()
    theirs = np.stack(rc.project(v)[:2], axis=1)
    assert np.abs(mine - theirs).max() < 0.01


def test_rotation_matrices_are_rotations_and_the_zero_vector_is_the_identity():
    r = rotation_matrices(torch.tensor([[0.0, 0.0, 0.0], [0.3, -0.2, 0.5]]))
    assert torch.allclose(r[0], torch.eye(4))
    rot = r[1, :3, :3]
    assert torch.allclose(rot @ rot.T, torch.eye(3), atol=1e-5) and float(torch.det(rot)) == pytest.approx(1.0, abs=1e-5)


def test_vertex_normals_are_unit_and_batched(model, body):
    _, b = body
    v = torch.tensor(np.stack([b.vertices, b.vertices * 1.1]), dtype=torch.float32)
    n = vertex_normals(v, torch.from_numpy(model.faces).long())
    assert n.shape == v.shape
    assert torch.allclose(n.norm(dim=-1), torch.ones(n.shape[:2]), atol=1e-4)


def test_the_loss_distance_is_flat_inside_and_grows_past_the_mask_edge():
    assert float(pseudo_huber(torch.tensor(0.0))) == 0.0
    assert float(pseudo_huber(torch.tensor(5.0))) > float(pseudo_huber(torch.tensor(1.0))) > 0.0


def test_the_mask_is_cleaned_and_the_contour_follows_its_edge():
    m = np.zeros((100, 80), bool)
    m[10:90, 20:60] = True
    m[2:4, 2:4] = True  # an island
    cleaned = clean_mask(m)
    assert not cleaned[2:4, 2:4].any() and cleaned[10:90, 20:60].all()
    pts = contour_points(cleaned)
    assert len(pts) > 0 and pts[:, 0].min() == 20 and pts[:, 1].max() == 89


def perfect_observations(model, params, body_mesh) -> dict[str, Observation]:
    """What both photos would show if the segmenter and the pose model were exact: the body's own silhouette and keypoints."""
    out = {}
    v = torch.tensor(body_mesh.vertices, dtype=torch.float32)[None]
    for view in ("front", "side"):
        rc = render_camera(body_mesh.vertices, view, Look(), SIZE)
        dist = -float(rc.cam @ rc.fwd)
        vc = cam.ViewCamera(
            yaw=torch.zeros(1),
            ppx=torch.tensor([(rc.cx - SIZE[0] / 2) / SIZE[0]], dtype=torch.float32),
            ppy=torch.tensor([(rc.cy - SIZE[1] / 2) / SIZE[1]], dtype=torch.float32),
            distance=torch.tensor([dist], dtype=torch.float32),
            height=torch.tensor([rc.cam[2] - body_mesh.vertices[:, 2].min()], dtype=torch.float32),
            pitch=torch.zeros(1),
            vfov=torch.tensor([math.radians(60.0)], dtype=torch.float32),
        )
        uv = cam.project(v, view, vc, v[..., 2].amin(-1), SIZE)[0].numpy()
        mask = overlay.silhouette(uv, model.faces, SIZE)
        kps = model.keypoints({"vertices": v})[0]
        kuv = cam.project(kps[None], view, vc, v[..., 2].amin(-1), SIZE)[0].numpy()
        marks = np.zeros((33, 4), np.float32)
        from anny_fit.body import KEYPOINTS

        for (_, idx, _), p in zip(KEYPOINTS, kuv, strict=True):
            marks[idx] = [p[0] / SIZE[0], p[1] / SIZE[1], 0.0, 1.0]
        from anny_fit.observations import observe

        out[view] = observe(marks, mask, SIZE)
    return out


def hanging(model, params):
    """The body of `params` with the arms hanging, posed the way the truth is (benchmark.synth.anny_body.arm_pose at DOWN_DEG)."""
    return model.bodies.build(params, arm_pose(model.bodies, params, DOWN_DEG))


def test_the_refinement_poses_the_body_it_is_given_as_the_photos_show_it(model, body):
    params, b = body
    truth = model.bodies.tape(hanging(model, params)).measure("women").cm
    obs = perfect_observations(model, params, b)
    cfg = RefineConfig(restarts=2, iters_pose=60, threads=2)
    ref, fitted, got = pose_and_tape(model, obs, 165.0, params, "women", cfg)
    assert ref.shape == params  # the body is held as it is
    assert np.ptp(fitted.rest_vertices[:, 2]) == pytest.approx(1.65, abs=0.002)
    assert set(got) == set(truth)
    for name in truth:
        assert abs(got[name] - truth[name]) < 0.3, name  # the photo's arms do not reach the tape: the body is taped with its arms hanging


def test_a_fitted_body_is_taped_with_the_truth_tape(model, body):
    _, b = body
    fb = FittedBody(b.vertices, b.vertices, b.joints, 1.0, b.vertices, b.joints)
    assert tape_measure(model, fb, "women", "front") == tape_measure(model, fb, "women", "down") == model.bodies.tape(b).measure("women").cm
    with pytest.raises(ValueError):
        tape_measure(model, FittedBody(b.vertices, b.vertices, b.joints, 1.0), "women")  # no arms-down body to tape
    with pytest.raises(ValueError):
        tape_measure(model, fb, "women", "sideways")


def test_the_fitted_body_is_taped_with_its_arms_hanging_as_the_truth_is(model, body):
    """build_shape hangs the arms on the bone poses alone; its tape matches the truth's arms-down tape, and differs from the 45 degree one
    where the arm pose changes a tape (the sleeve most)."""
    params, b = body
    fb = build_shape(model, params, 1.65)
    down, front = tape_measure(model, fb, "women"), model.bodies.tape(b).measure("women").cm
    truth = model.bodies.tape(hanging(model, params)).measure("women").cm
    assert set(down) == set(truth)
    for name in truth:
        assert down[name] == pytest.approx(truth[name], abs=0.1), name
    assert down["sleeve_length"] - front["sleeve_length"] > 2.0  # raising the arm brings the elbow towards the shoulder point
    for name in ("waist", "hip", "thigh", "knee", "trouser_length"):
        assert down[name] == pytest.approx(front[name], abs=0.05), name
    for side, sign in (("l", 1.0), ("r", -1.0)):
        for a, c in (("shoulder", "elbow"), ("elbow", "wrist")):
            d = fb.down_joints[f"{c}_{side}"] - fb.down_joints[f"{a}_{side}"]
            assert np.degrees(np.arctan2(sign * d[0], -d[2])) == pytest.approx(DOWN_DEG, abs=0.5)
            assert abs(d[1]) / np.linalg.norm(d) < 0.02  # in the frontal plane


def test_a_hanging_arm_that_touches_the_trunk_is_taped_on_its_own(model):
    """A heavy body's arms-down upper arm meets the trunk; its girth is cut on arm vertices only, so it reads as the raised arm does."""
    params = model.bodies.fit_height(dict(MIDDLE, weight=2.6, cupsize=0.9), 165.0)
    down = tape_measure(model, build_shape(model, params, 1.65), "women")
    raised = model.bodies.tape(model.bodies.build(params, arm_pose(model.bodies, params, 30.0))).measure("women").cm
    assert down["sleeve_width"] == pytest.approx(raised["sleeve_width"], abs=1.5)


def test_the_arm_bones_the_fit_moves_are_the_ones_the_generator_poses(model):
    assert set(ARM_BONES) <= set(model.model.bone_labels)


def test_a_restart_the_tape_cannot_read_gives_way_to_the_next_best(monkeypatch):
    from anny_fit import refine, tape

    class Ranked:
        def __init__(self, *_):
            pass

        def run_ranked(self):
            return ["best", "second", "third"]

    monkeypatch.setattr(refine, "Refiner", Ranked)
    monkeypatch.setattr(tape, "build_body", lambda model, res, stature: res)
    monkeypatch.setattr(tape, "tape_measure", lambda model, body, sex: {"waist": 80.0} if body == "second" else {})
    res, _, taped = pose_and_tape(object(), {}, 165.0, {}, "women", None)
    assert res == "second" and taped == {"waist": 80.0}
    monkeypatch.setattr(tape, "tape_measure", lambda model, body, sex: {})
    res, _, taped = pose_and_tape(object(), {}, 165.0, {}, "women", None)
    assert res == "best" and taped == {}  # none readable: the best restart and no measures, which the estimator refuses
