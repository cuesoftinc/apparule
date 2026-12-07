"""The numbers of C from the saved fits: errors against ANSUR with 95% intervals (bootstrap over subjects), convergence of the search, the pose and
sleeve checks on the same bodies, the navel against the natural waist on one mesh, group effects controlled for weight, and the ANSUR segment figures.

Every error is mesh minus ANSUR, in cm. A sample weight is a subject's stratum population share over its share of the sample, so a weighted figure
estimates the population's and the sample's over-sampled tails do not count more than their share.
"""

import json
from pathlib import Path

import numpy as np

from dataset_validation.ansur import Table
from dataset_validation.fit import BATCH, FREE, RACE_AXES, RUNS
from dataset_validation.measure_map import EXTRA, MAP, fit_names, scored_names, target_of

BOOT = 2000
SEED = 20261206
POSES = ("down", "a45")  # ANSUR's posture first; the capture guide's pose
# the unfitted mesh measures scored against an ANSUR column: name -> (column's template name, where it is read)
OUTPUTS = {"sleeve_outseam": "sleeve_length", "knee_above": "knee"}
POSE_MEASURES = {
    "women": ("bust", "shoulder", "sleeve_length", "sleeve_outseam", "sleeve_width", "waist_navel"),
    "men": ("chest", "shoulder", "sleeve_length", "sleeve_outseam", "biceps", "waist_navel"),
}


def boot_indices(n: int, seed: int = SEED, b: int = BOOT) -> np.ndarray:
    return np.random.default_rng(seed).integers(0, n, (b, n))


def interval(x: np.ndarray) -> list[float]:
    return [float(v) for v in np.percentile(x, [2.5, 97.5])]


def weighted_stat(values: np.ndarray, w: np.ndarray, idx: np.ndarray) -> dict:
    """The weighted mean of `values`, with its 95% interval over subjects."""
    point = float((values * w).sum() / w.sum())
    draws = (values[idx] * w[idx]).sum(axis=1) / w[idx].sum(axis=1)
    return {"value": point, "ci": interval(draws)}


def verdict(mae_ci: list[float], target: float) -> str:
    """`meets` when the whole interval is at or under the target, `misses` when it is wholly above, else `unresolved`."""
    if mae_ci[1] <= target:
        return "meets"
    if mae_ci[0] > target:
        return "misses"
    return "unresolved"


def reading(r: dict, pose: str) -> dict | None:
    """A subject's taped fitted body on one pose, or None when that pose could not be read."""
    f = r["final"]
    return None if f is None else f[pose]


def read_runs(out: Path, run_name: str, sex: str) -> dict[int, dict]:
    path = out / f"fit_{run_name}_{sex}.jsonl"
    return {r["row"]: r for r in map(json.loads, path.read_text(encoding="utf-8").splitlines())}


def ols_effect(y: np.ndarray, columns: list[np.ndarray], group: np.ndarray, idx: np.ndarray) -> dict:
    """The coefficient on `group` (0/1) in a least-squares fit of y on a constant, the columns and the group, with its 95% interval over subjects."""
    x = np.column_stack([np.ones(len(y)), *columns, group.astype(float)])

    def coef(rows: np.ndarray) -> float:
        beta, *_ = np.linalg.lstsq(x[rows], y[rows], rcond=None)
        return float(beta[-1])

    draws = np.array([coef(r) for r in idx[:500]])
    return {"value": coef(np.arange(len(y))), "ci": interval(draws)}


def group_effect(y: np.ndarray, weight_kg: np.ndarray, height_cm: np.ndarray, black: np.ndarray, seed: int = SEED) -> dict:
    """Black against other subjects on y, without and with weight and height held fixed; n of each group."""
    idx = boot_indices(len(y), seed, 500)
    return {
        "n_black": int(black.sum()),
        "n_other": int((~black).sum()),
        "raw": ols_effect(y, [], black, idx),
        "controlled": ols_effect(y, [height_cm, weight_kg], black, idx),
    }


