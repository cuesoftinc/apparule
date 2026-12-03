import numpy as np
import pytest
from mannequin import ellipse_perimeter, torso_axes

from tryon.measure import MEN, WOMEN, landmarks, measure_body


def test_landmarks_follow_the_mannequin(woman):
    lm = landmarks(woman)
    assert lm.hps == pytest.approx(55.0, abs=0.01)
    assert lm.waist == pytest.approx(20.0, abs=0.6)
    assert lm.crotch == pytest.approx(-8.0, abs=0.6)
    assert lm.bust > lm.under_bust > lm.waist > lm.hip > lm.crotch > lm.knee > lm.ankle > lm.floor


def test_women_template_is_complete(woman):
    m = measure_body(woman)
    assert set(WOMEN) <= set(m) and "hip" in m
    assert len(WOMEN) == 17 and all(np.isfinite(v) and v > 0 for v in m.values())


def test_men_template_is_complete(man):
    m = measure_body(man)
    assert set(MEN) <= set(m)
    assert len(MEN) == 14 and all(np.isfinite(v) and v > 0 for v in m.values())


@pytest.mark.parametrize("key,zone", [("bust", "bust"), ("waist", "waist"), ("under_bust", "under_bust")])
def test_girths_match_the_ellipse_formula(woman, key, zone):
    lm = landmarks(woman)
    z = getattr(lm, zone)
    expected = ellipse_perimeter(*torso_axes("female", z))
    assert measure_body(woman)[key] == pytest.approx(expected, abs=1.2)


def test_men_chest_and_waist_match_the_ellipse_formula(man):
    lm = landmarks(man)
    m = measure_body(man)
    assert m["chest"] == pytest.approx(ellipse_perimeter(*torso_axes("male", lm.bust)), abs=1.2)
    assert m["waist"] == pytest.approx(ellipse_perimeter(*torso_axes("male", lm.waist)), abs=1.2)


def test_lengths_are_drops_from_the_shoulder(woman):
    lm = landmarks(woman)
    m = measure_body(woman)
    assert m["gown_length"] == pytest.approx(lm.hps - lm.ankle, abs=0.1)
    assert m["shoulder_to_waist"] == pytest.approx(lm.hps - lm.waist, abs=0.1)
    assert m["waist_to_knee"] == pytest.approx(lm.waist - lm.knee, abs=0.1)
    assert m["gown_length"] > m["shoulder_to_waist"] + m["skirt_length"] - 1.0


def test_men_top_length_is_derived_from_the_hip_drop(man):
    lm = landmarks(man)
    assert measure_body(man)["top_length"] == pytest.approx(1.35 * (lm.hps - lm.hip), abs=0.2)


def test_thigh_is_one_leg(woman):
    m = measure_body(woman)
    assert 30.0 < m["thigh"] < 60.0 < m["hip"]
