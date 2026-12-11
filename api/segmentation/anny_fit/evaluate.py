"""The learned fit scored on arrays of captures (anny_fit/dataset.py), per measure, for the direct route and the tape on the refined body.

The tape route detects the photos, fits the arms and cameras to the predicted body and tapes it (several seconds each), so it runs in a process pool.
"""

from dataclasses import dataclass
from pathlib import Path

import numpy as np

from anny_fit.dataset import FITTED, PARAMS, SEXES, Arrays
from anny_fit.features import to_cm, weight_inputs
from anny_fit.regress import MLPEnsemble
from benchmark.fields import ALL_NAMES, target_cm

TYPED_NOISE_CM = 2.0  # the height a user types is the stature plus an error up to this, rounded to a cm or an inch (benchmark/run.py::typed_height)
CM_PER_IN = 2.54
_STATE: dict = {}


def typed_heights(stature_cm: np.ndarray, rng: np.random.Generator) -> np.ndarray:
    """What a user might type for these statures: off by up to 2 cm, rounded to the nearest cm or (half the time) the nearest inch."""
    noisy = stature_cm + rng.uniform(-TYPED_NOISE_CM, TYPED_NOISE_CM, len(stature_cm))
    unit = np.where(rng.random(len(stature_cm)) < 0.5, CM_PER_IN, 1.0)
    return np.clip(np.round(noisy / unit) * unit, 100.0, 230.0)


TYPED_WEIGHT_NOISE_KG = 2.5  # a typed weight is the body's mass plus clothes (up to 1.5 kg) and an error up to this, rounded to a kg or a pound
KG_PER_LB = 0.45359237


def typed_weights(mass_kg: np.ndarray, rng: np.random.Generator) -> np.ndarray:
    """What a user might type for these body masses."""
    noisy = mass_kg + rng.uniform(0.0, 1.5, len(mass_kg)) + rng.uniform(-TYPED_WEIGHT_NOISE_KG, TYPED_WEIGHT_NOISE_KG, len(mass_kg))
    unit = np.where(rng.random(len(mass_kg)) < 0.5, KG_PER_LB, 1.0)
    return np.clip(np.round(noisy / unit) * unit, 30.0, 250.0)


def model_input(arrays: Arrays, height_cm: np.ndarray | None = None, weight_kg: np.ndarray | None = None) -> np.ndarray:
    """The network's inputs: features in cm, the sex, then the weight inputs (`weight_kg` None: no weight typed for any capture)."""
    heights = arrays.height_cm if height_cm is None else height_cm
    return np.concatenate([to_cm(arrays.raw, heights), arrays.sex[:, None].astype(float), weight_inputs(weight_kg, len(arrays))], axis=1)


def targets(arrays: Arrays) -> np.ndarray:
    """What the network learns: the 24 measures, then the fitted shape parameters."""
    return np.concatenate([arrays.measures, arrays.params[:, [PARAMS.index(k) for k in FITTED]]], axis=1)


@dataclass
class Predictions:
    direct: np.ndarray  # (n, 24)
    params: np.ndarray  # (n, len(FITTED))
    spread: np.ndarray  # (n, 24) ensemble standard deviation


def predict(net: MLPEnsemble, arrays: Arrays, height_cm: np.ndarray | None = None, weight_kg: np.ndarray | None = None) -> Predictions:
    members = net.predict_members(model_input(arrays, height_cm, weight_kg))  # (members, n, outputs)
    mean, sd = members.mean(axis=0), members.std(axis=0)
    k = len(ALL_NAMES)
    return Predictions(mean[:, :k], mean[:, k:], sd[:, :k])


def _init() -> None:
    import torch

    torch.set_num_threads(1)
    from anny_fit.body import BodyBuilder, FitModel
    from anny_fit.refine import RefineConfig
    from pose.detector import PoseAnalyzer

    here = Path(__file__).resolve().parent.parent
    _STATE["analyzer"] = PoseAnalyzer(str(here / "pose_landmarker.task"), str(here / "selfie_segmenter.tflite"))
    _STATE["builder"] = BodyBuilder(FitModel())
    _STATE["cfg"] = RefineConfig()


