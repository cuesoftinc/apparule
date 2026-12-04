import pytest
from mannequin import make_mannequin

from tryon.draft import draft_dress, draft_kaftan
from tryon.fit import NOT_COVERED, RULES, ZoneRule, fit_report, label_for
from tryon.garment import build_dress, build_kaftan


def by_zone(rep):
    return {z.zone: z for z in rep}


def test_bespoke_dress_reads_the_drafted_ease(dress, woman):
    rep = by_zone(fit_report(dress, woman))
    d = dress.draft
    assert rep["waist"].ease_cm == pytest.approx(d.ease["waist"], abs=1.5)
    assert rep["hip"].ease_cm == pytest.approx(d.ease["hip"], abs=1.5)
    assert {rep[z].label for z in ("waist", "hip")} == {"fits"}
    # the mannequin's arm tubes overlap its bust, so cloth there may grow by up to the girth of 0.4 cm clearance (2.5 cm)
    assert d.ease["bust"] - 1.0 <= rep["bust"].ease_cm <= d.ease["bust"] + 2.6


def test_readout_has_a_row_per_zone_and_a_length(dress, kaftan, trousers, woman, man):
    assert [z.zone for z in fit_report(dress, woman)] == ["bust", "waist", "hip", "length"]
    assert [z.zone for z in fit_report(kaftan, man)] == ["chest", "waist", "hip", "length"]
    assert [z.zone for z in fit_report(trousers, man)] == ["waist", "hip", "thigh", "knee", "length"]


def test_ease_is_garment_girth_minus_body_girth(dress, woman):
    for z in fit_report(dress, woman)[:3]:
        assert z.ease_cm == pytest.approx(z.garment_cm - z.body_cm, abs=0.11)


def test_a_dress_drafted_below_the_body_reads_tight(woman, measures_w):
    tight = {"bust": -4.0, "under_bust": -4.0, "waist": -5.0, "hip": -4.0}
    g = build_dress(draft_dress(measures_w, ease=tight), woman)
    rep = by_zone(fit_report(g, woman))
    assert {rep[z].label for z in ("bust", "waist", "hip")} == {"tight"}
    assert g.min_clearance > 0.15  # faces are pushed to 0.2 cm, vertices to 0.4 cm


def test_a_dress_drafted_very_loose_reads_loose(woman, measures_w):
    g = build_dress(draft_dress(measures_w, ease={"bust": 18.0, "under_bust": 18.0, "waist": 20.0, "hip": 18.0}), woman)
    rep = by_zone(fit_report(g, woman))
    assert {rep[z].label for z in ("bust", "waist", "hip")} == {"loose"}
    assert rep["waist"].ease_cm == pytest.approx(20.0, abs=1.5)


def test_kaftan_tight_and_loose(measures_m):
    man = make_mannequin("male", arm_deg=60.0)  # arms held away, so the wrists are above the hip and out of the hip ring
    tight = build_kaftan(draft_kaftan(measures_m, ease={"chest": 0.0, "waist": 0.0, "hip": 0.0}), man)
    loose = build_kaftan(draft_kaftan(measures_m, ease={"chest": 46.0, "waist": 50.0, "hip": 50.0}), man)
    assert {by_zone(fit_report(tight, man))[z].label for z in ("chest", "waist", "hip")} == {"tight"}
    rep = by_zone(fit_report(loose, man))
    assert {rep[z].label for z in ("waist", "hip")} == {"loose"}
    assert rep["chest"].ease_cm > 30.0  # held back by the arms


def test_length_label_long_and_short(woman, measures_w):
    long = build_dress(draft_dress(dict(measures_w, gown_length=measures_w["gown_length"] + 12.0)), woman)
    short = build_dress(draft_dress(dict(measures_w, gown_length=measures_w["gown_length"] - 12.0)), woman)
    assert by_zone(fit_report(long, woman))["length"].label == "long"
    assert by_zone(fit_report(short, woman))["length"].label == "short"


def test_label_thresholds():
    r = ZoneRule("x", 2.0, 8.0)
    assert [label_for(e, r) for e in (1.9, 2.0, 5.0, 8.0, 8.1)] == ["tight", "fits", "fits", "fits", "loose"]
    assert label_for(5.0, r, shortfall=2.0) == "tight"


def test_every_garment_kind_has_rules():
    assert set(RULES) == {"dress", "kaftan", "trousers"}
    assert all(r.min_ease < r.max_ease for rs in RULES.values() for r in rs)


def test_trouser_thigh_and_knee_read_one_leg(trousers, man, measures_m):
    rep = by_zone(fit_report(trousers, man))
    assert rep["thigh"].body_cm == pytest.approx(measures_m["thigh"], abs=0.2)
    assert rep["knee"].body_cm == pytest.approx(measures_m["knee"], abs=0.2)


def test_clearance_enters_the_label():
    r = ZoneRule("x", 2.0, 8.0)
    assert label_for(5.0, r, clearance=-0.2) == "tight"
    assert label_for(5.0, r, clearance=0.3) == "fits"
    assert label_for(5.0, r, clearance=None) == "fits"


def test_every_zone_reports_a_clearance_above_zero(dress, kaftan, trousers, woman, man):
    for g, body in ((dress, woman), (kaftan, man), (trousers, man)):
        zones = [z for z in fit_report(g, body) if z.zone != "length"]
        assert zones and all(z.clearance_cm is not None and z.clearance_cm > 0.0 for z in zones)


def test_a_zone_the_cloth_does_not_reach_reads_not_covered(man, measures_m):
    short = build_kaftan(draft_kaftan(measures_m, length_cm=50.0), man)
    rep = by_zone(fit_report(short, man))
    assert rep["hip"].label == NOT_COVERED and rep["hip"].garment_cm is None and rep["hip"].ease_cm is None
    assert rep["chest"].label != NOT_COVERED and rep["chest"].garment_cm > 80.0


def test_a_stock_kaftan_cut_for_a_smaller_man_clears_the_skin_and_reads_tight(man, measures_m):
    small = dict(measures_m, chest=measures_m["chest"] - 20.0, waist=measures_m["waist"] - 20.0, hip=measures_m["hip"] - 20.0)
    g = build_kaftan(draft_kaftan(small, ease={"chest": 6.0, "waist": 6.0, "hip": 6.0}), man)
    rep = by_zone(fit_report(g, man))
    assert g.min_clearance > 0.0
    assert {rep[z].label for z in ("chest", "waist", "hip")} == {"tight"}
    assert all(z.clearance_cm > 0.0 for z in rep.values() if z.zone != "length")


def test_the_estimated_hip_is_noted_on_the_hip_row(woman, measures_w):
    est = draft_dress({k: v for k, v in measures_w.items() if k != "hip"})
    g = build_dress(est, woman)
    rep = by_zone(fit_report(g, woman))
    assert "estimated" in rep["hip"].note and rep["bust"].note == "" and rep["waist"].note == ""
