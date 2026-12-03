"""Anny ground truth. Needs torch and anny (requirements-benchmark.txt), so it lives outside tests/ and CI's pytest never collects it: `make benchmark-test`."""

import anny
import numpy as np
import pytest
import torch

from benchmark.body_truth import BodyTape
from benchmark.fields import ADVISORY_CM
from benchmark.synth.anny_body import AnnyBodies, arm_pose

AVERAGE = dict(age=0.5, muscle=0.5, weight=0.5, height=0.5, proportions=0.5)


@pytest.fixture(scope="module")
def bodies() -> AnnyBodies:
    return AnnyBodies()


def taped(bodies: AnnyBodies, gender: float, stature_cm: float, **kw) -> tuple[BodyTape, dict[str, float]]:
    params = bodies.fit_height({**AVERAGE, **kw, "gender": gender}, stature_cm)
    body = bodies.build(params)
    tape = bodies.tape(body)
    return tape, tape.measure("women" if gender > 0.5 else "men").cm


def test_the_height_parameter_is_fitted_to_the_requested_stature(bodies):
    for target in (152.0, 170.0, 188.0):
        params = bodies.fit_height({**AVERAGE, "gender": 0.5}, target)
        body = bodies.build(params)
        assert np.ptp(body.vertices[:, 2]) * 100 == pytest.approx(target, abs=0.1)


def test_a_body_of_known_height_reads_that_height_to_the_tape(bodies):
    tape, _ = taped(bodies, 0.0, 178.0)
    assert tape.stature * 100 == pytest.approx(178.0, abs=0.1)


def test_the_tape_agrees_with_annys_own_waist_ring_at_the_ring_height_within_one_centimetre(bodies):
    params = bodies.fit_height({**AVERAGE, "gender": 1.0}, 165.0)
    body = bodies.build(params)
    anthro = anny.Anthropometry(bodies.model)
    ring = float(anthro(torch.tensor(body.vertices, dtype=torch.float32)[None])["waist_circumference"][0]) * 100
    ring_z = float(body.vertices[list(anthro.waist_vertex_indices), 2].mean())
    tape = bodies.tape(body)
    assert tape.trunk_girth(ring_z) * 100 == pytest.approx(ring, abs=1.0)
    # the tailor's waist is the narrowest girth, so it sits at or above the ring and is no wider
    assert tape.measure("women").cm["waist"] <= ring + 0.5


@pytest.mark.parametrize("gender, stature, kw", [(1.0, 160.0, {}), (1.0, 172.0, {"weight": 0.7}), (0.0, 176.0, {}), (0.0, 188.0, {"muscle": 0.7, "weight": 0.6})])
def test_every_field_is_inside_the_vault_advisory_range(bodies, gender, stature, kw):
    _, cm = taped(bodies, gender, stature, **kw)
    assert len(cm) == (17 if gender > 0.5 else 14)
    for name, value in cm.items():
        lo, hi = ADVISORY_CM[name]
        assert lo <= value <= hi, f"{name} {value} outside {lo}-{hi}"


def test_circumferences_order_as_a_body_does(bodies):
    _, cm = taped(bodies, 1.0, 165.0)
    assert cm["bust"] > cm["under_bust"] and cm["thigh"] > cm["knee"] and cm["half_length"] > cm["shoulder_to_waist"] > cm["shoulder_to_under_bust"] > cm["shoulder_to_bust_point"]


def test_the_arm_pose_hangs_the_arm_straight_at_the_requested_angle(bodies):
    params = bodies.fit_height({**AVERAGE, "gender": 0.0}, 176.0)
    body = bodies.build(params, arm_pose(bodies, params, 30.0))
    for s in "lr":
        for a, b in (("shoulder", "elbow"), ("elbow", "wrist")):
            d = body.joints[f"{b}_{s}"] - body.joints[f"{a}_{s}"]
            assert np.degrees(np.arccos(-d[2] / np.linalg.norm(d))) == pytest.approx(30.0, abs=1.0)
