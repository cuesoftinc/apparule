"""anny_fit_v1 without torch or anny: the features, the MLP, the model loader, its refusals, the estimator behind the pipeline and the name registry.

The trained weights are not in the repository, so the pipeline tests run a stub network that returns fixed values; the real model is
scored by `make benchmark` (docs/capture-qc.md) and the body and the refinement by tests_anny/.
"""

import json
import sys
import types
from dataclasses import replace

import numpy as np
import pytest

from anny_fit import METHOD
from anny_fit import features as F
from anny_fit.dataset import FITTED
from anny_fit.envelope import ARM_CEILING_DEG, ARMS_OUT_OF_RANGE, UNFAMILIAR_VIEW, Envelope, arm_angles, view_of
from anny_fit.estimate import LOW_CONFIDENCE, AnnyFit, ModelMissing, capture_agreement, gated, reliability
from anny_fit.pipeline import NO_SILHOUETTE, NOT_MEASURABLE, AnnyFitPipeline, sex_of
from anny_fit.regress import MLPEnsemble
from benchmark.body_truth import TRUTH_DEFINITIONS
from benchmark.fields import ALL_NAMES, MEN, TEMPLATES, WOMEN
from estimators import METHODS, build_pipeline
from measurement.estimate import View
from pipeline import CapturePipeline, Refusal
from pose.detector import Detection
from tests.conftest import FakeAnalyzer, H, W, example, person
from tests.test_pipeline import _ready

OUTPUTS = [*ALL_NAMES, *FITTED]
STUB_VALUE = {n: 40.0 + i for i, n in enumerate(ALL_NAMES)}


def stub_envelope(arm_deg=None) -> Envelope:
    """An envelope fitted on 60 jittered copies of the example capture, whose arms are inside `arm_deg` (default 0 to 90 degrees)."""
    base = np.tile(raw_of(), (60, 1)) + np.random.default_rng(0).normal(0.0, 0.003, (60, 2 * F.VIEW_DIM))
    envelope = Envelope.fit(base[:40], base[40:])
    envelope.limits["arm_deg"] = list(arm_deg or (0.0, 90.0))
    return envelope


def stub_model(
    folder,
    source=None,
    spread=0.0,
    limits=True,
    envelope=True,
    arm_deg=None,
    truth_pose="down",
    gate=None,
    definitions=TRUTH_DEFINITIONS,
    weight_input=True,
    weight_slope=0.0,
) -> AnnyFit:
    """A trained-model folder whose network ignores its input and returns STUB_VALUE (and mid-range shape parameters); its two members
    differ by `spread` cm on every measure. Its envelope accepts the example capture."""
    inputs = F.MODEL_INPUT_DIM if weight_input else F.MODEL_INPUT_DIM - F.N_WEIGHT_INPUTS
    y_mean = np.array([*(STUB_VALUE[n] for n in ALL_NAMES), 0.95, 0.5, 0.5, 1.0, 0.5, 0.5, 0.5, 0.33, 0.33])
    w = np.zeros((inputs, len(OUTPUTS)))
    if weight_input:
        w[inputs - F.N_WEIGHT_INPUTS, 0] = weight_slope  # the first measure rises this much per kg typed
    members = [[(w, np.full(len(OUTPUTS), sign * spread))] for sign in (-1, 1)]
    net = MLPEnsemble(np.zeros(inputs), np.ones(inputs), y_mean, np.ones(len(OUTPUTS)), members)
    net.save(folder / "net.npz")
    env = stub_envelope(arm_deg)
    if envelope:
        env.save(folder / "envelope.npz")
    meta = {
        "outputs": OUTPUTS,
        "source": source or {},
        **({"weight_input": True} if weight_input else {}),
        "truth_pose": truth_pose,
        "truth_definitions": definitions,
        **({"confidence_floor": 0.5, "residual_ceiling": 3.0, "envelope": env.limits} if limits else {}),
        **({"weight_gate": gate} if gate else {}),
    }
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


def test_a_model_trained_on_truth_taped_in_the_photo_pose_is_not_loaded(tmp_path):
    """Its direct sleeve and chest mean the raised arm while the tape reads the hanging one: the two routes would disagree by definition."""
    with pytest.raises(ModelMissing, match="arms down"):
        stub_model(tmp_path, truth_pose="front")
    with pytest.raises(ModelMissing, match="arms down"):
        stub_model(tmp_path, truth_pose=None)


