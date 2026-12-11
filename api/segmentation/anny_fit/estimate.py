"""anny_fit_v1: two photos and a height to the person's measures and their 3D Anny body, by learned regression and a photo-fitted pose.

A small MLP ensemble (trained in anny_fit/train.py on synthetic Anny captures, loaded from a models folder that is not in the repository)
reads both photos' features (anny_fit/features.py) and predicts every measure directly and the Anny shape parameters. The refinement
(anny_fit/refine.py) then fits each photo's arm pose and camera to that body, so the body is posed as the photo shows it and is taped
(anny_fit/tape.py, the same tape that measures the truth). Each measure is taken from the direct prediction, from the tape, or their
mean, whichever scored best on held-out training captures (never the benchmark sets).

Every measure is taped with the arms hanging (anny_fit.tape), the way the truth it learnt is taped (meta `truth_pose`); a model whose truth was
taped another way (`truth_pose`, `truth_definitions`) is not loaded. A typed weight is an input of the network (optional: without it a result is marked `weight_used` False, less accurate); a model that still carries a `weight_gate` (fitted on
real people's tape, dataset_validation/accuracy.py) withholds a girth it does not release, or whose photo reading lies more than `sigmas`
of the height-and-weight guess's spread from that guess: it could not be measured well.

It fails closed. A capture is refused, with no measures, when one photo lies outside what the model was trained on whatever the other
photo shows (anny_fit/envelope.py: arms beyond the trained angles, or a view unlike the training views), when the ensemble's members
disagree more than they did on all but 1% of held-out training captures, when the body cannot be taped, or when the posed body does not
explain the photos. The direct path and the envelope need only numpy; the body needs torch and anny.
"""

import json
import os
from dataclasses import dataclass, field
from pathlib import Path
from typing import TYPE_CHECKING

import numpy as np

from anny_fit import METHOD
from anny_fit.dataset import FITTED
from anny_fit.envelope import ARMS_OUT_OF_RANGE, UNFAMILIAR_VIEW, Envelope
from anny_fit.features import to_cm, weight_inputs
from anny_fit.regress import MLPEnsemble
from benchmark.body_truth import TRUTH_DEFINITIONS
from benchmark.fields import ALL_NAMES, TEMPLATES, target_cm

if TYPE_CHECKING:
    from anny_fit.tape import FittedBody

SOURCES = ("direct", "mesh", "mean")
TRUTH_POSE = "down"  # the pose the model's truth is taped in, the one anny_fit.tape tapes the fitted body in
LOW_CONFIDENCE, BODY_UNREADABLE, POOR_FIT = "low_confidence", "body_unreadable", "poor_fit"
REFUSALS = (ARMS_OUT_OF_RANGE, UNFAMILIAR_VIEW, LOW_CONFIDENCE, BODY_UNREADABLE, POOR_FIT)


MODEL_FOLDER = f"{METHOD}_r3"  # the model trained on the truth of TRUTH_DEFINITIONS (8 Dec 2026); earlier folders hold models of earlier truths


def default_model_dir() -> Path:
    """ANNY_FIT_MODELS when set, else ~/work/apparule-ml/models/anny_fit_v1_r3 (the weights are never in the repository)."""
    return Path(os.environ.get("ANNY_FIT_MODELS") or Path.home() / "work" / "apparule-ml" / "models" / MODEL_FOLDER)


class ModelMissing(FileNotFoundError):
    pass


@dataclass
class CaptureFit:
    sex: str
    height_cm: float
    measures: dict[str, float]  # the template's measures, in cm; empty when refused
    confidence: dict[str, float]
    source: dict[str, str]  # per measure: direct, mesh or mean
    direct: dict[str, float]
    mesh: dict[str, float] | None  # the tape on the fitted body; None when no body was fitted
    spread: dict[str, float]  # ensemble standard deviation of the direct prediction, cm
    agreement: float  # the capture's confidence from the ensemble alone (1: the members agree), compared with the floor
    refused: str | None = None  # None, or why no measures were given: one of REFUSALS
    shape: dict[str, float] | None = None  # every Anny phenotype parameter of the fitted body, the height included
    residual: float | None = None  # how far the posed body is from the photos (anny_fit/refine.py)
    refinement: object | None = field(default=None, repr=False)  # the Refinement: arm poses and cameras
    body: "FittedBody | None" = field(default=None, repr=False)
    withheld: list[str] = field(default_factory=list)  # measures a typed weight's gate did not release: they could not be measured well
    weight_used: bool = False  # a typed weight went into the reading; a result without one is less accurate

    def write_body(self, folder: Path, faces: np.ndarray) -> dict[str, Path]:
        """body.obj, body.glb (rest pose, metres; z up for the obj, y up for the glb) and fit.json (method and measure sources only); returns the paths."""
        from anny_fit.export import triangles, write_glb, write_obj

        if self.body is None or self.shape is None:
            raise ValueError("no body was fitted")
        folder = Path(folder)
        folder.mkdir(parents=True, exist_ok=True)
        tri = triangles(faces)
        paths = {"obj": folder / "body.obj", "glb": folder / "body.glb", "json": folder / "fit.json"}
        write_obj(paths["obj"], self.body.rest_vertices, tri)
        write_glb(paths["glb"], self.body.rest_vertices, tri)
        paths["json"].write_text(
            json.dumps(
                {
                    "method": METHOD,
                    "label": "Anny body fitted to two photos; not a scan",
                    "measure_names": list(self.measures),
                    "source": self.source,
                },
                indent=2,
            )
            + "\n",
            encoding="utf-8",
        )
        return paths


