"""anny_fit_v1 without torch or anny: the features, the MLP, the model loader, its refusals, the estimator behind the pipeline and the name registry.

The trained weights are not in the repository, so the pipeline tests run a stub network that returns fixed values; the real model is
scored by `make benchmark` (docs/capture-qc.md) and the body and the refinement by tests_anny/.
"""

import json

import numpy as np
import pytest

from anny_fit import METHOD
from anny_fit import features as F
from anny_fit.dataset import FITTED
from anny_fit.estimate import LOW_CONFIDENCE, AnnyFit, ModelMissing, capture_agreement, reliability
from anny_fit.pipeline import AnnyFitPipeline, sex_of
from anny_fit.regress import MLPEnsemble
from benchmark.fields import ALL_NAMES, MEN, TEMPLATES, WOMEN
from estimators import METHODS, build_pipeline
from pipeline import CapturePipeline
from pose.detector import Detection
from tests.conftest import FakeAnalyzer, example, person
from tests.test_pipeline import _ready

OUTPUTS = [*ALL_NAMES, *FITTED]
STUB_VALUE = {n: 40.0 + i for i, n in enumerate(ALL_NAMES)}


def stub_model(folder, source=None, spread=0.0, limits=True) -> AnnyFit:
    """A trained-model folder whose network ignores its input and returns STUB_VALUE (and mid-range shape parameters); its two members
    differ by `spread` cm on every measure."""
    inputs = F.FEATURE_DIM + 1
    y_mean = np.array([*(STUB_VALUE[n] for n in ALL_NAMES), 0.95, 0.5, 0.5, 1.0, 0.5, 0.5, 0.5, 0.33, 0.33])
    members = [[(np.zeros((inputs, len(OUTPUTS))), np.full(len(OUTPUTS), sign * spread))] for sign in (-1, 1)]
    net = MLPEnsemble(np.zeros(inputs), np.ones(inputs), y_mean, np.ones(len(OUTPUTS)), members)
    net.save(folder / "net.npz")
    meta = {"outputs": OUTPUTS, "source": source or {}, **({"confidence_floor": 0.5, "residual_ceiling": 3.0} if limits else {})}
    (folder / "meta.json").write_text(json.dumps(meta), encoding="utf-8")
    return AnnyFit(folder)


@pytest.fixture
def fit(tmp_path) -> AnnyFit:
    return stub_model(tmp_path)


def raw_of(front: Detection | None = None, side: Detection | None = None) -> np.ndarray:
    return F.raw_features(front or person("front"), side or person("side"))


# -- features -----------------------------------------------------------------


def test_the_feature_vector_has_the_documented_size():
    raw = raw_of()
    assert raw.shape == (2 * F.VIEW_DIM,)
    assert np.isfinite(raw).all()
    assert F.to_cm(raw, 170.0).shape == (F.FEATURE_DIM,)
    assert F.N_ROWS == F.N_ABSOLUTE + 6 + 26 + 14 + 8


def test_features_do_not_depend_on_the_photos_size():
    a = person("front")
    b = Detection(a.width * 2, a.height * 2, a.people, a.landmarks, np.kron(a.mask, np.ones((2, 2), dtype=bool)))
    assert np.allclose(F.view_features(a.landmarks, a.mask, a.width, a.height).values, F.view_features(b.landmarks, b.mask, b.width, b.height).values, atol=0.01)


def test_a_wider_body_reads_wider_in_the_run_features():
    narrow, wide = person("front"), person("front")
    wide.mask[int(0.30 * wide.height) : int(0.45 * wide.height), int(0.30 * wide.width) : int(0.70 * wide.width)] = True
    base = 2 * F.N_LANDMARKS

    def central_widths(d: Detection) -> np.ndarray:
        values = F.view_features(d.landmarks, d.mask, d.width, d.height).values
        edges = values[base : base + F.N_ROWS * F.EDGES_PER_ROW].reshape(F.N_ROWS, F.EDGES_PER_ROW)
        return edges[:, 3] - edges[:, 2]  # the central run's end minus its start, per row

    assert central_widths(wide).sum() > central_widths(narrow).sum() + 0.2
    assert (central_widths(wide) >= central_widths(narrow) - 1e-9).all()


