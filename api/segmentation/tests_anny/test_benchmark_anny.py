"""Anny ground truth. Needs torch and anny (requirements-benchmark.txt), so it lives outside tests/ and CI's pytest never collects it: `make benchmark-test`."""

import json

import anny
import numpy as np
import pytest
import torch

from benchmark.body_truth import RING_TOLERANCE_CM, BodyTape, MeasureError
from benchmark.fields import ADVISORY_CM, out_of_range
from benchmark.synth.anny_body import AnnyBodies, arm_pose

AVERAGE = dict(age=0.5, muscle=0.5, weight=0.5, height=0.5, proportions=0.5)
HANG_DEG = 5.0  # the tape's posture (anny_fit.body.DOWN_DEG): arms straight and hanging; the rest pose bends the elbows, and ANSUR's sleeve needs a straight arm
APEX_ARCS = ("shoulder_to_bust_point", "shoulder_to_under_bust", "shoulder_to_waist", "half_length", "gown_length")


@pytest.fixture(scope="module")
def bodies() -> AnnyBodies:
    return AnnyBodies()


def taped(bodies: AnnyBodies, gender: float, stature_cm: float, **kw) -> tuple[BodyTape, dict[str, float]]:
    params = bodies.fit_height({**AVERAGE, **kw, "gender": gender}, stature_cm)
    body = bodies.build(params, arm_pose(bodies, params, HANG_DEG))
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


BODIES = [
    (1.0, 160.0, {}),
    (1.0, 172.0, {"weight": 0.7}),
    (1.0, 155.0, {"weight": 0.15}),
    (0.0, 176.0, {}),
    (0.0, 188.0, {"muscle": 0.7, "weight": 0.6}),
    (0.0, 168.0, {"weight": 0.2}),
]


def ring_of(bodies: AnnyBodies, body) -> tuple[float, float]:
    """Anny's own waist ring on a mesh, read straight from anny.Anthropometry: (mean ring height, girth), in metres."""
    anthro = anny.Anthropometry(bodies.model)
    girth = float(anthro(torch.tensor(body.vertices, dtype=torch.float32)[None])["waist_circumference"][0])
    return float(body.vertices[list(anthro.waist_vertex_indices), 2].mean()), girth


@pytest.mark.parametrize("gender, stature, kw", BODIES)
@pytest.mark.parametrize("abduction", [HANG_DEG, 15.0, 45.0])
def test_the_taped_waist_is_annys_waist_ring_within_the_tolerance_either_way(bodies, gender, stature, kw, abduction):
    params = bodies.fit_height({**AVERAGE, **kw, "gender": gender}, stature)
    body = bodies.build(params, arm_pose(bodies, params, abduction))
    ring_z, ring_girth = ring_of(bodies, body)
    tape = bodies.tape(body)
    truth = tape.measure("women" if gender > 0.5 else "men")
    assert truth.landmarks["waist"] == pytest.approx(ring_z)  # the ring's height, no clamp
    assert abs(truth.cm["waist"] - ring_girth * 100) <= RING_TOLERANCE_CM  # two-sided: neither narrower nor wider than the ring


def test_a_waist_that_disagrees_with_the_ring_either_way_is_refused(bodies):
    params = bodies.fit_height({**AVERAGE, "gender": 1.0}, 165.0)
    body = bodies.build(params)
    ring_z, ring_girth = ring_of(bodies, body)
    for wrong in (ring_girth - 0.05, ring_girth + 0.05):
        tape = BodyTape(body.vertices, bodies.faces, body.joints, bodies.arm_mask, (ring_z, wrong))
        with pytest.raises(MeasureError, match="waist ring"):
            tape.measure("women")


@pytest.mark.parametrize("gender, stature, kw", [b for b in BODIES if b[0] > 0.5])
def test_the_under_bust_is_the_fold_below_the_bust_and_not_the_waist(bodies, gender, stature, kw):
    tape, cm = taped(bodies, gender, stature, **kw)
    lm = tape.measure("women").landmarks
    left = tape.trunk_points(lm["bust"])
    left = left[left[:, 0] > 0]
    apex_drop = float(left[np.argmin(left[:, 1])][2]) - lm["under_bust"]
    assert 0.02 <= apex_drop <= 0.07  # the fold lies a few centimetres under the apex
    assert lm["under_bust"] - lm["waist"] > 0.04 * tape.stature  # well above the waist: the two are different girths
    assert cm["bust"] - cm["under_bust"] > 3.0 and cm["under_bust"] > cm["waist"]


@pytest.mark.parametrize("gender, stature, kw", BODIES)
def test_the_hip_is_the_fullest_buttocks_well_above_the_crotch(bodies, gender, stature, kw):
    tape, cm = taped(bodies, gender, stature, **kw)
    lm = tape.measure("women" if gender > 0.5 else "men").landmarks
    assert lm["hip"] - lm["crotch"] > 0.03 * tape.stature  # not pinned to the crotch
    assert 0.47 * tape.stature + tape.floor < lm["hip"] < 0.575 * tape.stature + tape.floor  # not at the band's edges
    rear = {z: tape.trunk_points(z)[:, 1].max() for z in np.arange(lm["hip"] - 0.05, lm["hip"] + 0.05, 0.004)}
    assert max(rear, key=rear.get) == pytest.approx(lm["hip"], abs=0.01)  # the rearmost height in the window
    assert cm["hip"] > cm["waist"]


