import hashlib
import json
import os
import re
import sys
import types
from pathlib import Path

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


def test_warm_up_scores_one_blank_frame_before_any_request(monkeypatch, caplog):
    model = siglip.create(Settings())
    seen: list[list[np.ndarray]] = []

    def loaded(self, phases=None):
        self._loaded = True
        phases["weights_ms"] = 1

    monkeypatch.setattr(siglip.SiglipClassifier, "_load", loaded)
    monkeypatch.setattr(siglip.SiglipClassifier, "classify", lambda self, frames: seen.append(list(frames)) or [])
    with caplog.at_level("INFO", logger="moderation"):
        model.warm_up()
    assert len(seen) == 1 and len(seen[0]) == 1
    assert seen[0][0].shape == (siglip.WARM_FRAME_PX, siglip.WARM_FRAME_PX, 3) and not seen[0][0].any()
    # The cold start's phases are logged, so the next slow start shows where its time went.
    warm = [r for r in caplog.records if r.getMessage() == "classifier warm"]
    assert len(warm) == 1 and warm[0].weights_ms == 1 and warm[0].warm_inference_ms >= 0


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


def test_an_offline_classifier_switches_the_hub_off_before_any_model_load(monkeypatch):
    hub = types.ModuleType("huggingface_hub.constants")
    hub.HF_HUB_OFFLINE = False
    monkeypatch.setitem(sys.modules, "huggingface_hub.constants", hub)
    monkeypatch.delenv("HF_HUB_OFFLINE", raising=False)
    monkeypatch.delenv("TRANSFORMERS_OFFLINE", raising=False)

    siglip.SiglipClassifier(Settings(model_offline=False))
    assert "HF_HUB_OFFLINE" not in os.environ and hub.HF_HUB_OFFLINE is False

    siglip.SiglipClassifier(Settings(model_offline=True))
    assert os.environ["HF_HUB_OFFLINE"] == "1" and os.environ["TRANSFORMERS_OFFLINE"] == "1" and hub.HF_HUB_OFFLINE is True
    monkeypatch.delenv("HF_HUB_OFFLINE")
    monkeypatch.delenv("TRANSFORMERS_OFFLINE")


def test_the_image_sets_the_hub_offline_after_the_weights_are_fetched():
    text = (Path(__file__).resolve().parents[1] / "Dockerfile").read_text(encoding="utf-8")
    assert text.index("python fetch_weights.py") < text.index("HF_HUB_OFFLINE=1")
    assert "MODEL_OFFLINE=true" in text and "TRANSFORMERS_OFFLINE=1" in text


def test_the_image_takes_torch_only_from_the_cpu_index_at_the_one_pinned_version():
    root = Path(__file__).resolve().parents[1]
    text = (root / "Dockerfile").read_text(encoding="utf-8")
    pins = [line for line in (root / "requirements-model.txt").read_text(encoding="utf-8").splitlines() if line.startswith("torch==")]
    assert len(pins) == 1
    # No second torch version in the image: the version comes from requirements-model.txt alone.
    assert re.search(r"torch==\d", text) is None
    assert "--index-url https://download.pytorch.org/whl/cpu" in text and "torch.version.cuda" in text
    assert text.index("fetch_weights.py /models") < text.index("classifier.siglip bake /models")


def _fake_bake(tmp_path, key: str) -> None:
    np.savez(tmp_path / siglip.PROMPTS_FILE, key=np.array(key), **{name: np.full((len(p), 4), 0.5, np.float32) for name, p in siglip.prompt_sets().items()})


def test_baked_prompts_are_read_only_when_made_for_this_model_prompts_and_torch(tmp_path):
    assert siglip.read_baked(str(tmp_path), "2.16.0+cpu") is None
    _fake_bake(tmp_path, siglip.prompts_key("2.16.0+cpu"))
    baked = siglip.read_baked(str(tmp_path), "2.16.0+cpu")
    assert baked is not None and set(baked) == set(siglip.prompt_sets())
    assert all(baked[name].shape[0] == len(prompts) for name, prompts in siglip.prompt_sets().items())
    # Another torch, or no cache dir: encode at start.
    assert siglip.read_baked(str(tmp_path), "2.17.0+cpu") is None
    assert siglip.read_baked(None, "2.16.0+cpu") is None


def test_changing_any_prompt_invalidates_the_bake(monkeypatch):
    before = siglip.prompts_key("2.16.0+cpu")
    monkeypatch.setattr(siglip, "SAFE_REFERENCE", (*siglip.SAFE_REFERENCE, "a photo of a hat"))
    assert siglip.prompts_key("2.16.0+cpu") != before
