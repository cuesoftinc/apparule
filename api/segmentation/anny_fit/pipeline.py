"""anny_fit_v1 behind the service's pipeline interface: the same CapturePipeline, with the fit answering for the measures.

Pick it by name with `estimators.build_pipeline("anny_fit_v1")`. QC, the message and the result are the production pipeline's; only the
estimator behind `_estimator` differs. A capture the fit refuses (a photo outside what the model was trained on, a body that cannot be
taped, a poor fit, a photo with no silhouette) fails QC with `not_measurable` on both photos, so either can be retaken, and the reason is
logged and kept in `last_refusal`. The fitted body of the last capture is kept in `last_fit`, so a caller that wants the Anny parameters and the mesh
files can take them (`CaptureFit.write_body`).
"""

import numpy as np

from anny_fit import METHOD
from anny_fit.estimate import AnnyFit, CaptureFit
from anny_fit.features import raw_features
from app.config import Calibration, QCThresholds
from benchmark.fields import TEMPLATES
from measurement.estimate import Estimate, Estimator, View
from pipeline import CapturePipeline, Refusal
from qc.pose import shoulder_hip_ratio

NOT_MEASURABLE = "not_measurable"
NO_SILHOUETTE = "no_silhouette"


def sex_of(msg: dict) -> str:
    """The template of a capture.ready message; when a caller left it out, the one whose measures these are."""
    template = msg.get("template")
    if template in TEMPLATES:
        return template
    names = {m["name"] for m in msg["measures"]}
    return "men" if names & {"chest", "neck", "biceps", "shin", "top_length", "trouser_inseam"} else "women"


class FitEstimate(Estimate):
    def __init__(self, value_cm: float, reliability: float):
        super().__init__(value_cm, ())
        self.reliability = reliability


class AnnyFitEstimator:
    """The Estimator interface (supports, estimate, confidence, height_suspect) over one learned fit of the capture."""

    def __init__(self, front: View, side: View, height_cm: float, sex: str, fit: AnnyFit, cal: Calibration, qc: QCThresholds, mesh: bool = True, weight_kg: float | None = None):
        self.front, self.side, self.qc = front, side, qc
        obs = None
        if mesh:
            from anny_fit.observations import from_detection

            dilate = fit.refine_config.mask_dilate
            obs = {"front": from_detection(front.detection, dilate), "side": from_detection(side.detection, dilate)}
        self.result: CaptureFit = fit.fit(raw_features(front.detection, side.detection), height_cm, sex, obs, weight_kg)
        self._legacy = Estimator(front, side, height_cm, cal, qc)  # only for the height check, which is the production one

    def supports(self, name: str) -> bool:
        """A measure the weight gate withheld is supported but has no estimate: the pipeline logs it as not estimated and leaves it out."""
        return name in self.result.measures or name in self.result.withheld

    def estimate(self, name: str) -> FitEstimate | None:
        value = self.result.measures.get(name)
        return None if value is None or not np.isfinite(value) else FitEstimate(value, self.result.confidence[name])

    def height_suspect(self) -> bool:
        return self._legacy.height_suspect()

    def confidence(self, est: FitEstimate) -> float:
        """The fit's reliability (members and routes agreeing), times the same frontality and sharpness factors as capture-qc.md §4."""
        ratio = shoulder_hip_ratio(self.front.detection)
        frontality = 1.0 if self.qc.confident_ratio_min <= ratio <= self.qc.confident_ratio_max else 0.85
        sharpness = min(1.0 if v.sharpness >= self.qc.sharp_laplacian_var else 0.9 for v in (self.front, self.side))
        return round(max(0.0, min(1.0, est.reliability * frontality * sharpness)), 2)


class AnnyFitPipeline(CapturePipeline):
    method = METHOD

    def __init__(self, *args, fit: AnnyFit | None = None, mesh: bool = True, threads: int = 0, **kwargs):
        super().__init__(*args, **kwargs)
        self._fit = fit if fit is not None else AnnyFit()
        self._mesh = mesh
        self._threads = threads
        self.last_fit: CaptureFit | None = None
        self.last_refusal: str | None = None  # why the last capture was refused (one of estimate.REFUSALS or NO_SILHOUETTE), else None

    def warm(self) -> None:
        if self._threads:
            # torch starts a thread per core the host has, not per vCPU of the service's CPU quota.
            import torch

            torch.set_num_threads(self._threads)
        self._fit.warm()

    def _estimator(self, views: dict[str, View], msg: dict) -> AnnyFitEstimator:
        self.last_fit = self.last_refusal = None
        if any(v.detection.mask is None or not v.detection.mask.any() for v in views.values()):
            # QC found a person but the silhouette is empty: something the landmarks fit and no body, so there is nothing to measure
            self.last_refusal = NO_SILHOUETTE
            raise Refusal(NOT_MEASURABLE, "both", f"{METHOD} refused the capture: {NO_SILHOUETTE}")
        weight = msg.get("weight_kg")  # optional: the weight the person typed
        estimator = AnnyFitEstimator(
            views["front"], views["side"], float(msg["height_cm"]), sex_of(msg), self._fit, self._cal, self._qc, self._mesh, None if weight is None else float(weight)
        )
        self.last_fit = result = estimator.result
        self.last_refusal = result.refused
        if result.refused:
            raise Refusal(NOT_MEASURABLE, "both", f"{METHOD} refused the capture: {result.refused} (agreement {result.agreement:.2f}, residual {result.residual})")
        return estimator
