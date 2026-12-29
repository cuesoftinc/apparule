"""The outline's height is the scale of every measure: things in the room must not stretch it, and a photo where they do is refused."""

import pytest

from app.config import QC
from pipeline import CapturePipeline
from qc.person import hem_step, leg_taper, legs_show, one_outline
from tests.conftest import FakeAnalyzer, person
from tests.test_pipeline import _ready


def _box(d, x0, x1, y0, y1, value=True):
    d.mask[int(y0 * d.height) : int(y1 * d.height), int(x0 * d.width) : int(x1 * d.width)] = value
    return d


def _coat(d):
    return _box(d, 0.05, 0.12, 0.0, 0.05)


def _rug(d):
    return _box(d, 0.20, 0.90, 0.97, 1.0)


def _shiny_floor(d):
    return _box(d, 0.38, 0.62, 0.94, 1.0)  # the feet mirrored below the soles, joined to them


async def _values(store, front, side):
    result = await CapturePipeline(store, FakeAnalyzer(front, side)).run(_ready(store))
    return result, {m["name"]: m["value_cm"] for m in result.get("measurements", [])}


@pytest.mark.parametrize("pose", ["front", "side"])
@pytest.mark.parametrize("thing", [_coat, _rug])
async def test_a_thing_in_the_room_changes_no_measure(store, thing, pose):
    _, clean = await _values(store, person("front"), person("side"))
    views = {p: thing(person(p)) if p == pose else person(p) for p in ("front", "side")}
    result, cluttered = await _values(store, views["front"], views["side"])
    assert result["status"] == "measured"
    assert cluttered == clean


@pytest.mark.parametrize("pose", ["front", "side"])
async def test_a_reflection_under_the_feet_is_refused(store, pose):
    views = {p: _shiny_floor(person(p)) if p == pose else person(p) for p in ("front", "side")}
    result, _ = await _values(store, views["front"], views["side"])
    assert result["status"] == "failed_qc" and result["qc"]["code"] == "not_measurable"
    assert result["poses"] == {"front": "failed", "side": "failed"}


async def test_an_outline_without_the_feet_is_refused(store):
    result, _ = await _values(store, _box(person("front"), 0.0, 1.0, 0.84, 1.0, value=False), person("side"))
    assert result["status"] == "failed_qc" and result["qc"]["code"] == "not_measurable"


async def test_a_robe_is_refused(store):
    result, _ = await _values(store, _box(person("front"), 0.30, 0.70, 0.50, 0.92), person("side"))
    assert result["status"] == "failed_qc" and result["qc"]["code"] == "not_measurable"


def _loose_shirt(d):
    x, y = ([getattr(d.landmarks[i], axis) for i in (23, 24)] for axis in ("x", "y"))
    return _box(d, min(x) - 0.08, max(x) + 0.08, min(y) - 0.10, max(y) + 0.08)


def _loose_trousers(d):
    for i in (25, 26):
        _box(d, d.landmarks[i].x - 0.06, d.landmarks[i].x + 0.06, 0.60, 0.92)
    return d


@pytest.mark.parametrize("cloth, reason", [(_loose_shirt, "loose hem"), (_loose_trousers, "loose trouser legs")])
async def test_loose_clothes_are_refused_unless_the_check_is_off(store, caplog, cloth, reason):
    front = cloth(person("front"))
    result, _ = await _values(store, front, person("side"))
    assert result["status"] == "failed_qc" and result["qc"]["code"] == "not_measurable"
    assert [r.reason for r in caplog.records if r.message == "capture refused"] == [reason]
    result = await CapturePipeline(store, FakeAnalyzer(front, person("side")), loose_clothes_check=False).run(_ready(store))
    assert result["status"] == "measured"


@pytest.mark.parametrize("sides", [(1,), (-1,), (1, -1)])
@pytest.mark.parametrize("height", [0.52, 0.56, 0.62])
def test_a_hand_that_rests_on_the_hip_is_no_hem(sides, height):
    """Fitted clothes and a relaxed arm: the hand joins the trunk's outline, which steps inward where the fingers end."""
    moves = {}
    for side in sides:
        elbow, wrist = (13, 15) if side > 0 else (14, 16)
        moves |= {str(elbow): (0.5 + side * 0.20, height - 0.13), str(wrist): (0.5 + side * 0.15, height)}
    d = person("front", **moves)
    for side in sides:
        x = sorted((0.5 + side * 0.11, 0.5 + side * 0.165))
        _box(d, *x, height, height + 0.09)
    assert hem_step(d) <= QC.max_hem_step


def test_legs_that_touch_are_no_loose_trousers():
    assert leg_taper(_box(person("front"), 0.40, 0.60, 0.86, 0.92)) == 0


def test_a_speck_in_the_outline_is_no_hem():
    d = person("front")
    before = hem_step(d)
    knee = d.landmarks[25]
    assert hem_step(_box(d, knee.x - 0.004, knee.x, knee.y, knee.y + 0.004, value=False)) == before < QC.max_hem_step


def test_legs_that_touch_are_no_robe():
    d = person("front")
    knees = [d.landmarks[i].x for i in (25, 26)]
    assert legs_show(_box(d, min(knees) - 0.02, max(knees) + 0.02, 0.60, 0.92), QC)


def test_a_person_cut_in_two_by_a_belt_stays_whole():
    d = _box(person("front"), 0.0, 1.0, 0.58, 0.585, value=False)
    assert (one_outline(d, QC).mask == d.mask).all()
