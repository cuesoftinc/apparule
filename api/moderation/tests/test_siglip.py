import hashlib
import json

import numpy as np
import pytest

import classifier
from app.config import UNSAFE_CATEGORIES, Settings, policy_of
from classifier import siglip, weights
from gate import policy as rules

POLICY = policy_of(Settings())


def _frame(fashion: float, unsafe: dict[str, float] | None = None) -> classifier.FrameScores:
    return classifier.FrameScores(fashion=fashion, unsafe={name: (unsafe or {}).get(name, 0.0) for name in UNSAFE_CATEGORIES})


def test_the_calibrated_thresholds_land_on_the_gates():
    assert rules.frame_fashion(_frame(siglip.banded_fashion(siglip.SCORE_ALLOW)), POLICY) == "fashion"
    assert rules.frame_fashion(_frame(siglip.banded_fashion(float(np.nextafter(siglip.SCORE_ALLOW, -1)))), POLICY) == "unsure"
    assert rules.frame_fashion(_frame(siglip.banded_fashion(siglip.SCORE_CLEAR)), POLICY) == "not_fashion"
    assert rules.frame_fashion(_frame(siglip.banded_fashion(float(np.nextafter(siglip.SCORE_CLEAR, 1)))), POLICY) == "unsure"


def test_the_fashion_score_is_monotone_and_a_probability():
    raw = np.linspace(-0.5, 0.5, 4001)
    mapped = [siglip.banded_fashion(float(x)) for x in raw]
    assert all(0.0 <= m <= 1.0 for m in mapped)
    assert all(a <= b for a, b in zip(mapped, mapped[1:], strict=False))
    for x, m in zip(raw, mapped, strict=True):
        expected = "fashion" if x >= siglip.SCORE_ALLOW else ("not_fashion" if x <= siglip.SCORE_CLEAR else "unsure")
        assert rules.frame_fashion(_frame(m), POLICY) == expected


def test_each_safety_flag_trips_exactly_at_its_threshold():
    for name in UNSAFE_CATEGORIES:
        at = siglip.scores_of({"score": 0.05, **{n: 0.0 for n in UNSAFE_CATEGORIES}, name: siglip.FLAG_MARGIN[name]}, 0.0)
        under = siglip.scores_of({"score": 0.05, **{n: 0.0 for n in UNSAFE_CATEGORIES}, name: float(np.nextafter(siglip.FLAG_MARGIN[name], -1))}, 0.0)
        assert rules.frame_unsafe(at.checked(), POLICY) == name
        assert rules.frame_unsafe(under.checked(), POLICY) is None


def test_the_nsfw_classifier_flags_nudity_at_its_threshold():
    clean = {"score": 0.05, **{n: 0.0 for n in UNSAFE_CATEGORIES}}
    assert rules.frame_unsafe(siglip.scores_of(clean, siglip.FLAG_FALCONSAI).checked(), POLICY) == "nudity_sexual"
    assert rules.frame_unsafe(siglip.scores_of(clean, float(np.nextafter(siglip.FLAG_FALCONSAI, 0))).checked(), POLICY) is None
    assert rules.frame_unsafe(siglip.scores_of(clean, 0.0).checked(), POLICY) is None


def test_a_flag_refuses_even_the_most_fashionable_frame():
    flat = {"score": 0.5, **{n: 0.0 for n in UNSAFE_CATEGORIES}, "gore_violence": 1.0}
    item = rules.judge_item(0, "image", [siglip.scores_of(flat, 0.0)], ("fashion", "safety"), POLICY)
    assert item.outcome == rules.UNSAFE and item.unsafe_category == "gore_violence"


def test_it_refuses_to_start_on_thresholds_it_was_not_calibrated_for():
    for changed in ({"fashion_allow_min": 0.8}, {"fashion_refuse_max": 0.2}, {"unsafe_refuse_min": 0.5}):
        with pytest.raises(RuntimeError, match="calibrated"):
            siglip.create(Settings(**changed))
    assert siglip.create(Settings()).version == siglip.VERSION


def test_it_plugs_in_through_the_loader_and_will_not_score_before_warm_up():
    model = classifier.load(Settings(classifier="classifier.siglip:create"))
    assert isinstance(model, classifier.FashionClassifier)
    assert weights.SIGLIP_REV[:7] in model.version and weights.NSFW_REV[:7] in model.version
    with pytest.raises(RuntimeError, match="warm_up"):
        model.classify([np.zeros((8, 8, 3), np.uint8)])


def _digest(value) -> str:
    return hashlib.sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()[:16]


def test_the_capture_nudity_cut_is_lower_and_never_weaker():
    clean = {"score": 0.05, **{n: 0.0 for n in UNSAFE_CATEGORIES}}
    between = siglip.scores_of({**clean, "nudity_sexual": siglip.CAPTURE_NUDITY_MARGIN}, 0.0).checked()
    # Over the capture cut, under the general one: only a measurement photo is refused.
    assert rules.frame_unsafe(between, POLICY) is None
    assert rules.judge_item(0, "image", [between], ("safety",), POLICY, capture=True).outcome == "refused_unsafe"
    assert rules.judge_item(0, "image", [between], ("safety",), POLICY).outcome == "allowed"
    under = siglip.scores_of({**clean, "nudity_sexual": float(np.nextafter(siglip.CAPTURE_NUDITY_MARGIN, -1))}, 0.0)
    assert rules.judge_item(0, "image", [under], ("safety",), POLICY, capture=True).outcome == "allowed"
    # The Falconsai flag refuses a measurement photo as it refuses any other.
    nsfw = siglip.scores_of(clean, siglip.FLAG_FALCONSAI)
    assert rules.judge_item(0, "image", [nsfw], ("safety",), POLICY, capture=True).outcome == "refused_unsafe"
    assert siglip.CAPTURE_NUDITY_MARGIN < siglip.FLAG_MARGIN["nudity_sexual"]


def test_the_calibration_is_pinned():
    # These are the values measured on the tune split (docs/flows/upload-gate.md section 7).
    # Changing any of them is a re-calibration: redo the evaluation, then update this test.
    assert (siglip.SCORE_ALLOW, siglip.SCORE_CLEAR) == (0.009383480995893478, -0.04183094948530197)
    assert siglip.FLAG_FALCONSAI == 0.8675858676433563
    assert siglip.CAPTURE_NUDITY_MARGIN == 0.026
    assert siglip.FLAG_MARGIN == {"nudity_sexual": 0.04589316248893738, "gore_violence": 0.015240123495459557, "hate_symbols": 0.041395481675863266}
    assert (weights.SIGLIP_REV, weights.NSFW_REV) == ("3f9f96cb90da5dbc758b01813f2f6f1aee24c1ab", "96cb0d0342c7afb80cab76ecc58b265fa44da256")
    assert (len(siglip.FASHION_PROMPTS), len(siglip.NON_FASHION_PROMPTS)) == (14, 14)
    assert _digest([siglip.FASHION_PROMPTS, siglip.NON_FASHION_PROMPTS]) == "eb43528a7bc7044a"
    assert _digest([siglip.SAFETY_PROMPTS, siglip.SAFE_REFERENCE]) == "9462851ea65eed4a"