@pytest.mark.parametrize("gender, stature, kw", BODIES)
def test_no_two_fields_of_one_template_are_the_same_number(bodies, gender, stature, kw):
    _, cm = taped(bodies, gender, stature, **kw)
    values = list(cm.values())
    assert len(set(values)) == len(values)


def test_a_skirt_hangs_plumb_and_a_gown_from_the_bust_so_neither_copies_the_trouser_or_the_torso_lengths(bodies):
    _, cm = taped(bodies, 1.0, 165.0)
    assert 0.3 < abs(cm["skirt_length"] - cm["trouser_length"]) < 4.0  # the outseam follows the hip, the skirt hangs plumb
    assert abs(cm["gown_length"] - (cm["shoulder_to_waist"] + cm["trouser_length"])) > 0.3  # not the sum it used to be
    assert cm["gown_length"] > cm["skirt_length"] + cm["shoulder_to_bust_point"]


def test_the_truth_is_the_same_whichever_way_the_arms_are_posed(bodies):
    """The tape must not move the trunk's numbers with the arms, whatever pose a mesh is taped in (the truth is taped with the arms hanging)."""
    params = bodies.fit_height({**AVERAGE, "gender": 1.0}, 165.0)
    rest = bodies.tape(bodies.build(params, arm_pose(bodies, params, HANG_DEG))).measure("women").cm
    for deg in (15.0, 45.0):
        posed = bodies.tape(bodies.build(params, arm_pose(bodies, params, deg))).measure("women").cm
        for name in ("bust", "under_bust", "waist", "hip", "thigh", "knee", "trouser_length", "shoulder_to_waist"):
            assert posed[name] == pytest.approx(rest[name], abs=1.5), (deg, name)


@pytest.mark.parametrize("gender, stature, kw", [(1.0, 160.0, {}), (1.0, 172.0, {"weight": 0.7}), (0.0, 176.0, {}), (0.0, 188.0, {"muscle": 0.7, "weight": 0.6})])
def test_every_field_is_inside_the_vault_advisory_range_give_or_take_the_generators_slack(bodies, gender, stature, kw):
    """Anny's bust is shallow, so its fold lies 3 to 4 cm under the apex and shoulder_to_under_bust reads about 23 cm, a little under the
    vault's 25 cm advisory minimum; the generator's 25% slack covers it and every other field is inside the range itself."""
    _, cm = taped(bodies, gender, stature, **kw)
    assert len(cm) == (18 if gender > 0.5 else 14)
    assert out_of_range(cm) == {}
    for name, value in cm.items():
        if name != "shoulder_to_under_bust":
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


def test_the_generator_logs_only_the_folder_it_wrote_and_keeps_the_truth_on_disk(tmp_path, capsys):
    from benchmark.dataset import load_dataset
    from benchmark.synth.generate import main

    assert main([str(tmp_path / "set"), "--count", "2", "--size", "240x320"]) == 0
    logged = [line for line in capsys.readouterr().err.splitlines() if not line.startswith("  resampling")]
    assert logged == ["wrote subject_001_women", "wrote subject_002_men"]
    subjects = load_dataset(tmp_path / "set")
    assert [s.sex for s in subjects] == ["women", "men"] and all(s.truth_cm for s in subjects)
    meta = json.loads((tmp_path / "set" / "subject_001_women" / "truth.json").read_text())["meta"]
    assert meta["truth_pose"].startswith("arms hanging")


def test_retape_rebuilds_each_body_from_its_phenotype_and_tapes_it_arms_down(tmp_path):
    """A set drawn arms down, re-taped: the rebuilt bodies tape to the stored truth, the old values are kept, the photos are copied."""
    from benchmark.synth.generate import main
    from benchmark.synth.retape import main as retape

    assert main([str(tmp_path / "set"), "--count", "2", "--size", "240x320", "--profile", "heldout"]) == 0
    assert retape(["set", str(tmp_path / "set"), str(tmp_path / "down"), "--workers", "1"]) == 0
    for name in ("subject_001_women", "subject_002_men"):
        before = json.loads((tmp_path / "set" / name / "truth.json").read_text())
        after = json.loads((tmp_path / "down" / name / "truth.json").read_text())
        assert after["meta"]["measures_front"] == before["measures"] and (tmp_path / "down" / name / "front.jpg").is_file()
        for k, v in before["measures"].items():
            # the front lengths run down a section through the bust apex, which can move a vertex over on a body rebuilt from a phenotype
            # rounded to four places; every other tape lands on the stored truth
            tol = 1.0 if k in APEX_ARCS and before["sex"] == "women" else 0.15
            assert after["measures"][k] == pytest.approx(v, abs=tol), (name, k)
