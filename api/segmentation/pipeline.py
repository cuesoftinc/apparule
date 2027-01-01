"""capture.ready -> capture.measured (system-design.md §6.1).

Both poses run the pre-checks and pose QC; an accepted pose is reported as
accepted even when the other one fails, so common keeps it for the retake
(flows/vault.md §1). When both pass, every measure of the customer's template
is estimated. Image bytes and measurement values are never logged.
"""

import asyncio
import logging
import time

from app.config import CALIBRATION, QC, Calibration, QCThresholds
from measurement import outline_models, skin_tone
from measurement.estimate import Estimator, View
from measurement.tailor import TailorEstimator
from pose.detector import PoseAnalyzer
from qc import image as image_qc
from qc import person as person_qc
from qc import pose as pose_qc
from storage import ObjectMissing, ObjectStore

log = logging.getLogger(__name__)

METHOD = "mediapipe_2d_v2"
TAILOR_METHOD = "mediapipe_2d_v3"
POSES = ("front", "side")
NOT_MEASURABLE = "not_measurable"


class Refusal(Exception):
    """An estimator that will not answer for a capture it cannot read: the capture fails QC on `code`, `pose` is "front", "side" or "both"
    (both photos are then failed, so either can be retaken), and `reason` is for the log."""

    def __init__(self, code: str, pose: str, reason: str):
        super().__init__(reason)
        self.code, self.pose, self.reason = code, pose, reason


