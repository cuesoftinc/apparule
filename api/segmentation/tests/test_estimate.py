import math

import pytest

from app.config import CALIBRATION, QC
from measurement.estimate import Estimator, View, ellipse_circumference
from tests.conftest import example, person

TEMPLATES = {
    "women": [m["name"] for m in example("capture.ready")["data"]["measures"]],
    "men": ["shoulder", "chest", "waist", "top_length", "thigh", "hip", "knee", "shin", "waist_to_knee", "trouser_length", "trouser_inseam", "biceps", "sleeve_length", "neck"],
}


def _estimator(height_cm: float = 170) -> Estimator:
    return Estimator(View(person("front"), 150.0), View(person("side"), 150.0), height_cm, CALIBRATION, QC)


def test_circle_is_a_special_ellipse():
    assert ellipse_circumference(10, 10) == pytest.approx(math.pi * 10)


def test_run_width_finds_the_run_under_the_point():
    front = View(person("front"), 150.0)
    torso_row = front.torso_row(0.5)
    # Torso spans 0.38-0.62 of 1000 px; the arms are separate runs.
    assert front.run_width(torso_row, front.body_center_x) == pytest.approx(240, abs=2)
    assert front.run_width(torso_row, 0.67 * 1000) == pytest.approx(50, abs=2)
    assert front.run_width(10, 500) is None  # empty row


def test_crotch_is_where_the_legs_part():
    front = View(person("front"), 150.0)
    assert front.crotch_y() == pytest.approx(0.60 * 1600, abs=2)


@pytest.mark.parametrize("template", ["women", "men"])
def test_every_template_measure_has_an_estimator(template):
    est = _estimator()
    for name in TEMPLATES[template]:
        assert est.supports(name), name
        value = est.estimate(name)
        assert value is not None and value.value_cm > 0, name


def test_values_scale_with_height():
    short, tall = _estimator(150), _estimator(180)
    for name in ("sleeve_length", "trouser_length"):
        assert tall.estimate(name).value_cm / short.estimate(name).value_cm == pytest.approx(180 / 150)
    assert tall.estimate("waist").value_cm > short.estimate("waist").value_cm


def test_girth_uses_front_width_and_side_depth():
    est = _estimator()
    waist = est.girth(0.62)
    width = 240 * est.scale_front
    depth = 160 * est.scale_side
    assert waist.value_cm == pytest.approx(ellipse_circumference(width, depth), rel=0.02)


def test_confidence_in_unit_range_and_sharpness_lowers_it():
    sharp = _estimator()
    soft = Estimator(View(person("front"), 80.0), View(person("side"), 80.0), 170, CALIBRATION, QC)
    a = sharp.confidence(sharp.estimate("waist"))
    b = soft.confidence(soft.estimate("waist"))
    assert 0 <= b < a <= 1
    assert b == pytest.approx(a * 0.9, abs=0.01)


def test_height_suspect_flags_an_implausible_torso():
    assert _estimator().height_suspect() is False
    stretched = person("front", **{"23": (0.58, 0.85), "24": (0.42, 0.85)})
    est = Estimator(View(stretched, 150.0), View(person("side"), 150.0), 170, CALIBRATION, QC)
    assert est.height_suspect() is True


# -- limb split, stature scaling, weight ------------------------------------


def _touching_arm_front():
    """A front view whose left arm hangs against the torso (no gap, its landmarks on it): the mask run on the arm's rows is torso plus arm."""
    d = person("front", **{"11": (0.645, 0.25), "13": (0.645, 0.40), "15": (0.645, 0.55)})
    d.mask[int(0.25 * 1600) : int(0.55 * 1600), int(0.63 * 1000) : int(0.70 * 1000)] = False
    d.mask[int(0.25 * 1600) : int(0.55 * 1600), int(0.62 * 1000) : int(0.67 * 1000)] = True
    return View(d, 150.0)


def test_arm_touching_the_torso_is_cut_from_the_trunk_width():
    front = _touching_arm_front()
    y = front.torso_row(0.5)
    joined = front.run_width(y, front.body_center_x)
    trunk = front.trunk_width(y, front.body_center_x)
    assert joined == pytest.approx(290, abs=3)
    assert trunk == pytest.approx(240, abs=6)


def test_biceps_is_read_on_the_arm_alone():
    est = Estimator(_touching_arm_front(), View(person("side"), 150.0), 170, CALIBRATION, QC)
    assert est.front.arm_width("left") == pytest.approx(50, abs=6)


def test_each_leg_is_read_apart():
    front = View(person("front"), 150.0)
    y = front.row_at(0.38)
    assert front.leg_width("left", y) == pytest.approx(0.07 * 1000, abs=8)
    assert front.leg_width("right", y) == pytest.approx(0.07 * 1000, abs=8)


def test_scale_comes_from_the_mask_height_not_the_nose_to_ankle_distance():
    est = _estimator(170)
    mask_px = est.front.mask_height
    assert est.scale_front == pytest.approx(170 / mask_px)
    taller_in_frame = Estimator(View(person("front", **{"28": (0.42, 0.80), "27": (0.58, 0.80)}), 150.0), View(person("side"), 150.0), 170, CALIBRATION, QC)
    assert taller_in_frame.scale_front == pytest.approx(est.scale_front)


def test_stature_constant_matches_the_measured_ratio():
    assert 0.79 <= CALIBRATION.stature_correction <= 0.81


def test_weight_is_optional_and_changes_a_modelled_girth():
    without = _estimator()
    with_weight = Estimator(View(person("front"), 150.0), View(person("side"), 150.0), 170, CALIBRATION, QC, weight_kg=120.0, template="women")
    a, b = without.estimate("waist"), with_weight.estimate("waist")
    assert without.weight_missing and not with_weight.weight_missing
    assert a.weight_sensitive and b.weight_sensitive
    assert a.value_cm != pytest.approx(b.value_cm, abs=0.01)
    heavier = Estimator(View(person("front"), 150.0), View(person("side"), 150.0), 170, CALIBRATION, QC, weight_kg=140.0, template="women")
    assert heavier.estimate("waist").value_cm != pytest.approx(b.value_cm, abs=0.01)


def test_missing_weight_lowers_the_confidence_of_a_weight_modelled_girth():
    without = _estimator()
    with_weight = Estimator(View(person("front"), 150.0), View(person("side"), 150.0), 170, CALIBRATION, QC, weight_kg=70.0, template="women")
    assert without.confidence(without.estimate("waist")) < with_weight.confidence(with_weight.estimate("waist"))
    assert without.confidence(without.estimate("shoulder")) == with_weight.confidence(with_weight.estimate("shoulder"))
