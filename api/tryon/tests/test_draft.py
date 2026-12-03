import pytest

from tryon.draft import draft_dress, draft_kaftan, draft_trousers, estimate_hip
from tryon.measure import measure_body


@pytest.fixture(scope="module")
def mw(woman):
    return measure_body(woman)


@pytest.fixture(scope="module")
def mm(man):
    return measure_body(man)


def test_dress_knots_are_the_measure_plus_ease(mw):
    d = draft_dress(mw)
    k = {x.name: x for x in d.knots}
    assert k["bust"].kind == "abs" and k["bust"].value == pytest.approx(mw["bust"] + d.ease["bust"])
    assert k["waist"].value == pytest.approx(mw["waist"] + d.ease["waist"])
    assert k["bust"].drop == pytest.approx(mw["shoulder_to_bust_point"])
    assert k["waist"].drop == pytest.approx(mw["shoulder_to_waist"])
    drops = [x.drop for x in d.knots]
    assert drops == sorted(drops)


def test_dress_ease_override(mw):
    d = draft_dress(mw, ease={"bust": 9.0})
    assert d.ease["bust"] == 9.0 and d.ease["waist"] == 3.0
    assert {x.name: x for x in d.knots}["bust"].value == pytest.approx(mw["bust"] + 9.0)


def test_dress_hip_comes_from_the_body_when_present_and_is_estimated_otherwise(mw):
    own = draft_dress(mw)
    assert any("taken from the body" in n for n in own.notes)
    without = {k: v for k, v in mw.items() if k != "hip"}
    est = draft_dress(without)
    assert any("estimated" in n for n in est.notes)
    assert est.params["hip"] == estimate_hip(without)
    assert draft_dress(mw, hip=100.0).params["hip"] == 100.0


def test_dress_names_the_measure_it_lacks(mw):
    with pytest.raises(ValueError, match="bust"):
        draft_dress({k: v for k, v in mw.items() if k != "bust"})


def test_dress_length_is_the_gown_length(mw):
    assert draft_dress(mw).lengths["gown_length"] == mw["gown_length"]


def test_kaftan_default_length_is_six_cm_above_the_knee(mm):
    d = draft_kaftan(mm)
    assert d.lengths["top_length"] == pytest.approx(0.46 * mm["top_length"] + mm["waist_to_knee"] - 6.0, abs=0.1)
    assert draft_kaftan(mm, length_cm=100.0).lengths["top_length"] == 100.0


def test_kaftan_girths_are_measure_plus_ease(mm):
    d = draft_kaftan(mm)
    k = {x.name: x for x in d.knots}
    assert k["chest"].value == pytest.approx(mm["chest"] + d.ease["chest"])
    assert k["waist"].value == pytest.approx(mm["waist"] + d.ease["waist"])
    assert k["hip"].value == pytest.approx(mm["hip"] + d.ease["hip"])


def test_trousers_rise_is_length_minus_inseam(mm):
    d = draft_trousers(mm)
    assert d.lengths["rise"] == pytest.approx(mm["trouser_length"] - mm["trouser_inseam"])
    k = {x.name: x for x in d.knots}
    assert k["knee"].value == pytest.approx(mm["knee"] + d.ease["knee"])
    assert k["hem"].drop == mm["trouser_length"]


def test_men_drafts_refuse_a_women_template(mw):
    with pytest.raises(ValueError):
        draft_kaftan(mw)
