"""The learned fit scored on arrays of captures (anny_fit/dataset.py), per measure, for the direct and the tape routes.

The tape route builds an Anny body per capture and tapes it (about a second or three each), so it runs in a process pool.
"""

from dataclasses import dataclass

import numpy as np

from anny_fit.dataset import PARAMS, SEXES, Arrays
from anny_fit.features import front_arm_abduction_deg, to_cm
from anny_fit.fit import ARM_BIAS_DEG, FITTED
from anny_fit.regress import MLPEnsemble
from benchmark.fields import ALL_NAMES, target_cm

_BUILDER = None


def model_input(arrays: Arrays, height_cm: np.ndarray | None = None) -> np.ndarray:
    heights = arrays.height_cm if height_cm is None else height_cm
    return np.concatenate([to_cm(arrays.raw, heights), arrays.sex[:, None].astype(float)], axis=1)


def targets(arrays: Arrays) -> np.ndarray:
    """What the network learns: the 24 measures, then the fitted shape parameters."""
    return np.concatenate([arrays.measures, arrays.params[:, [PARAMS.index(k) for k in FITTED]]], axis=1)


@dataclass
class Predictions:
    direct: np.ndarray  # (n, 24)
    params: np.ndarray  # (n, len(FITTED))
    spread: np.ndarray  # (n, 24) ensemble standard deviation


def predict(net: MLPEnsemble, arrays: Arrays, height_cm: np.ndarray | None = None) -> Predictions:
    members = net.predict_members(model_input(arrays, height_cm))  # (members, n, outputs)
    mean, sd = members.mean(axis=0), members.std(axis=0)
    k = len(ALL_NAMES)
    return Predictions(mean[:, :k], mean[:, k:], sd[:, :k])


def _init() -> None:
    global _BUILDER
    import torch

    torch.set_num_threads(1)
    from anny_fit.body import BodyBuilder

    _BUILDER = BodyBuilder()


def _tape(job):
    sex, fitted, stature, arm = job
    body = _BUILDER.build(sex, dict(zip(FITTED, fitted, strict=True)), stature, arm)
    taped = body.measures(sex)
    return None if taped is None else [taped.get(n, np.nan) for n in ALL_NAMES]


def mesh_measures(arrays: Arrays, params: np.ndarray, height_cm: np.ndarray | None = None, workers: int = 1) -> np.ndarray:
    """The tape on the body fitted from `params` (n, len(FITTED)), per capture; NaN rows where the body could not be taped."""
    heights = arrays.height_cm if height_cm is None else height_cm
    jobs = [(SEXES[int(arrays.sex[i])], params[i], float(heights[i]), float(np.clip(front_arm_abduction_deg(arrays.raw[i]) + ARM_BIAS_DEG, 0.0, 75.0))) for i in range(len(arrays))]
    if workers > 1:
        import multiprocessing as mp

        with mp.get_context("spawn").Pool(workers, _init) as pool:
            rows = pool.map(_tape, jobs, chunksize=2)
    else:
        _init()
        rows = [_tape(j) for j in jobs]
    return np.array([r if r is not None else [np.nan] * len(ALL_NAMES) for r in rows])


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
