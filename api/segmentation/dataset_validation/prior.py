"""D. The prior baseline: each measure predicted from sex and height alone (and with weight), scored on held-out subjects.

Cross-validated: every subject is predicted by a model fitted on the other folds, so the error is on people the model never saw.
A photo estimator is useful only where it beats this."""

import numpy as np

from benchmark.fields import TEMPLATES, target_cm
from dataset_validation.ansur import Table
from dataset_validation.measure_map import MAP, UNMATCHED

FOLDS = 5
SEED = 20261205
MODELS = ("sex_mean", "height", "height_weight", "height_weight_quadratic")


def design(model: str, height: np.ndarray, weight: np.ndarray) -> np.ndarray:
    """Centred features (height in dm, weight in 10 kg) so the fit is well conditioned; the first column is the constant."""
    h, w = (height - 170.0) / 10.0, (weight - 70.0) / 10.0
    cols = {"sex_mean": [], "height": [h], "height_weight": [h, w], "height_weight_quadratic": [h, w, w * w, h * w]}[model]
    return np.column_stack([np.ones_like(h), *cols])


def cross_validate(model: str, height: np.ndarray, weight: np.ndarray, y: np.ndarray, folds: int = FOLDS, seed: int = SEED) -> np.ndarray:
    """Held-out prediction of y for every row (least squares on the other folds)."""
    x = design(model, height, weight)
    fold = np.random.default_rng(seed).permutation(len(y)) % folds
    pred = np.empty(len(y))
    for k in range(folds):
        train, test = fold != k, fold == k
        beta, *_ = np.linalg.lstsq(x[train], y[train], rcond=None)
        pred[test] = x[test] @ beta
    return pred


def fit_predict(model: str, train: tuple[np.ndarray, np.ndarray, np.ndarray], test: tuple[np.ndarray, np.ndarray]) -> np.ndarray:
    """Fit on (height, weight, y) of one set, predict the other set's (height, weight)."""
    beta, *_ = np.linalg.lstsq(design(model, train[0], train[1]), train[2], rcond=None)
    return design(model, *test) @ beta


def summarise(err: np.ndarray, name: str) -> dict:
    a = np.abs(err)
    return {
        "n": int(len(err)),
        "mae": float(a.mean()),
        "p90": float(np.percentile(a, 90)),
        "bias": float(err.mean()),
        "sd": float(err.std()),
        "within_target": float((a <= target_cm(name)).mean()),
    }


def on_table(tables: dict[str, Table]) -> dict:
    """Per sex, per matched measure, per model: held-out error on the whole table and on the Black subjects (DODRace 2)."""
    out: dict = {}
    for sex, t in tables.items():
        names = tuple(n for n in TEMPLATES[sex] if MAP[n].tier != UNMATCHED)
        ok = t.complete(names)
        black = (t.race == 2)[ok]
        out[sex] = {"n": int(ok.sum()), "n_black": int(black.sum()), "measures": {}}
        for n in names:
            y = t.cm[n][ok]
            row = {"tier": MAP[n].tier, "sd": float(y.std())}
            for model in MODELS:
                err = cross_validate(model, t.height_cm[ok], t.weight_kg[ok], y) - y
                row[model] = summarise(err, n) | {"black": summarise(err[black], n)}
            out[sex]["measures"][n] = row
    return out


def on_synthetic(train: dict, heldout: dict) -> dict:
    """The same models fitted on the training set's subjects and scored on the held-out set (the benchmark's subjects)."""
    out: dict = {}
    for sex, h in heldout.items():
        t = train[sex]
        out[sex] = {"n": h.n, "n_train": t.n, "measures": {}}
        for n in TEMPLATES[sex]:
            row = {"sd": float(h.cm[n].std())}
            for model in MODELS:
                pred = fit_predict(model, (t.height_cm, t.weight_kg, t.cm[n]), (h.height_cm, h.weight_kg))
                row[model] = summarise(pred - h.cm[n], n)
            out[sex]["measures"][n] = row
    return out


def on_mendeley(tables: dict) -> dict:
    """The height-only models on the screened Mendeley adults (it has no weight), for the measures carrying a label."""
    out: dict = {}
    for sex, t in tables.items():
        out[sex] = {"n": int(t.n), "measures": {}}
        zero = np.zeros(t.n)
        for n, y in t.cm.items():
            if n not in TEMPLATES[sex]:
                continue
            row = {"sd": float(y.std())}
            for model in ("sex_mean", "height"):
                row[model] = summarise(cross_validate(model, t.height_cm, zero, y) - y, n)
            out[sex]["measures"][n] = row
    return out