def test_a_model_trained_on_an_earlier_definition_of_the_truth_is_not_loaded(tmp_path):
    """Its direct thigh is the girth 5 cm under the crotch and its sleeve the chord, while the tape reads the furrow and the outseam."""
    with pytest.raises(ModelMissing, match="earlier definition"):
        stub_model(tmp_path, definitions=None)
    with pytest.raises(ModelMissing, match="retrain"):
        stub_model(tmp_path, definitions="2026-12-07: arms hanging")


def gate_for(name: str, release: bool = True, sd: float = 2.0) -> dict:
    """A weight gate whose guess for `name` is 100 cm at 170 cm and 70 kg, rising 1 cm a kilo."""
    return {"sigmas": 3.0, "rules": {"women": {name: {"beta": [100.0, 0.0, 10.0], "sd": sd, "release": release}}}}


def test_without_a_typed_weight_the_gate_changes_nothing(tmp_path):
    plain = stub_model(tmp_path).fit(raw_of(), 170.0, "women").measures
    gated = stub_model(tmp_path, gate=gate_for("hip")).fit(raw_of(), 170.0, "women")
    assert gated.measures == plain and gated.withheld == []


def test_a_typed_weight_never_changes_a_released_measure(tmp_path):
    plain = stub_model(tmp_path).fit(raw_of(), 170.0, "women").measures
    r = stub_model(tmp_path, gate=gate_for("hip", sd=50.0)).fit(raw_of(), 170.0, "women", weight_kg=72.0)  # the guess is 102 cm
    assert r.measures == plain and r.withheld == []
    assert set(r.measures) == set(TEMPLATES["women"]) and set(r.confidence) == set(r.measures)


def test_a_measure_the_gate_does_not_release_or_an_implausible_reading_is_withheld(tmp_path):
    r = stub_model(tmp_path, gate=gate_for("hip", release=False)).fit(raw_of(), 170.0, "women", weight_kg=70.0)
    assert "hip" not in r.measures and r.withheld == ["hip"] and "hip" not in r.confidence
    far = 100.0 + 3.0 * 2.0 + 0.5  # the reading lies 3.25 spreads from the guess
    near = 100.0 + 3.0 * 2.0 - 0.5
    for value, kept in ((far, False), (near, True)):
        m, w = gated({"hip": value}, "women", 170.0, 70.0, gate_for("hip"))
        assert ("hip" in m) is kept and (w == []) is kept
        assert m.get("hip", value) == value


def test_a_model_without_its_envelope_is_not_loaded(tmp_path):
    with pytest.raises(ModelMissing, match="envelope.npz"):
        stub_model(tmp_path, envelope=False)


def test_arm_angles_are_read_from_the_shoulder_and_wrist_landmarks():
    front = view_of(raw_of(), 0)
    left, right = arm_angles(front)[0]
    # the example capture's wrists hang 0.09 of the width to the side of the shoulders and 0.28 of the height down
    assert left == pytest.approx(np.degrees(np.arctan2(0.09 * W, 0.28 * H)), abs=0.5) and right == pytest.approx(left, abs=0.5)
    out = view_of(raw_of(front=person("front", **{"15": (0.80, 0.25), "16": (0.20, 0.25)})), 0)
    assert arm_angles(out)[0] == pytest.approx([90.0, 90.0], abs=0.5)  # a T pose is 90 degrees whatever the camera


def test_the_envelope_answers_the_same_after_a_save_and_a_load(tmp_path):
    rng = np.random.default_rng(3)
    base = raw_of() + rng.normal(0.0, 0.003, (200, 2 * F.VIEW_DIM))
    env = Envelope.fit(base[:150], base[150:], arm_raw=base)
    assert env.limits["novelty_percentile"] == 99.9 and set(env.limits) >= {"front", "side", "arm_deg", "arm_percentiles"}
    env.save(tmp_path / "e.npz")
    again = Envelope.load(tmp_path / "e.npz", env.limits)
    far = raw_of() + 0.3
    assert again.check(far) == env.check(far) is not None
    assert [again.check(row) for row in base] == [env.check(row) for row in base]


def test_arms_outside_the_trained_angles_are_refused_whatever_the_other_view_shows(tmp_path):
    t_pose = raw_of(front=person("front", **{"15": (0.80, 0.25), "16": (0.20, 0.25)}))
    fit = stub_model(tmp_path, arm_deg=(5.0, 40.0))
    assert fit.fit(raw_of(), 170.0, "women").refused is None  # the example's arms hang near 11 degrees
    assert fit.fit(t_pose, 170.0, "women").refused == ARMS_OUT_OF_RANGE
    assert stub_model(tmp_path, arm_deg=(15.0, 40.0)).fit(raw_of(), 170.0, "women").refused == ARMS_OUT_OF_RANGE  # too close to the body