class AnnyFit:
    def __init__(self, model_dir: Path | str | None = None, model=None, cfg=None):
        self.dir = Path(model_dir) if model_dir else default_model_dir()
        meta_path, net_path = self.dir / "meta.json", self.dir / "net.npz"
        if not meta_path.is_file() or not net_path.is_file():
            raise ModelMissing(f"{self.dir}: no trained model (meta.json, net.npz); train it with `make anny-fit-train`")
        self.meta = json.loads(meta_path.read_text(encoding="utf-8"))
        for key in ("confidence_floor", "residual_ceiling", "envelope"):
            if key not in self.meta:
                raise ModelMissing(f"{self.dir}/meta.json has no {key}: a model without its refusal limits is not used")
        if self.meta.get("truth_pose") != TRUTH_POSE:
            raise ModelMissing(f"{self.dir}: trained on truth taped {self.meta.get('truth_pose', 'on the front-pose mesh')}, not arms down; retrain on re-taped sets")
        if self.meta.get("truth_definitions") != TRUTH_DEFINITIONS:
            learnt = self.meta.get("truth_definitions") or "an earlier definition"
            raise ModelMissing(f"{self.dir}: trained on truth of {learnt}, not {TRUTH_DEFINITIONS}; retrain on re-taped sets")
        self.weight_input = bool(self.meta.get("weight_input"))  # a model trained before 9 Dec 2026 has no weight inputs
        self.gate = self.meta.get("weight_gate")
        envelope_path = self.dir / "envelope.npz"
        if not envelope_path.is_file():
            raise ModelMissing(f"{self.dir}: no envelope.npz: a model without its envelope is not used")
        self.envelope = Envelope.load(envelope_path, self.meta["envelope"])
        self.net = MLPEnsemble.load(net_path)
        self.outputs = self.meta["outputs"]
        self._model = model
        self._cfg = cfg
        self._builder = None

    @property
    def model(self):
        if self._model is None:
            from anny_fit.body import FitModel

            self._model = FitModel()
        return self._model

    @property
    def builder(self):
        if self._builder is None:
            from anny_fit.body import BodyBuilder

            self._builder = BodyBuilder(self.model)
        return self._builder

    @property
    def refine_config(self):
        if self._cfg is None:
            from anny_fit.refine import RefineConfig

            self._cfg = RefineConfig()
        return self._cfg

    def warm(self) -> None:
        """Builds the body model and poses it once forward and backward, as the refinement does: warp compiles the skinning kernel on
        first use, or loads it from its cache (WARP_CACHE_PATH, filled by the image build), at the start and not in the first capture."""
        import torch

        from anny_fit.body import ARM_BONES
        from anny_fit.tape import shape_kwargs

        shape = shape_kwargs(self.builder.phenotype("women", {k: 0.5 for k in FITTED}))
        arms = torch.zeros(1, 1, len(ARM_BONES), 3, requires_grad=True)
        self.model.forward(shape, arms)["vertices"].sum().backward()
        _ = self.refine_config

    # -- the learned part ---------------------------------------------------

    def predict(self, raw: np.ndarray, height_cm: float, sex: str, weight_kg: float | None = None) -> tuple[dict[str, float], dict[str, float], dict[str, float]]:
        """The direct measures, the fitted shape parameters and the ensemble spread of the measures, for one capture (with the typed weight, if any)."""
        x = np.concatenate([to_cm(raw, height_cm), [float(sex == "men")], *([weight_inputs(weight_kg, 1)[0]] if self.weight_input else [])])
        members = self.net.predict_members(x)  # (members, outputs)
        mean, sd = members.mean(axis=0), members.std(axis=0)
        by_name = dict(zip(self.outputs, mean, strict=True))
        spread = dict(zip(self.outputs, sd, strict=True))
        direct = {n: float(by_name[n]) for n in ALL_NAMES}
        return direct, {k: float(by_name[k]) for k in FITTED}, {n: float(spread[n]) for n in ALL_NAMES}

    # -- the whole fit ------------------------------------------------------

    def fit(self, raw: np.ndarray, height_cm: float, sex: str, obs: dict | None = None, weight_kg: float | None = None) -> CaptureFit:
        """`obs` is the two photos' observations (anny_fit/observations.py). Without them there is no body: the measures are the direct
        prediction alone, which is what a test or the training of the routes uses; the service always gives them. `weight_kg` is the
        weight the person typed, if any: with the model's weight gate it withholds the girths that could not be measured well (`gated`)."""
        direct, fitted, spread = self.predict(raw, height_cm, sex, weight_kg)
        names = TEMPLATES[sex]
        agreement = capture_agreement(spread, names)
        done = dict(sex=sex, height_cm=height_cm, direct=direct, spread=spread, agreement=agreement, weight_used=self.weight_input and weight_kg is not None)
        if outside := self.envelope.check(raw):
            return CaptureFit(measures={}, confidence={}, source={}, mesh=None, refused=outside, **done)
        if agreement < self.meta["confidence_floor"]:
            return CaptureFit(measures={}, confidence={}, source={}, mesh=None, refused=LOW_CONFIDENCE, **done)
        body = ref = taped = shape = None
        if obs is not None:
            shape = self.builder.shape(sex, fitted, height_cm)
            ref, body, taped = pose_and_tape(self.model, obs, height_cm, shape, sex, self.refine_config)
            if not taped:
                return CaptureFit(measures={}, confidence={}, source={}, mesh=None, refused=BODY_UNREADABLE, shape=shape, **done)
            if ref.residual > self.meta["residual_ceiling"]:
                return CaptureFit(measures={}, confidence={}, source={}, mesh=taped, refused=POOR_FIT, shape=shape, residual=ref.residual, **done)
        measures, source, confidence = {}, {}, {}
        for n in names:
            want = self.meta["source"].get(n, "direct")
            has_mesh = taped is not None and n in taped
            if want == "mesh" and has_mesh:
                measures[n], source[n] = taped[n], "mesh"
            elif want == "mean" and has_mesh:
                measures[n], source[n] = (direct[n] + taped[n]) / 2, "mean"
            else:
                measures[n], source[n] = direct[n], "direct"
            gap = abs(direct[n] - taped[n]) if has_mesh else 0.0
            confidence[n] = reliability(spread[n], gap, n)
        withheld: list[str] = []
        if weight_kg is not None and self.gate:
            measures, withheld = gated(measures, sex, height_cm, weight_kg, self.gate)
            confidence = {n: c for n, c in confidence.items() if n in measures}
        return CaptureFit(
            measures=measures,
            withheld=withheld,
            confidence=confidence,
            source=source,
            mesh=taped or None,
            shape=shape,
            residual=None if ref is None else ref.residual,
            refinement=ref,
            body=body,
            **done,
        )


