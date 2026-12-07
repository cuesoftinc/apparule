import pytest

from tryon.draft import MeasureError, check_measures, draft_dress, draft_kaftan, draft_trousers, estimate_hip, kaftan_length
from tryon.measure import WOMEN, measure_body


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


def test_women_template_has_eighteen_measures_with_hip(mw):
    assert len(WOMEN) == 18 and "hip" in WOMEN and set(mw) == set(WOMEN)


def test_dress_takes_the_measured_hip(mw):
    d = draft_dress(mw)
    assert d.params["hip"] == mw["hip"] and d.sources["hip"] == "measured"
    assert {x.name: x for x in d.knots}["hip"].value == pytest.approx(mw["hip"] + d.ease["hip"])
    assert not any("estimated" in n for n in d.notes)
    assert draft_dress(mw, hip=100.0).params["hip"] == 100.0 and draft_dress(mw, hip=100.0).sources["hip"] == "given"


def test_dress_estimates_the_hip_only_when_it_is_absent_and_says_so(mw):
    without = {k: v for k, v in mw.items() if k != "hip"}
    est = draft_dress(without)
    assert est.sources["hip"] == "estimated" and est.params["hip"] == estimate_hip(without)
    assert any("estimated" in n and "not measured" in n for n in est.notes)
    assert abs(est.params["hip"] - mw["hip"]) < 6.0  # near the mannequin's hip, which is not what set the formula


def test_estimate_hip_reads_bust_and_thigh():
    assert estimate_hip({"bust": 80.0, "thigh": 54.0}) == pytest.approx(0.5 * (100.0 + 92.0))


def test_dress_names_the_measure_it_lacks(mw):
    with pytest.raises(ValueError, match="bust"):
        draft_dress({k: v for k, v in mw.items() if k != "bust"})


def test_dress_length_is_the_gown_length(mw):
    assert draft_dress(mw).lengths["gown_length"] == mw["gown_length"]


def test_kaftan_default_hem_is_mid_calf(mm):
    d = draft_kaftan(mm)
    assert d.lengths["top_length"] == pytest.approx(0.46 * mm["top_length"] + mm["waist_to_knee"] + 0.5 * mm["shin"], abs=0.1)
    assert d.lengths["top_length"] == kaftan_length(mm)
    below_knee = d.lengths["top_length"] - (0.46 * mm["top_length"] + mm["waist_to_knee"])
    assert 0.4 * mm["shin"] < below_knee < 0.6 * mm["shin"]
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
    assert {x.name: x for x in d.knots}["hem"].drop == mm["trouser_length"]


def test_trouser_leg_is_one_width_from_the_thigh_line_down(mm):
    k = {x.name: x for x in draft_trousers(mm).knots}
    assert k["thigh"].value == pytest.approx(mm["thigh"] + 6.0)
    assert k["knee"].value == k["thigh"].value == k["hem"].value
    narrow = {x.name: x for x in draft_trousers(mm, ease={"taper": 8.0}).knots}
    assert narrow["hem"].value == pytest.approx(narrow["thigh"].value - 8.0) == pytest.approx(narrow["knee"].value)


def test_men_drafts_refuse_a_women_template(mw):
    with pytest.raises(ValueError, match="missing"):
        draft_kaftan(mw)


def test_a_nan_measure_is_named():
    with pytest.raises(MeasureError, match="waist must be a number"):
        draft_dress(dict(DRESS_OK, waist=float("nan")))
    with pytest.raises(MeasureError, match="bust must be a number"):
        draft_dress(dict(DRESS_OK, bust="80"))


def test_negative_zero_and_out_of_range_measures_are_refused():
    for bad, msg in ((-5.0, "must be positive"), (0.0, "must be positive"), (9.0, "outside 10 to 200"), (250.0, "outside 10 to 200")):
        with pytest.raises(MeasureError, match=msg):
            draft_dress(dict(DRESS_OK, bust=bad))
    with pytest.raises(MeasureError, match="chest"):
        draft_kaftan(dict(MEN_OK, chest=-1.0))
    with pytest.raises(MeasureError, match="knee"):
        draft_trousers(dict(MEN_OK, knee=float("inf")))


def test_swapped_drops_are_refused_with_both_names():
    with pytest.raises(MeasureError, match="shoulder_to_bust_point 40.0 cm must be shorter than shoulder_to_under_bust 30.0 cm"):
        draft_dress(dict(DRESS_OK, shoulder_to_bust_point=40.0, shoulder_to_under_bust=30.0))
    with pytest.raises(MeasureError, match="half_length"):
        draft_dress(dict(DRESS_OK, half_length=20.0))
    with pytest.raises(MeasureError, match="trouser_inseam"):
        draft_trousers(dict(MEN_OK, trouser_inseam=120.0, trouser_length=100.0))
    with pytest.raises(MeasureError, match="knee"):
        draft_trousers(dict(MEN_OK, knee=70.0, thigh=50.0))


def test_measures_outside_the_advisory_range_draft_with_a_double_check_note():
    d = draft_dress(dict(DRESS_OK, bust=170.0))
    assert any("bust 170.0 cm is outside the usual 60 to 160 cm" in n for n in d.notes)
    assert check_measures({"waist": 80.0}, ("waist",)) == []


def test_a_kaftan_hem_above_the_waist_is_refused():
    with pytest.raises(MeasureError, match="does not reach below the waist"):
        draft_kaftan(MEN_OK, length_cm=20.0)


DRESS_OK = {"bust": 88.0, "under_bust": 74.0, "waist": 70.0, "hip": 96.0, "thigh": 54.0, "shoulder_to_bust_point": 24.0,
            "shoulder_to_under_bust": 32.0, "shoulder_to_waist": 40.0, "half_length": 62.0, "waist_to_knee": 60.0, "gown_length": 140.0}  # fmt: skip
MEN_OK = {"chest": 96.0, "waist": 82.0, "hip": 98.0, "top_length": 88.0, "biceps": 30.0, "sleeve_length": 58.0, "shoulder": 46.0,
          "waist_to_knee": 60.0, "shin": 45.0, "thigh": 56.0, "knee": 38.0, "trouser_length": 104.0, "trouser_inseam": 78.0}  # fmt: skip