def summarise_fit(tables: dict[str, Table], sample: dict, out: Path, runs: tuple[str, ...] = tuple(RUNS)) -> dict:
    result: dict = {"sample": {s: {"n": len(v["rows"])} for s, v in sample.items()}, "runs": {}, "boot": BOOT, "tolerance_note": "weighted MAE, 95% interval over subjects"}
    for run_name in runs:
        space, which, pose_deg = RUNS[run_name]
        result["runs"][run_name] = {"pose_deg": pose_deg, "space": space}
        for sex, t in tables.items():
            rows = read_runs(out, run_name, sex)
            idx_rows = np.array(sample[sex]["rows"])
            w_all = np.array(sample[sex]["weights"])
            fitted = set(fit_names(sex, which))
            usable = np.array([rows[int(i)]["fit"] is not None and rows[int(i)]["final"] is not None for i in idx_rows])
            keep = idx_rows[usable]
            w = w_all[usable]
            n = len(keep)
            boot = boot_indices(n)
            black = t.race[keep] == 2
            res = [rows[int(i)] for i in keep]
            failed = {pose: int(sum(reading(r, pose) is None for r in res)) for pose in POSES}

            def series(pose: str, name: str) -> np.ndarray:
                """Mesh minus ANSUR for every kept subject on one pose; nan where the tape could not read that pose."""
                place, key = ("extra", name) if name in OUTPUTS else ("cm", name)
                mesh = np.array([np.nan if reading(r, pose) is None else reading(r, pose)[place][key] for r in res])  # noqa: B023
                return mesh - t.cm[OUTPUTS.get(name, name)][keep]  # noqa: B023

            per: dict = {}
            names = list(scored_names(sex)) + list(OUTPUTS)
            for name in names:
                tier = MAP[name].tier if name in MAP else EXTRA[name].tier if name in EXTRA else "output"
                entry = {"tier": tier, "fitted": name in fitted, "n": n, "target": target_of(OUTPUTS.get(name, name))}
                for pose in POSES:
                    err = series(pose, name)
                    good = np.isfinite(err)
                    a = np.abs(err)
                    mae = weighted_stat(np.nan_to_num(a), w * good, boot)
                    bias = weighted_stat(np.nan_to_num(err), w * good, boot)
                    entry[pose] = {
                        "mae": mae["value"],
                        "mae_ci": mae["ci"],
                        "bias": bias["value"],
                        "bias_ci": bias["ci"],
                        "mae_unweighted": float(np.nanmean(a)),
                        "p90": float(np.nanpercentile(a, 90)),
                        "sd": float(np.nanstd(err)),
                        "within_target": float((w * good * (np.nan_to_num(a, nan=1e9) <= entry["target"])).sum() / (w * good).sum()),
                        "n_valid": int(good.sum()),
                    }
                entry["tape_sd"] = float(np.std(t.cm[OUTPUTS.get(name, name)][keep]))
                entry["verdict"] = verdict(entry["down"]["mae_ci"], entry["target"])
                entry["verdict_a45"] = verdict(entry["a45"]["mae_ci"], entry["target"])
                per[name] = entry
            # races: the Black subjects' bias on the primary pose, raw and with height and weight held fixed
            effects = {}
            for name in names:
                y = series("down", name)
                g = np.isfinite(y)
                effects[name] = group_effect(y[g], t.weight_kg[keep][g], t.height_cm[keep][g], black[g])
            # convergence of the search
            fits = [r["fit"] for r in res]
            first = [min(f["starts_cost"][:BATCH]) for f in fits]
            best = [f["cost"] for f in fits]
            gaps = [f["gap_to_second"] for f in fits if f["gap_to_second"] is not None]
            spread = [(max(f["starts_cost"]) - min(f["starts_cost"])) / min(f["starts_cost"]) for f in fits if len(f["starts_cost"]) > 1]
            gain = [(a - b) / a for a, b in zip(first, best, strict=True)]
            offsets = {}
            for label, fn in (
                ("navel_minus_natural_waist_girth_cm", lambda d: d["cm"]["waist_navel"] - d["cm"]["waist"]),
                ("navel_minus_waist_level_cm", lambda d: d["extra"]["navel_height"] - d["extra"]["waist_height"]),
                ("knee_above_minus_knee_girth_cm", lambda d: d["extra"]["knee_above"] - d["cm"]["knee"]),
                ("sleeve_surface_minus_chord_cm", lambda d: d["extra"]["sleeve_outseam"] - d["cm"]["sleeve_length"]),
            ):
                v = np.array([np.nan if reading(r, "down") is None else fn(reading(r, "down")) for r in res])
                g = np.isfinite(v)
                s = weighted_stat(np.nan_to_num(v), w * g, boot)
                offsets[label] = {
                    "mean": s["value"],
                    "ci": s["ci"],
                    "p10": float(np.nanpercentile(v, 10)),
                    "p90": float(np.nanpercentile(v, 90)),
                    "sd": float(np.nanstd(v)),
                    "n": int(g.sum()),
                }
            pose = {}
            for name in POSE_MEASURES[sex]:
                d = series("a45", name) - series("down", name)  # the ANSUR value cancels
                g = np.isfinite(d)
                s = weighted_stat(np.nan_to_num(d), w * g, boot)
                pose[name] = {"a45_minus_down": s["value"], "ci": s["ci"], "sd": float(np.nanstd(d)), "max_abs": float(np.nanmax(np.abs(d))), "n": int(g.sum())}
            result["runs"][run_name][sex] = {
                "n": int(len(idx_rows)),
                "n_fitted": n,
                "tape_failed": int((~usable).sum()),
                "pose_unread": failed,
                "converged_share": float(np.mean([f["converged"] for f in fits])),
                "starts_median": float(np.median([len(f["starts_cost"]) for f in fits])),
                "starts_max": int(max(len(f["starts_cost"]) for f in fits)),
                "skipped_starts_mean": float(np.mean([f["skipped_starts"] for f in fits])),
                "cost_median": float(np.median(best)),
                "gap_to_second_median": float(np.median(gaps)) if gaps else None,
                "gap_to_second_p90": float(np.percentile(gaps, 90)) if gaps else None,
                "gap_within_tolerance": float(np.mean(np.array(gaps) <= 0.03)) if gaps else None,
                "start_spread_median": float(np.median(spread)) if spread else None,
                "first_batch_to_final_gain_median": float(np.median(gain)),
                "first_batch_to_final_gain_p90": float(np.percentile(gain, 90)),
                "fit_at_bounds": float(np.mean([bool(set(f["at_bounds"]) - RACE_AXES) for f in fits])),
                "bound_share": {k: float(np.mean([k in f["at_bounds"] for f in fits])) for k in FREE[sex] if k not in RACE_AXES},
                "seconds_per_fit": float(np.mean([r["seconds"] for r in res])),
                "measures": per,
                "offsets": offsets,
                "pose": pose,
                "groups": effects,
                "unread_bmi": [float(t.bmi[int(i)]) for i in idx_rows[~usable]],
            }
    return result