def test_the_height_scales_every_length_but_not_the_fractions():
    raw = raw_of()
    a, b = F.to_cm(raw, 150.0), F.to_cm(raw, 180.0)
    n = F.VIEW_DIM - F.N_SCALARS
    assert np.allclose(b[:n] / 180.0, a[:n] / 150.0)
    assert np.allclose(a[n : F.VIEW_DIM], b[n : F.VIEW_DIM])
    assert (a[-1], b[-1]) == (150.0, 180.0)


def test_an_empty_mask_is_refused():
    d = person("front")
    with pytest.raises(ValueError, match="mask is empty"):
        F.view_features(d.landmarks, np.zeros_like(d.mask), d.width, d.height)


# -- the network ----------------------------------------------------------------


def test_the_mlp_applies_its_weights_and_survives_a_save(tmp_path):
    rng = np.random.default_rng(1)
    w1, b1, w2, b2 = rng.normal(size=(3, 5)), rng.normal(size=5), rng.normal(size=(5, 2)), rng.normal(size=2)
    net = MLPEnsemble(np.array([1.0, 2.0, 3.0]), np.array([2.0, 2.0, 2.0]), np.array([10.0, 20.0]), np.array([3.0, 4.0]), [[(w1, b1), (w2, b2)]])
    x = np.array([[0.5, 1.5, 2.5], [1.0, 2.0, 3.0]])
    gelu = lambda v: 0.5 * v * (1 + np.tanh(0.7978845608 * (v + 0.044715 * v**3)))  # noqa: E731
    expect = (gelu((x - [1, 2, 3]) / 2 @ w1 + b1) @ w2 + b2) * [3, 4] + [10, 20]
    assert np.allclose(net.predict(x), expect)
    net.save(tmp_path / "n.npz")
    assert np.allclose(MLPEnsemble.load(tmp_path / "n.npz").predict(x), expect)
    assert net.predict_members(x[0]).shape == (1, 2)


# -- the fit --------------------------------------------------------------------


def test_a_missing_model_is_named_not_guessed(tmp_path):
    with pytest.raises(ModelMissing, match="no trained model"):
        AnnyFit(tmp_path)


def test_the_model_folder_comes_from_the_environment(tmp_path, monkeypatch):
    stub_model(tmp_path)
    monkeypatch.setenv("ANNY_FIT_MODELS", str(tmp_path))
    assert AnnyFit().dir == tmp_path


@pytest.mark.parametrize("sex, template", [("women", WOMEN), ("men", MEN)])
def test_the_fit_answers_the_sexs_template_with_confidences(fit, sex, template):
    r = fit.fit(raw_of(), 170.0, sex)
    assert tuple(r.measures) == template and r.refused is None
    assert r.measures == {n: STUB_VALUE[n] for n in template}
    assert set(r.source.values()) == {"direct"} and r.mesh is None
    assert all(c == 1.0 for c in r.confidence.values())  # the stub members agree exactly


def test_a_route_that_has_no_body_falls_back_to_the_direct_value(tmp_path):
    fit = stub_model(tmp_path, source={n: "mesh" for n in ALL_NAMES})
    r = fit.fit(raw_of(), 170.0, "women")
    assert set(r.source.values()) == {"direct"}


def test_a_capture_the_members_disagree_on_is_refused_with_no_measures(tmp_path):
    fit = stub_model(tmp_path, spread=20.0)
    r = fit.fit(raw_of(), 170.0, "women")
    assert r.refused == LOW_CONFIDENCE and r.measures == {} and r.agreement < 0.5
    assert stub_model(tmp_path, spread=0.2).fit(raw_of(), 170.0, "women").refused is None