def arms_at(degrees: float) -> np.ndarray:
    """The example capture with both arms raised to `degrees` from the downward vertical (shoulders at 0.11 of the width from the centre)."""
    drop = 0.04 * H  # pixels the wrist hangs below the shoulder
    reach = (drop * np.tan(np.radians(degrees)) if degrees < 89 else 0.0) / W
    return raw_of(front=person("front", **{"15": (0.61 + reach, 0.25 + 0.04), "16": (0.39 - reach, 0.25 + 0.04)}))


def test_no_model_folder_measures_arms_above_the_ceiling(tmp_path):
    fit = stub_model(tmp_path, arm_deg=(0.0, 90.0))  # a folder fitted with a limit above the ceiling still stops at it
    for view in ("front", "side"):
        fit.envelope.limits[view] = {"distance": float("inf"), "residual": float("inf")}  # only the arms are judged here
    for degrees in (60.0, 75.0):
        assert arm_angles(view_of(arms_at(degrees), 0))[0] == pytest.approx([degrees, degrees], abs=0.5)
        assert fit.fit(arms_at(degrees), 170.0, "women").refused is None
    for degrees in (82.0, 85.6, 87.0):
        assert fit.fit(arms_at(degrees), 170.0, "women").refused == ARMS_OUT_OF_RANGE
    assert fit.envelope.limits["arm_deg"] == [0.0, ARM_CEILING_DEG] and ARM_CEILING_DEG - 73.5 > 6


def test_a_view_unlike_the_training_views_is_refused_by_that_view_alone(fit):
    assert fit.fit(raw_of(), 170.0, "women").refused is None
    for view in (0, 1):
        raw = raw_of()
        raw[view * F.VIEW_DIM + 70 : view * F.VIEW_DIM + 200] += 0.4  # edges far from every training capture; the arms and the other view are untouched
        assert fit.fit(raw, 170.0, "women").refused == UNFAMILIAR_VIEW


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


def test_warm_loads_the_body_before_the_first_capture_and_the_production_pipeline_needs_none(fit):
    touched = []

    class Probe(AnnyFit):
        def warm(self):
            touched.append("warm")

    AnnyFitPipeline(None, None, fit=Probe(fit.dir)).warm()
    assert touched == ["warm"]
    assert CapturePipeline(None, None).warm() is None


@pytest.mark.parametrize("threads, set_to", [(0, []), (1, [1]), (2, [2])])
def test_warm_runs_torch_on_the_threads_it_is_given_before_it_loads_the_body(fit, monkeypatch, threads, set_to):
    order = []
    monkeypatch.setitem(sys.modules, "torch", types.SimpleNamespace(set_num_threads=lambda n: order.append(n)))

    class Probe(AnnyFit):
        def warm(self):
            order.append("warm")

    build_pipeline(METHOD, None, None, threads=threads, fit=Probe(fit.dir)).warm()
    assert order == [*set_to, "warm"]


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


async def test_a_typed_weight_on_the_capture_reaches_the_gate_and_a_withheld_measure_is_left_out(store, tmp_path):
    fit = stub_model(tmp_path, gate=gate_for("hip", release=False))
    plain = await AnnyFitPipeline(store, FakeAnalyzer(person("front"), person("side")), fit=fit, mesh=False).run(_ready(store))
    assert "hip" in {m["name"] for m in plain["measurements"]}
    pipe = AnnyFitPipeline(store, FakeAnalyzer(person("front"), person("side")), fit=fit, mesh=False)
    weighed = await pipe.run(_ready(store) | {"weight_kg": 64.0})
    assert weighed["status"] == "measured" and "hip" not in {m["name"] for m in weighed["measurements"]}
    assert pipe.last_fit.withheld == ["hip"]


async def test_the_pipeline_fails_a_refused_capture_closed_with_the_retake_code(store, tmp_path):
    pipe = AnnyFitPipeline(store, FakeAnalyzer(person("front"), person("side")), fit=stub_model(tmp_path, spread=20.0), mesh=False)
    result = await pipe.run(_ready(store))
    assert result["status"] == "failed_qc" and result["qc"] == {"code": NOT_MEASURABLE, "pose": "front"} == {"code": "not_measurable", "pose": "front"}
    assert result["poses"] == {"front": "failed", "side": "failed"}  # either photo can be retaken
    assert "measurements" not in result and pipe.last_fit.refused == LOW_CONFIDENCE == pipe.last_refusal