def _tape(job):
    from anny_fit.dataset import detect_subject
    from anny_fit.estimate import pose_and_tape
    from anny_fit.observations import from_detection

    folder, sex, fitted, stature = job
    dets = detect_subject(_STATE["analyzer"], Path(folder))
    if dets is None:
        return None, np.nan
    cfg, builder = _STATE["cfg"], _STATE["builder"]
    obs = {"front": from_detection(dets[0], cfg.mask_dilate), "side": from_detection(dets[1], cfg.mask_dilate)}
    shape = builder.shape(sex, dict(zip(FITTED, fitted, strict=True)), stature)
    ref, _, taped = pose_and_tape(builder.model, obs, stature, shape, sex, cfg)
    return ([taped.get(n, np.nan) for n in ALL_NAMES] if taped else None), ref.residual


def mesh_measures(photos: list[Path], sexes: np.ndarray, params: np.ndarray, heights: np.ndarray, workers: int = 1) -> tuple[np.ndarray, np.ndarray]:
    """The tape on the body fitted from `params` (n, len(FITTED)) and refined to each capture's photos: the measures (n, 24), NaN rows where
    the body could not be taped, and the refinement's residual (n,)."""
    jobs = [(str(photos[i]), SEXES[int(sexes[i])], params[i], float(heights[i])) for i in range(len(photos))]
    if workers > 1:
        import multiprocessing as mp

        with mp.get_context("spawn").Pool(workers, _init) as pool:
            rows = pool.map(_tape, jobs, chunksize=2)
    else:
        _init()
        rows = [_tape(j) for j in jobs]
    measures = np.array([r if r is not None else [np.nan] * len(ALL_NAMES) for r, _ in rows])
    return measures, np.array([res for _, res in rows])


def _init_hanging() -> None:
    import torch

    torch.set_num_threads(1)
    from anny_fit.body import BodyBuilder

    _STATE["builder"] = BodyBuilder()


def _hanging(job):
    from anny_fit.tape import build_shape, tape_measure

    sex, fitted, stature = job
    builder = _STATE["builder"]
    shape = builder.shape(sex, dict(zip(FITTED, fitted, strict=True)), stature)
    taped = tape_measure(builder.model, build_shape(builder.model, shape, stature / 100.0), sex)
    return [taped.get(n, np.nan) for n in ALL_NAMES] if taped else [np.nan] * len(ALL_NAMES)


def hanging_measures(sexes: np.ndarray, params: np.ndarray, heights: np.ndarray, workers: int = 1) -> np.ndarray:
    """The tape on the body fitted from `params`, with its arms hanging: what the service's tape reads, needing no photo, since the
    arms-down body does not depend on the refined arms. (n, 24), NaN rows where the body could not be taped."""
    jobs = [(SEXES[int(sexes[i])], params[i], float(heights[i])) for i in range(len(sexes))]
    if workers > 1:
        import multiprocessing as mp

        with mp.get_context("spawn").Pool(workers, _init_hanging) as pool:
            rows = pool.map(_hanging, jobs, chunksize=8)
    else:
        _init_hanging()
        rows = [_hanging(j) for j in jobs]
    return np.array(rows, dtype=float)


def mae_table(estimate: np.ndarray, truth: np.ndarray) -> dict[str, tuple[float, float, float, int]]:
    """Per measure: mean absolute error, median absolute error, bias (estimate minus truth), subjects scored; over the rows that have both."""
    out = {}
    for j, name in enumerate(ALL_NAMES):
        ok = ~np.isnan(estimate[:, j]) & ~np.isnan(truth[:, j])
        if ok.any():
            e = estimate[ok, j] - truth[ok, j]
            out[name] = (float(np.abs(e).mean()), float(np.median(np.abs(e))), float(e.mean()), int(ok.sum()))
    return out


def within_target(table: dict[str, tuple[float, float, float, int]]) -> int:
    return sum(mae <= target_cm(n) for n, (mae, *_rest) in table.items())