def pose_and_tape(model, obs: dict, height_cm: float, shape: dict[str, float], sex: str, cfg) -> tuple:
    """The best restart of the refinement whose body the tape can read: (Refinement, FittedBody, measures). When no restart's body can be
    read, the best restart and no measures."""
    from anny_fit.refine import Refiner
    from anny_fit.tape import build_body, tape_measure

    ranked = Refiner(model, obs, height_cm, shape, cfg).run_ranked()
    for ref in ranked:
        body = build_body(model, ref, height_cm / 100.0)
        if taped := tape_measure(model, body, sex):
            return ref, body, taped
    return ranked[0], build_body(model, ranked[0], height_cm / 100.0), {}


def reliability(spread_cm: float, gap_cm: float, name: str) -> float:
    """1 when the ensemble members and the two routes agree, falling as their disagreement grows against the target error."""
    return float(np.exp(-(spread_cm + 0.5 * gap_cm) / (2.0 * target_cm(name))))


def capture_agreement(spread: dict[str, float], names: tuple[str, ...] | list[str]) -> float:
    """The capture's confidence from the ensemble alone: the median over the template's measures of their reliability with no route gap."""
    return float(np.median([reliability(spread[n], 0.0, n) for n in names]))


def weight_guess(rule: dict, height_cm: float, weight_kg: float) -> float:
    """The height-and-weight guess of one measure: least squares on (1, height in dm from 170 cm, weight in 10 kg from 70 kg), the design of
    dataset_validation/prior.py `height_weight`, fitted on real people's reported height, weight and tape."""
    b0, bh, bw = rule["beta"]
    return float(b0 + bh * (height_cm - 170.0) / 10.0 + bw * (weight_kg - 70.0) / 10.0)


def gated(measures: dict[str, float], sex: str, height_cm: float, weight_kg: float, gate: dict) -> tuple[dict[str, float], list[str]]:
    """The measures with a typed weight: a measure the gate knows is withheld (listed, not returned) where the gate does not `release` it
    or where the photo reading lies more than `sigmas` of the guess's spread from the guess; every other measure is returned unchanged."""
    rules = gate["rules"].get(sex, {})
    out, withheld = {}, []
    for n, p in measures.items():
        rule = rules.get(n)
        if rule is not None and (not rule["release"] or abs(p - weight_guess(rule, height_cm, weight_kg)) > gate["sigmas"] * rule["sd"]):
            withheld.append(n)
            continue
        out[n] = p
    return out, withheld