def ansur_segments(tables: dict[str, Table]) -> dict:
    """ANSUR's own arm segments: acromion to radiale plus radiale to stylion against the sleeve outseam, cm (median and the subject-wise difference)."""
    out = {}
    for sex, t in tables.items():
        s = t.segments
        ok = np.isfinite(s["acromionradialelength"]) & np.isfinite(s["radialestylionlength"]) & np.isfinite(s["sleeveoutseam"])
        total = s["acromionradialelength"][ok] + s["radialestylionlength"][ok]
        diff = total - s["sleeveoutseam"][ok]
        idx = boot_indices(int(ok.sum()), SEED, 500)
        out[sex] = {
            "n": int(ok.sum()),
            "acromion_radiale_median": float(np.median(s["acromionradialelength"][ok])),
            "radiale_stylion_median": float(np.median(s["radialestylionlength"][ok])),
            "segments_sum_median": float(np.median(total)),
            "outseam_median": float(np.median(s["sleeveoutseam"][ok])),
            "sum_minus_outseam_mean": float(diff.mean()),
            "sum_minus_outseam_ci": interval(diff[idx].mean(axis=1)),
        }
    return out


# -- the prior's side -----------------------------------------------------------------------------------------------


def fit_vs_prior(tables: dict[str, Table], sample: dict, fit: dict, run_name: str = "all_matched") -> dict:
    """The prior's weighted MAE on the same subjects the fit was scored on (the sample, its weights, the subjects whose fit was read),
    for the models height, height and measured weight, height and self-reported weight."""
    from dataset_validation import prior

    out: dict = {}
    for sex, t in tables.items():
        ok, errors = prior.cv_errors(t, sex)
        position = {int(r): k for k, r in enumerate(np.flatnonzero(ok))}
        rows = np.array(sample[sex]["rows"])
        w_all = np.array(sample[sex]["weights"])
        have = np.array([int(r) in position for r in rows])
        rows, w = rows[have], w_all[have]
        boot = boot_indices(len(rows))
        out[sex] = {"n": int(len(rows)), "measures": {}}
        for n, errs in errors.items():
            entry = {}
            for model in ("sex_mean", "height", "height_weight", "height_weight_self"):
                e = np.abs(errs[model][[position[int(r)] for r in rows]])
                s = weighted_stat(e, w, boot)
                entry[model] = {"mae": s["value"], "ci": s["ci"]}
            out[sex]["measures"][n] = entry
    return out


