import pytest

from app.config import CALIBRATION, QC
from estimators import build_pipeline
from kafka import topics
from measurement.estimate import Estimator, View
from measurement.tailor import TailorEstimator
from pipeline import TailorPipeline
from tests.conftest import FakeAnalyzer, body, person
from tests.test_estimate import TEMPLATES
from tests.test_pipeline import _ready

PEOPLE = [f"{template}-{build}" for template in TEMPLATES for build in ("usual", "large", "short")]
# What a tailor lets each measure be off, in cm (nobody may be further out than twice that). The measures not named here do not meet it yet.
TAILOR_CM = {"shoulder": 1.0, "thigh": 1.5, "knee": 1.5, "shin": 1.3, "sleeve_length": 1.3, "trouser_inseam": 1.3, "hip": 1.9, "gown_length": 1.9}


def _estimator(who: str, kind=TailorEstimator):
    front, side, height, _ = body(who)
    return kind(View(front, 150.0), View(side, 150.0), height, CALIBRATION, QC, template=who.split("-")[0])


@pytest.mark.parametrize("who", PEOPLE)
def test_a_body_no_fit_has_seen_reads_as_the_tailors_tape_does(who):
    tape = body(who)[3]
    est = _estimator(who)
    out = {name: round(est.estimate(name).value_cm - cm, 1) for name, cm in tape.items() if name in TAILOR_CM}
    assert len(out) >= 5
    assert not {name: off for name, off in out.items() if abs(off) > 2 * TAILOR_CM[name]}
    # The formulas it replaces read the shoulder far short on every one of them.
    assert _estimator(who, Estimator).estimate("shoulder").value_cm < tape["shoulder"] - 5


@pytest.mark.parametrize("template", list(TEMPLATES))
def test_every_measure_of_a_template_is_answered(template):
    est = _estimator(f"{template}-usual")
    values = {name: est.estimate(name) for name in TEMPLATES[template]}
    assert not [name for name, value in values.items() if value is None or value.value_cm <= 0]


async def test_a_capture_is_filed_under_the_corrected_method(store, contract):
    pipeline = build_pipeline("mediapipe_2d_v3", store, FakeAnalyzer(*body("women-usual")[:2]))
    assert isinstance(pipeline, TailorPipeline)
    result = await pipeline.run(_ready(store))
    contract.validate_data(topics.CAPTURE_MEASURED, result)
    assert result["status"] == "measured" and result["method"] == "mediapipe_2d_v3"


async def test_an_outline_like_no_body_is_read_as_before_and_filed_so(store):
    result = await TailorPipeline(store, FakeAnalyzer(person("front"), person("side"))).run(_ready(store))
    assert result["status"] == "measured" and result["method"] == "mediapipe_2d_v2"


async def test_a_reading_that_crashes_costs_no_photo(store, monkeypatch, caplog):
    def crash(*_):
        raise IndexError("index 91.4 is out of bounds")

    monkeypatch.setattr("measurement.outline.readings", crash)
    result = await TailorPipeline(store, FakeAnalyzer(*body("women-usual")[:2])).run(_ready(store))
    assert result["status"] == "measured" and result["method"] == "mediapipe_2d_v2"
    assert "91.4" not in caplog.text