class CapturePipeline:
    method = METHOD

    def __init__(
        self,
        store: ObjectStore,
        analyzer: PoseAnalyzer,
        qc: QCThresholds = QC,
        calibration: Calibration = CALIBRATION,
        model_names: tuple[str, str] = ("pose_landmarker", "selfie_segmenter"),
        loose_clothes_check: bool = True,
    ):
        self._store = store
        self._analyzer = analyzer
        self._qc = qc
        self._cal = calibration
        self._models = model_names
        self._loose_clothes_check = loose_clothes_check

    def warm(self) -> None:
        """Load what the estimator needs before the first capture; the production estimator needs nothing."""

    async def run(self, msg: dict) -> dict:
        start = time.monotonic()
        base = self._base(msg)
        images: dict[str, bytes] = {}
        try:
            for pose in POSES:
                images[pose] = await self._store.get(msg["poses"][pose]["object"]["key"])
        except ObjectMissing:
            # The bucket's 24 h lifecycle got there first, or the upload never
            # landed. Nothing to retry.
            return {**base, "status": "failed", "poses": {}, "error_code": "image_missing"}

        result = await asyncio.to_thread(self._measure, images, msg)
        result = {**base, **result}
        result.setdefault("meta", {})
        result["meta"].update(
            pose_model=self._models[0],
            segmentation_model=self._models[1],
            ms=round((time.monotonic() - start) * 1000),
        )
        return result

    def failed(self, msg: dict) -> dict:
        """The result for a capture the pipeline kept failing on, so common
        stops waiting for it."""
        return {**self._base(msg), "status": "failed", "poses": {}, "error_code": "pipeline_error"}

    def _base(self, msg: dict) -> dict:
        return {
            "session_id": msg["session_id"],
            "attempt": msg["attempt"],
            "method": self.method,
            "thresholds_version": self._qc.version,
        }

    def _estimator(self, views: dict[str, View], msg: dict):
        """What answers for the measures once both poses passed QC: supports(name), estimate(name), confidence(est) and height_suspect()."""
        weight = msg.get("weight_kg")
        return Estimator(views["front"], views["side"], float(msg["height_cm"]), self._cal, self._qc, None if weight is None else float(weight), msg.get("template"))

    def _method_of(self, estimator) -> str:
        """The name a capture is filed under: what read it."""
        return self.method

    def _measure(self, images: dict[str, bytes], msg: dict) -> dict:
        views: dict[str, View] = {}
        front: tuple | None = None  # the front photo and what was found in it, for the skin tone
        verdicts: dict[str, str] = {}
        first_failure: tuple[str, str] | None = None
        for pose in POSES:
            # Table order (capture-qc.md §1-§2): decode and resolution, then
            # a pose that is no person counts as nobody found, then lighting and
            # blur judged on the person, then the pose rows.
            pre = image_qc.precheck(images[pose], self._qc)
            code = pre.code
            if code is None:
                detection = person_qc.only_a_figure(person_qc.one_outline(self._analyzer.analyze(pre.image), self._qc), self._qc)
                quality = image_qc.quality(pre.image, detection.mask, self._qc)
                code = quality.code or pose_qc.check(detection, pose, self._qc)
                if code is None:
                    views[pose] = View(detection, quality.sharpness)
                    if pose == "front":
                        front = (pre.image, detection)
            verdicts[pose] = "failed" if code else "accepted"
            if code and first_failure is None:
                first_failure = (code, pose)

        if first_failure:
            code, pose = first_failure
            return {"status": "failed_qc", "poses": verdicts, "qc": {"code": code, "pose": pose}}

        try:
            off = [pose for pose, v in views.items() if not person_qc.outline_agrees(v.detection, self._qc)]
            if off:
                raise Refusal(NOT_MEASURABLE, "both", f"the outline does not end where the body does: {' and '.join(off)}")
            if not person_qc.legs_show(views["front"].detection, self._qc):
                raise Refusal(NOT_MEASURABLE, "both", "loose clothes hide the legs")
            if self._loose_clothes_check:
                if person_qc.hem_step(views["front"].detection) > self._qc.max_hem_step:
                    raise Refusal(NOT_MEASURABLE, "both", "loose hem")
                if person_qc.leg_taper(views["front"].detection) > self._qc.max_leg_taper:
                    raise Refusal(NOT_MEASURABLE, "both", "loose trouser legs")
            estimator = self._estimator(views, msg)
        except Refusal as e:
            log.warning("capture refused", extra={"step": "estimate", "reason": e.reason, "method": self.method})
            failed = POSES if e.pose == "both" else (e.pose,)
            verdicts = {p: "failed" if p in failed else v for p, v in verdicts.items()}
            return {"status": "failed_qc", "poses": verdicts, "qc": {"code": e.code, "pose": failed[0]}}
        measurements = []
        for spec in msg["measures"]:
            name = spec["name"]
            if not estimator.supports(name):
                log.warning("measure has no estimator", extra={"step": "estimate", "measure": name})
                continue
            est = estimator.estimate(name)
            if est is None or est.value_cm <= 0:
                log.warning("measure could not be estimated", extra={"step": "estimate", "measure": name})
                continue
            measurements.append({"name": name, "value_cm": round(est.value_cm, 1), "confidence": estimator.confidence(est)})
        meta = {"height_suspect": estimator.height_suspect(), "weight_missing": msg.get("weight_kg") is None}
        # The skin tone of the front photo: the 3D body's default until the shopper picks one. No reading leaves it out.
        tone = skin_tone.sample_safely(front[0], front[1].landmarks, front[1].mask) if front else None
        if tone:
            meta["skin_tone"] = tone
        return {"status": "measured", "method": self._method_of(estimator), "poses": verdicts, "measurements": measurements, "meta": meta}


class TailorPipeline(CapturePipeline):
    """The corrected formulas (measurement/tailor.py)."""

    method = TAILOR_METHOD

    def warm(self) -> None:
        outline_models.load()

    def _method_of(self, estimator) -> str:
        return self.method if isinstance(estimator, TailorEstimator) else CapturePipeline.method

    def _estimator(self, views: dict[str, View], msg: dict):
        """The first formulas stand in, under their own name, for outlines like no body the fits know or that can't be read: no photo is lost for that."""
        first = super()._estimator(views, msg)
        corrected = TailorEstimator(first.front, first.side, first.height_cm, first.cal, first.qc, first.weight_kg, first.template)
        try:
            if corrected.shares is not None:
                return corrected
            log.warning("outline outside the corrected formulas", extra={"step": "estimate", "method": CapturePipeline.method})
        except Exception as e:  # the type only: a message could hold values
            log.warning("outline could not be read", extra={"step": "estimate", "method": CapturePipeline.method, "error": type(e).__name__})
        return first
