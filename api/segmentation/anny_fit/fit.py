"""anny_fit_v1: two photos and a height to the person's measures and their 3D Anny body, by learned regression.

A small MLP ensemble (trained in anny_fit/train.py on synthetic Anny captures, loaded from a models folder that is not in the repository)
reads both photos' features (anny_fit/features.py) and predicts every measure directly and the Anny shape parameters. The shape
parameters, with the height solved from the typed stature, give the body; it is taped with benchmark/body_truth.py, the same tape that
measures the truth. Each measure is taken from the direct prediction, from the tape, or their mean, whichever scored best on held-out
training captures (never the benchmark sets). The direct path needs only numpy; the body needs torch and anny.
"""

import json
import os
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

from anny_fit.features import front_arm_abduction_deg, to_cm
from anny_fit.regress import MLPEnsemble
from benchmark.fields import ALL_NAMES, TEMPLATES, target_cm

METHOD = "anny_fit_v1"


def default_model_dir() -> Path:
    """ANNY_FIT_MODELS when set, else ~/work/apparule-ml/models/anny_fit_v1 (the weights are never in the repository)."""
    return Path(os.environ.get("ANNY_FIT_MODELS") or Path.home() / "work" / "apparule-ml" / "models" / METHOD)


ARM_BIAS_DEG = 1.5  # the landmarks read the arms this much closer to the body than they stand (measured on training captures)
FITTED = ("age", "muscle", "weight", "proportions", "cupsize", "firmness", "african", "asian")
SOURCES = ("direct", "mesh", "mean")


class ModelMissing(FileNotFoundError):
    pass


@dataclass
class FitResult:
    sex: str
    height_cm: float
    measures: dict[str, float]  # the template's measures, in cm
    confidence: dict[str, float]
    source: dict[str, str]  # per measure: direct, mesh or mean
    params: dict[str, float]  # every Anny phenotype parameter of the fitted body, the height included
    arm_deg: float
    direct: dict[str, float]
    mesh: dict[str, float] | None  # the tape on the fitted body; None when the body could not be taped
    spread: dict[str, float]  # ensemble standard deviation of the direct prediction, cm
    body: object | None = field(default=None, repr=False)  # the BodyBuilder's FittedBody, for the files

    def write_body(self, folder: Path, builder) -> dict[str, Path]:
        """body.obj and body.glb (rest pose, metres, z up for the obj and y up for the glb) and fit.json; returns the paths."""
        from anny_fit.body import write_glb, write_obj

        folder = Path(folder)
        folder.mkdir(parents=True, exist_ok=True)
        vertices, faces = builder.rest(self.params)
        paths = {"obj": folder / "body.obj", "glb": folder / "body.glb", "json": folder / "fit.json"}
        write_obj(paths["obj"], vertices, faces)
        write_glb(paths["glb"], vertices, faces)
        paths["json"].write_text(
            json.dumps(
                {
                    "method": METHOD,
                    "label": "Anny body fitted to two photos; not a scan",
                    "sex": self.sex,
                    "height_cm": self.height_cm,
                    "phenotype": {k: round(v, 5) for k, v in self.params.items()},
                    "measures_cm": {k: round(v, 2) for k, v in self.measures.items()},
                    "source": self.source,
                },
                indent=2,
            )
            + "\n",
            encoding="utf-8",
        )
        return paths


class AnnyFit:
    def __init__(self, model_dir: Path | str | None = None, builder=None):
        self.dir = Path(model_dir) if model_dir else default_model_dir()
        meta_path, net_path = self.dir / "meta.json", self.dir / "net.npz"
        if not meta_path.is_file() or not net_path.is_file():
            raise ModelMissing(f"{self.dir}: no trained model (meta.json, net.npz); train it with `make anny-fit-train`")
        self.meta = json.loads(meta_path.read_text(encoding="utf-8"))
        self.net = MLPEnsemble.load(net_path)
        self.outputs = self.meta["outputs"]
        self._builder = builder

    @property
    def builder(self):
        if self._builder is None:
            from anny_fit.body import BodyBuilder

            self._builder = BodyBuilder()
        return self._builder

    # -- the learned part ---------------------------------------------------

    def predict(self, raw: np.ndarray, height_cm: float, sex: str) -> tuple[dict[str, float], dict[str, float], dict[str, float]]:
        """The direct measures, the fitted shape parameters and the ensemble spread of the measures, for one capture."""
        x = np.concatenate([to_cm(raw, height_cm), [float(sex == "men")]])
        members = self.net.predict_members(x)  # (members, outputs)
        mean, sd = members.mean(axis=0), members.std(axis=0)
        by_name = dict(zip(self.outputs, mean, strict=True))
        spread = dict(zip(self.outputs, sd, strict=True))
        direct = {n: float(by_name[n]) for n in ALL_NAMES}
        return direct, {k: float(by_name[k]) for k in FITTED}, {n: float(spread[n]) for n in ALL_NAMES}

    # -- the whole fit ------------------------------------------------------

    def fit(self, raw: np.ndarray, height_cm: float, sex: str, mesh: bool = True) -> FitResult:
        direct, fitted, spread = self.predict(raw, height_cm, sex)
        arm = float(np.clip(front_arm_abduction_deg(raw) + ARM_BIAS_DEG, 0.0, 75.0))
        body = taped = None
        if mesh:
            body = self.builder.build(sex, fitted, height_cm, arm)
            taped = body.measures(sex)
        names = TEMPLATES[sex]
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
        params = body.params if body is not None else self.builder.phenotype(sex, fitted)
        return FitResult(sex, height_cm, measures, confidence, source, params, arm, direct, taped, spread, body)


def reliability(spread_cm: float, gap_cm: float, name: str) -> float:
    """1 when the ensemble members and the two routes agree, falling as their disagreement grows against the target error."""
    return float(np.exp(-(spread_cm + 0.5 * gap_cm) / (2.0 * target_cm(name))))