def test_a_model_without_its_refusal_limits_is_not_loaded(tmp_path):
    with pytest.raises(ModelMissing, match="confidence_floor"):
        stub_model(tmp_path, limits=False)


def test_agreement_is_the_median_reliability_over_the_templates_measures():
    names = ("waist", "hip", "thigh")
    assert capture_agreement({n: 0.0 for n in names}, names) == 1.0
    one_bad = {"waist": 0.0, "hip": 0.0, "thigh": 50.0}
    assert capture_agreement(one_bad, names) == 1.0  # one measure the members disagree on does not refuse the capture
    assert capture_agreement({n: 6.0 for n in names}, names) < 0.5


def test_reliability_falls_as_the_members_or_the_routes_disagree():
    assert reliability(0.0, 0.0, "waist") == 1.0
    assert reliability(1.0, 0.0, "waist") > reliability(3.0, 0.0, "waist") > reliability(3.0, 4.0, "waist") > 0.0


# -- behind the pipeline ----------------------------------------------------------


def test_the_registry_names_both_estimators_and_refuses_others(fit):
    assert METHODS == ("mediapipe_2d_v2", METHOD) == ("mediapipe_2d_v2", "anny_fit_v1")
    assert type(build_pipeline("mediapipe_2d_v2", None, None)) is CapturePipeline
    assert isinstance(build_pipeline(METHOD, None, None, fit=fit, mesh=False), AnnyFitPipeline)
    with pytest.raises(ValueError, match="unknown estimator"):
        build_pipeline("smpl_v1")


def test_the_production_pipeline_is_unchanged_by_the_hook():
    assert CapturePipeline.method == "mediapipe_2d_v2"


async def test_the_learned_pipeline_measures_the_template_through_the_same_qc(store, fit):
    msg = _ready(store)
    pipe = AnnyFitPipeline(store, FakeAnalyzer(person("front"), person("side")), fit=fit, mesh=False)
    result = await pipe.run(msg)
    assert result["status"] == "measured" and result["method"] == METHOD
    assert result["poses"] == {"front": "accepted", "side": "accepted"}
    assert [m["name"] for m in result["measurements"]] == [m["name"] for m in msg["measures"]]
    assert {m["name"]: m["value_cm"] for m in result["measurements"]} == {n: round(STUB_VALUE[n], 1) for n in WOMEN}
    assert all(0.0 <= m["confidence"] <= 1.0 for m in result["measurements"])
    assert pipe.last_fit is not None and pipe.last_fit.sex == "women"


async def test_the_pipeline_fails_a_refused_capture_closed_with_the_retake_code(store, tmp_path):
    pipe = AnnyFitPipeline(store, FakeAnalyzer(person("front"), person("side")), fit=stub_model(tmp_path, spread=20.0), mesh=False)
    result = await pipe.run(_ready(store))
    assert result["status"] == "failed_qc" and result["qc"] == {"code": "no_body", "pose": "front"}
    assert "measurements" not in result and pipe.last_fit.refused == LOW_CONFIDENCE


async def test_the_learned_pipeline_keeps_the_front_pose_when_the_side_fails_qc(store, fit):
    pipe = AnnyFitPipeline(store, FakeAnalyzer(person("front"), person("front")), fit=fit, mesh=False)
    result = await pipe.run(_ready(store))
    assert result["status"] == "failed_qc" and result["poses"] == {"front": "accepted", "side": "failed"}


def test_the_sex_is_the_templates_or_read_from_the_measures():
    assert sex_of({"template": "men", "measures": []}) == "men"
    assert sex_of({"measures": [{"name": "chest"}, {"name": "waist"}]}) == "men"
    assert sex_of({"measures": [{"name": "bust"}, {"name": "waist"}]}) == "women"
    assert example("capture.ready")["data"]["template"] in TEMPLATES