async def test_a_pose_with_no_silhouette_is_stopped_by_qc_as_no_body(store, fit):
    """Landmarks and no body outline behind them: not a person (qc/person.py), so the user is told no body was found, not partial_body or not_measurable."""
    nobody = replace(person("front"), mask=np.zeros((H, W), dtype=bool))
    for views, pose in (((nobody, person("side")), "front"), ((person("front"), replace(person("side"), mask=None)), "side")):
        pipe = AnnyFitPipeline(store, FakeAnalyzer(*views), fit=fit, mesh=False)
        result = await pipe.run(_ready(store))
        assert result["status"] == "failed_qc" and result["qc"] == {"code": "no_body", "pose": pose}
        assert pipe.last_fit is None and "measurements" not in result


def test_the_estimator_still_refuses_a_silhouette_less_view_that_reaches_it(store, fit):
    """The guard behind QC: a caller that builds views itself, without the person rule, gets a refusal and never an error."""
    for views in (
        {"front": View(replace(person("front"), mask=np.zeros((H, W), dtype=bool)), 200.0), "side": View(person("side"), 200.0)},
        {"front": View(person("front"), 200.0), "side": View(replace(person("side"), mask=None), 200.0)},
    ):
        pipe = AnnyFitPipeline(store, FakeAnalyzer(), fit=fit, mesh=False)
        with pytest.raises(Refusal) as refusal:
            pipe._estimator(views, _ready(store))
        assert (refusal.value.code, refusal.value.pose) == (NOT_MEASURABLE, "both")
        assert pipe.last_refusal == NO_SILHOUETTE and pipe.last_fit is None


async def test_a_photo_with_nobody_in_it_fails_no_body_not_blurry_through_the_learned_pipeline(store, fit):
    """The class QC has to name correctly: landscapes, desktop pictures, gadgets and fabrics are smooth, and must not be told to hold steady."""
    for pose in ("front", "side"):
        views = (Detection(W, H, 0, [], None), person("side")) if pose == "front" else (person("front"), Detection(W, H, 0, [], None))
        result = await AnnyFitPipeline(store, FakeAnalyzer(*views), fit=fit, mesh=False).run(_ready(store))
        assert result["status"] == "failed_qc" and result["qc"] == {"code": "no_body", "pose": pose}


async def test_the_learned_pipeline_keeps_the_front_pose_when_the_side_fails_qc(store, fit):
    pipe = AnnyFitPipeline(store, FakeAnalyzer(person("front"), person("front")), fit=fit, mesh=False)
    result = await pipe.run(_ready(store))
    assert result["status"] == "failed_qc" and result["poses"] == {"front": "accepted", "side": "failed"}


def test_the_sex_is_the_templates_or_read_from_the_measures():
    assert sex_of({"template": "men", "measures": []}) == "men"
    assert sex_of({"measures": [{"name": "chest"}, {"name": "waist"}]}) == "men"
    assert sex_of({"measures": [{"name": "bust"}, {"name": "waist"}]}) == "women"
    assert example("capture.ready")["data"]["template"] in TEMPLATES


def test_a_typed_weight_is_an_input_and_a_result_without_one_is_marked(tmp_path):
    fit = stub_model(tmp_path, weight_slope=0.5)
    without, with_weight = fit.fit(raw_of(), 170.0, "women"), fit.fit(raw_of(), 170.0, "women", weight_kg=90.0)
    first = ALL_NAMES[0]
    assert not without.weight_used and with_weight.weight_used
    assert with_weight.direct[first] - without.direct[first] == pytest.approx(0.5 * (90.0 - F.WEIGHT_DEFAULT_KG))


def test_the_weight_inputs_hold_the_default_and_a_zero_flag_where_no_weight_was_typed():
    assert F.weight_inputs(None, 2).tolist() == [[F.WEIGHT_DEFAULT_KG, 0.0]] * 2
    assert F.weight_inputs(np.array([61.5, np.nan]), 2).tolist() == [[61.5, 1.0], [F.WEIGHT_DEFAULT_KG, 0.0]]


def test_a_model_trained_without_the_weight_input_still_loads_and_never_marks_a_weight_used(tmp_path):
    fit = stub_model(tmp_path, weight_input=False)
    r = fit.fit(raw_of(), 170.0, "women", weight_kg=80.0)
    assert not r.weight_used and r.direct == fit.fit(raw_of(), 170.0, "women").direct