def weight_ranges(prior_result: dict) -> dict:
    """Per sex and model: the range of the held-out MAE over every circumference and every length scored, with the measures at the ends."""
    from benchmark.fields import CIRCUMFERENCES

    out: dict = {}
    for sex, d in prior_result["ansur"].items():
        out[sex] = {}
        for model in ("height", "height_weight", "height_weight_self", *(m for m in ("height_typed", "height_weight_typed") if m in next(iter(d["measures"].values())))):
            for group, test in (
                ("girths", lambda n: n in CIRCUMFERENCES or n == "waist_navel"),
                ("lengths", lambda n: not (n in CIRCUMFERENCES or n == "waist_navel") and n != "shoulder"),
            ):
                vals = {n: r[model]["mae"] for n, r in d["measures"].items() if test(n)}
                lo, hi = min(vals, key=vals.get), max(vals, key=vals.get)
                out[sex][f"{model}:{group}"] = {"min": [lo, vals[lo]], "max": [hi, vals[hi]]}
    return out


def race_prior(tables: dict[str, Table]) -> dict:
    """The Black against other subjects' difference on every scored measure, without and with weight and height held fixed (least squares, 95% interval over subjects)."""
    out: dict = {}
    for sex, t in tables.items():
        ok = t.complete(scored_names(sex))
        black = (t.race == 2)[ok]
        out[sex] = {}
        for n in scored_names(sex):
            out[sex][n] = group_effect(t.cm[n][ok], t.weight_kg[ok], t.height_cm[ok], black)
    return out


DROPS = {
    # name: (the real column's template name, the synthetic levels it is taken between)
    "navel_to_ankle": ("skirt_length", ("navel", "ankle")),
    "crotch_to_ankle": ("trouser_inseam", ("crotch", "ankle")),
    "neck_to_crotch": ("top_length", ("neck_base", "crotch")),
    "knee_to_ankle": ("shin", ("knee", "ankle")),
}
MESH_OWN = {"navel_to_ankle": "skirt_length", "crotch_to_ankle": "trouser_inseam", "neck_to_crotch": "top_length", "knee_to_ankle": "shin"}


def length_spread(real: dict[str, Table], train: dict) -> dict:
    """Height-only held-out MAE of each vertical drop on the real bodies and on the synthetic ones taken between the same landmark heights (levels.py),
    beside the mesh's own definition of the same measure where the template has it, and the direct lengths (shoulder, sleeve)."""
    from dataset_validation import prior

    out: dict = {}
    for sex, t in real.items():
        s = train[sex]
        rows: dict = {}

        def cv(height: np.ndarray, y: np.ndarray) -> float:
            good = np.isfinite(y) & np.isfinite(height)
            return float(np.abs(prior.cross_validate("height", height[good], np.zeros(int(good.sum())), y[good]) - y[good]).mean())

        for name, (column, (a, b)) in DROPS.items():
            drop = s.levels[a] - s.levels[b]
            entry = {
                "real": cv(t.height_cm, t.cm[column]),
                "synthetic_same_landmarks": cv(s.height_cm, drop),
                "synthetic_mesh_definition": cv(s.height_cm, s.cm[MESH_OWN[name]]) if MESH_OWN[name] in s.cm else None,
            }
            rows[name] = entry
        for direct in ("shoulder", "sleeve_length"):  # the direct lengths: the mesh's definition is ANSUR's, so no landmark difference enters
            rows[direct] = {"real": cv(t.height_cm, t.cm[direct]), "synthetic_same_landmarks": None, "synthetic_mesh_definition": cv(s.height_cm, s.cm[direct])}
        out[sex] = rows
    return out
