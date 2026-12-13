"""Round 2 of the real-people validation: the estimator scored on a fixed held-out half of the ANSUR II stand-ins, tuned only on the other half.

The stand-ins are Anny bodies fitted to real soldiers' own tape and rendered (docs/measurement/dataset-validation.md, section E), refitted
under today's tape (`dataset_validation.run refit`). Each stratum of the fit's sample (height tercile by BMI band, 12 subjects) is split in
two by a fixed seed: `score` decides nothing, `tune` is where anything fitted to real people is fitted, and it is kept only when it gains
there and costs nothing measurable on synthetic held-out captures. The synthetic held-out sets are scored against their arms-down truth.

    predict  --model DIR --features NPZ --set SET_DIR --heights exact self --out FILE.jsonl [--workers 4]
    compare  --ansur DIR --fits FIT_DIR --sets DIR --pred DIR --models TAG=DIR ... [--before FILE --before-synth DIR --full-tag TAG ...] --out RESULTS.json
    tune     RESULTS.json --tag TAG --model DIR          the kept routes and the typed weight's gate into the model's meta
    tables   RESULTS.json --steps LABEL=TAG:VARIANT ... --out FILE.md

`predict` reads cached photo features (anny_fit.dataset on the set) and runs the learned part and the arms-down tape of the fitted body for
every capture: no detection and no refinement, so its refusals are the envelope and the ensemble agreement only (the full pipeline also
refuses a body the refinement cannot pose, `poor_fit`). Run from api/segmentation; needs torch and anny for `predict`.
"""

import argparse
import json
import multiprocessing as mp
import sys
import time
from pathlib import Path

import numpy as np

from benchmark.fields import ALL_NAMES, TEMPLATES, target_cm
from dataset_validation.analysis import interval, verdict
from dataset_validation.ansur import Table, load
from dataset_validation.fit import STRATA_BMI, STRATA_HEIGHT
from dataset_validation.measure_map import DIRECT, MAP, kind_of, scored_names, target_of
from dataset_validation.photos import BOOT, SEED, matched, prior_guess

SPLIT_SEED = 20261208
SPLITS = ("score", "tune")
SOURCES = ("direct", "mesh", "mean")


# ---- the split ---------------------------------------------------------------------------------------------------------------------------


def strata(t: Table, sex: str) -> dict[int, tuple[int, int]]:
    """Every complete row's stratum (BMI band, height tercile), cut exactly as fit.stratified_sample cuts the sample."""
    ok = np.flatnonzero(t.complete(scored_names(sex)))
    bmi, height = t.bmi[ok], t.height_cm[ok]
    b = np.digitize(bmi, np.percentile(bmi, STRATA_BMI))
    h = np.digitize(height, np.percentile(height, [100 / 3, 200 / 3]))
    return {int(r): (int(x), int(y)) for r, x, y in zip(ok, b, h, strict=True)}


def split(tables: dict[str, Table], sample: dict) -> dict[str, dict[str, set[int]]]:
    """The fit's sampled rows of each sex in two fixed halves per stratum: {split: {sex: rows}}. An odd stratum gives `score` the extra subject."""
    out: dict[str, dict[str, set[int]]] = {s: {} for s in SPLITS}
    for k, (sex, t) in enumerate(tables.items()):
        cell = strata(t, sex)
        groups: dict[tuple[int, int], list[int]] = {}
        for r in sample[sex]["rows"]:
            groups.setdefault(cell[int(r)], []).append(int(r))
        out["score"][sex], out["tune"][sex] = set(), set()
        for (b, h), rows in sorted(groups.items()):
            rows = sorted(rows)
            order = np.random.default_rng([SPLIT_SEED, k, b, h]).permutation(len(rows))
            n_score = (len(rows) + 1) // 2
            out["score"][sex] |= {rows[i] for i in order[:n_score]}
            out["tune"][sex] |= {rows[i] for i in order[n_score:]}
    assert all(len(b) * STRATA_HEIGHT * (len(STRATA_BMI) + 1) > 0 for b in out["score"].values())
    return out


def row_of(subject_id: str) -> int:
    return int(subject_id.rsplit("_", 1)[1])


# ---- predict ---------------------------------------------------------------------------------------------------------------------------

_W: dict = {}


def _init() -> None:
    import torch

    torch.set_num_threads(1)
    from anny_fit.body import BodyBuilder

    _W["builder"] = BodyBuilder()


def _tape(job: dict) -> dict:
    from anny_fit.tape import build_shape, tape_measure

    builder = _W["builder"]
    try:
        shape = builder.shape(job["sex"], job["fitted"], job["height_cm"])
        taped = tape_measure(builder.model, build_shape(builder.model, shape, job["height_cm"] / 100.0), job["sex"])
    except Exception as e:  # recorded, never the end of the run
        return {"key": job["key"], "mesh": {}, "error": f"{type(e).__name__}: {e}"}
    return {"key": job["key"], "mesh": taped}


def heights_of(truth: dict, subject_id: str, mode: str, offset: dict[str, float] | None = None) -> float:
    """The height an estimator is given: the stature (`exact`), the height the soldier reported (`self`), that height less the sex's mean
    over-report (`self_corrected`, `offset` per sex), the benchmark's typed height (`typed`) or that less the same offset (`typed_corrected`)."""
    if mode == "exact":
        return float(truth["height_cm"])
    if mode == "self":
        return float(truth["meta"]["height_self_cm"])
    if mode == "self_corrected":
        return float(truth["meta"]["height_self_cm"]) - (offset or {})[truth["sex"]]
    from benchmark.run import typed_height

    typed = typed_height(subject_id, float(truth["height_cm"]))
    return typed - (offset or {})[truth["sex"]] if mode == "typed_corrected" else typed


def predict(model_dir: Path, features: Path, set_dir: Path, heights: tuple[str, ...], workers: int, offset: dict[str, float] | None = None) -> list[dict]:
    """The learned part and the arms-down tape for every capture at every height."""
    from anny_fit.dataset import SEXES, Arrays
    from anny_fit.envelope import Envelope
    from anny_fit.estimate import capture_agreement
    from anny_fit.features import to_cm
    from anny_fit.regress import MLPEnsemble

    # the model's parts read directly, so a model trained on the old front-pose truth can be scored too (AnnyFit refuses to load it)
    meta = json.loads((model_dir / "meta.json").read_text(encoding="utf-8"))
    net, envelope = MLPEnsemble.load(model_dir / "net.npz"), Envelope.load(model_dir / "envelope.npz", meta["envelope"])
    arrays = Arrays.load(features)
    truths = {a: json.loads((set_dir / a / "truth.json").read_text(encoding="utf-8")) for a in arrays.ids}
    k = len(ALL_NAMES)
    records, jobs = [], []
    for mode in heights:
        h = np.array([heights_of(truths[i], i, mode, offset) for i in arrays.ids])
        x = np.concatenate([to_cm(arrays.raw, h), arrays.sex[:, None].astype(float)], axis=1)
        members = net.predict_members(x)
        mean, sd = members.mean(axis=0), members.std(axis=0)
        names = meta["outputs"]
        for i, sid in enumerate(arrays.ids):
            sex = SEXES[int(arrays.sex[i])]
            by_name = dict(zip(names, mean[i], strict=True))
            direct = {n: float(by_name[n]) for n in TEMPLATES[sex]}
            spread = {n: float(sd[i, j]) for j, n in enumerate(ALL_NAMES[:k])}
            agreement = capture_agreement(spread, TEMPLATES[sex])
            refused = envelope.check(arrays.raw[i]) or ("low_confidence" if agreement < meta["confidence_floor"] else None)
            fitted = {n: float(by_name[n]) for n in names[k:]}
            key = f"{sid}|{mode}"
            records.append(
                {
                    "key": key,
                    "id": sid,
                    "sex": sex,
                    "heights": mode,
                    "height_cm": float(h[i]),
                    "direct": direct,
                    "spread": spread,
                    "agreement": agreement,
                    "refused": refused,
                    "fitted": fitted,
                }
            )
            jobs.append({"key": key, "sex": sex, "fitted": fitted, "height_cm": float(h[i])})
    started = time.time()
    taped: dict[str, dict] = {}
    with mp.get_context("spawn").Pool(workers, _init) as pool:
        for n, res in enumerate(pool.imap_unordered(_tape, jobs, chunksize=4), 1):
            taped[res["key"]] = res
            if n % 100 == 0 or n == len(jobs):
                print(f"taped {n}/{len(jobs)} {time.time() - started:.0f} s", flush=True)
    for r in records:
        r["mesh"] = taped[r["key"]]["mesh"]
        if not r["mesh"] and not r["refused"]:
            r["refused"] = "body_unreadable"
    return records


# ---- the answer a source map gives -------------------------------------------------------------------------------------------------------


def answer(record: dict, source: dict[str, str]) -> dict[str, float]:
    """The template's measures of one capture under a per-measure route (direct, the arms-down tape, or their mean); {} when refused."""
    if record.get("refused"):
        return {}
    out = {}
    for n in TEMPLATES[record["sex"]]:
        d, m = record["direct"].get(n), record["mesh"].get(n)
        want = source.get(n, "direct")
        if want == "mesh" and m is not None:
            out[n] = m
        elif want == "mean" and m is not None:
            out[n] = (d + m) / 2
        else:
            out[n] = d
    return out


def as_estimates(records: list[dict], source: dict[str, str]) -> list[dict]:
    """Records in the shape dataset_validation.photos writes (status, cm), so the pipeline's own records and these score alike."""
    out = []
    for r in records:
        cm = answer(r, source)
        out.append({"id": r["id"], "sex": r["sex"], "heights": r["heights"], "status": "measured" if cm else "refused", "refusal": r.get("refused"), "cm": cm})
    return out


# ---- the typed weight ------------------------------------------------------------------------------------------------------------------
# A typed weight never changes a number. It decides which girths are given: a girth whose ANSUR tape is taped the way the mesh tapes it
# (measure_map tier `direct`) is released only where, on the tune half, the photo reading beats the height-and-weight guess by MARGIN_CM;
# and a person's girth is withheld ("could not be measured well") when the reading lies more than GATE_SIGMAS of the guess's own spread
# from the guess. A proxy girth is never gated: the guess is fitted to ANSUR's definition, not the mesh's, so it would win by definition.
# One gate is fitted, on the reported height and weight (what a customer types), and the same gate is used whatever height is given.

GATE_SIGMAS = 3.0
MARGIN_CM = 0.05  # a change bought on the tune half must gain at least this there


def gated_names(sex: str) -> tuple[str, ...]:
    """The girths the gate decides: matched, direct-definition circumferences of the template."""
    return tuple(n for n in matched(sex) if MAP[n].tier == DIRECT and kind_of(n) == "circumference")


def guess_model(tables: dict[str, Table], exclude: dict[str, set[int]], mode: str) -> dict:
    """Least squares per sex and measure of the tape on height and weight (prior.design `height_weight`), fitted on every ANSUR subject
    outside `exclude` (the stand-ins of both halves): measured stature and weight (`exact`) or the reported ones (`self`, what a customer types).
    Returns {sex: {measure: {"beta": [...], "sd": residual sd}}}."""
    from dataset_validation.prior import design

    out: dict = {}
    for sex, t in tables.items():
        h, w = (t.height_cm, t.weight_kg) if mode == "exact" else (t.height_self_cm, t.weight_self_kg)
        keep = np.ones(t.n, dtype=bool)
        keep[list(exclude[sex])] = False
        out[sex] = {}
        for n in matched(sex):
            ok = keep & np.isfinite(t.cm[n]) & np.isfinite(h) & np.isfinite(w)
            x = design("height_weight", h[ok], w[ok])
            beta, *_ = np.linalg.lstsq(x, t.cm[n][ok], rcond=None)
            out[sex][n] = {"beta": [float(b) for b in beta], "sd": float(np.std(t.cm[n][ok] - x @ beta))}
    return out


def guess_value(model: dict, sex: str, name: str, height_cm: float, weight_kg: float) -> float:
    from dataset_validation.prior import design

    return float((design("height_weight", np.array([height_cm]), np.array([weight_kg])) @ np.array(model[sex][name]["beta"]))[0])


def inputs_of(truth: dict, mode: str) -> tuple[float, float]:
    """The height and weight a capture is given: measured (`exact`) or reported (`self`)."""
    m = truth["meta"]
    return (float(truth["height_cm"]), float(m["weight_kg"])) if mode == "exact" else (float(m["height_self_cm"]), float(m["weight_self_kg"]))


def fit_gate(estimates: list[dict], truths: dict[str, dict], ids: set[str], model: dict, mode: str = "self") -> dict:
    """On the tune half, at the height and weight of `mode` (reported: what a customer types): per sex and gated girth the tune MAE of the
    photo reading and of the guess, and whether the girth is released. The format is the one anny_fit.estimate.gated reads (`weight_gate`)."""
    rules: dict = {}
    for sex in TEMPLATES:
        rules[sex] = {}
        recs = [r for r in estimates if r["heights"] == mode and r["sex"] == sex and r["id"] in ids and r["status"] == "measured"]
        for n in gated_names(sex):
            rows = [r for r in recs if n in r["cm"]]
            if len(rows) < 10:
                continue
            w = np.array([truths[r["id"]]["meta"]["sample_weight"] for r in rows])
            p = np.array([r["cm"][n] for r in rows])
            t = np.array([truths[r["id"]]["meta"]["ansur_cm"][n] for r in rows])
            g = np.array([guess_value(model, sex, n, *inputs_of(truths[r["id"]], mode)) for r in rows])
            mae_p, mae_g = (float((w * np.abs(x - t)).sum() / w.sum()) for x in (p, g))
            rules[sex][n] = model[sex][n] | {"release": bool(mae_p <= mae_g - MARGIN_CM), "tune_mae_photo": round(mae_p, 3), "tune_mae_guess": round(mae_g, 3)}
    return {"sigmas": GATE_SIGMAS, "inputs": "reported height and weight" if mode == "self" else "measured stature and weight", "rules": rules}


def apply_gate(estimates: list[dict], truths: dict[str, dict], gate: dict, mode: str) -> list[dict]:
    """The estimates of one height mode with the typed weight of that mode (measured with the measured height, reported with the
    reported one), through the estimator's own gate (anny_fit.estimate.gated)."""
    from anny_fit.estimate import gated

    out = []
    for r in estimates:
        if r["heights"] != mode:
            continue
        if r["status"] != "measured":
            out.append(r)
            continue
        cm, withheld = gated(r["cm"], r["sex"], *inputs_of(truths[r["id"]], mode), gate)
        out.append(r | {"cm": cm, "withheld": withheld})
    return out


# ---- routes tuned on real people -----------------------------------------------------------------------------------------------------------


def synthetic_mae(meta: dict, name: str, route: str) -> float:
    """The route's MAE on the model's own held-out training captures (typed heights; anny_fit/train.py), nan when not recorded."""
    rec = meta.get("heldout_mae_cm", {}).get(name, {})
    return float(rec.get("direct_typed" if route == "direct" else route, float("nan")))


def tune_routes(records: list[dict], truths: dict[str, dict], ids: set[str], base: dict[str, str], meta: dict | None = None, margin: float = MARGIN_CM) -> dict[str, dict]:
    """Per measure, the route (direct, arms-down tape or their mean) with the lowest weighted MAE against the real tape on the tune half,
    both heights and both sexes pooled. The base route is kept unless another beats it there by `margin` cm and, on the model's own held-out
    training captures (synthetic, never a benchmark set), is no worse than the base route by more than `margin`: so a route bought on real
    people costs nothing measurable on synthetic bodies. Returns {measure: {route, base, tune_mae by route, synthetic_mae by route}}."""
    out: dict[str, dict] = {}
    names = sorted({n for sex in TEMPLATES for n in matched(sex) if MAP[n].tier == DIRECT})  # a proxy's tape is another definition: never tuned to it
    for n in names:
        maes = {}
        for route in SOURCES:
            err, wts = [], []
            for r in records:
                if r["id"] not in ids or r.get("refused") or n not in TEMPLATES[r["sex"]]:
                    continue
                v = answer(r, {n: route}).get(n)
                t = truths[r["id"]]
                if v is None or n not in t["meta"]["ansur_cm"]:
                    continue
                err.append(abs(v - t["meta"]["ansur_cm"][n]))
                wts.append(t["meta"]["sample_weight"])
            maes[route] = float(np.dot(err, wts) / np.sum(wts)) if wts else float("nan")
        keep = base.get(n, "direct")
        synth = {route: synthetic_mae(meta or {}, n, route) for route in SOURCES}
        allowed = [r for r in SOURCES if r == keep or not (synth[r] > synth[keep] + margin)]  # nan (not recorded) never blocks
        best = min(allowed, key=lambda r: maes[r])
        out[n] = {
            "route": best if maes[best] < maes[keep] - margin else keep,
            "base": keep,
            "tune_mae": {k: round(v, 3) for k, v in maes.items()},
            "synthetic_mae": {k: round(v, 3) for k, v in synth.items()},
        }
    return out


# ---- scoring -----------------------------------------------------------------------------------------------------------------------------


def score(err: np.ndarray, w: np.ndarray, target: float) -> dict:
    """MAE and bias with 95% intervals over subjects (weighted bootstrap), the share within the target and the verdict."""
    idx = np.random.default_rng(SEED).integers(0, len(err), (BOOT, len(err)))
    a = np.abs(err)

    def stat(v: np.ndarray) -> dict:
        draws = (v[idx] * w[idx]).sum(axis=1) / w[idx].sum(axis=1)
        return {"value": float((v * w).sum() / w.sum()), "ci": interval(draws)}

    mae = stat(a)
    return {"n": int(len(err)), "mae": mae, "bias": stat(err), "within_target": float((w * (a <= target)).sum() / w.sum()), "target": target, "verdict": verdict(mae["ci"], target)}


def standin_down(fit_dir: Path, run: str) -> dict[str, dict[str, float]]:
    """Each stand-in body's own tape with the arms hanging (the oracle fit's `final.down`), by subject id."""
    out = {}
    for sex in TEMPLATES:
        for line in (fit_dir / f"fit_{run}_{sex}.jsonl").read_text(encoding="utf-8").splitlines():
            r = json.loads(line)
            if r.get("final") and r["final"].get("down"):
                out[f"ansur_{sex}_{r['row']:04d}"] = r["final"]["down"]["cm"]
    return out


def score_ansur(estimates: dict[str, list[dict]], truths: dict[str, dict], tables: dict[str, Table], ids: set[str], mesh_down: dict[str, dict[str, float]]) -> dict:
    """Per estimator, height and sex, on the given subjects: coverage and per matched measure the error against the tape, against the
    stand-in's own arms-down tape (the photo reading), and the height-and-weight guess on the same subjects."""
    guess = prior_guess(tables, truths)
    out: dict = {"subjects": {s: sum(truths[i]["sex"] == s for i in ids) for s in TEMPLATES}, "estimators": {}}
    for label, records in estimates.items():
        per: dict = {}
        for mode in sorted({r["heights"] for r in records}):
            for sex in TEMPLATES:
                recs = [r for r in records if r["heights"] == mode and r["sex"] == sex and r["id"] in ids]
                if not recs:
                    continue
                answered = [r for r in recs if r["status"] == "measured"]
                refused: dict[str, int] = {}
                for r in recs:
                    if r["status"] != "measured":
                        why = r.get("refusal") or (r.get("qc") or {}).get("code") or r.get("error", "error")
                        refused[why] = refused.get(why, 0) + 1
                block = {"subjects": len(recs), "answered": len(answered), "refused": refused, "measures": {}}
                gmode = "exact" if mode == "exact" else "self"
                for n in matched(sex):
                    rows = [r for r in answered if n in r["cm"]]
                    if len(rows) < 2:
                        continue
                    t = [truths[r["id"]] for r in rows]
                    w = np.array([x["meta"]["sample_weight"] for x in t])
                    est = np.array([r["cm"][n] for r in rows])
                    tape = np.array([x["meta"]["ansur_cm"][n] for x in t])
                    prior = np.array([guess[gmode][r["id"]][n] for r in rows])
                    target = target_of(n)
                    m = {"tier": MAP[n].tier, "estimate_vs_tape": score(est - tape, w, target), "guess_vs_tape": score(prior - tape, w, target)}
                    down = [mesh_down.get(r["id"], {}).get(n) for r in rows]
                    if all(v is not None for v in down):
                        m["estimate_vs_standin"] = score(est - np.array(down), w, target)
                        m["standin_vs_tape"] = score(np.array(down) - tape, w, target)
                    block["measures"][n] = m
                per[f"{mode}/{sex}"] = block
        out["estimators"][label] = per
    return out


def read_subjects_csv(path: Path) -> list[dict]:
    """A benchmark subjects.csv (benchmark/run.py) as estimate records: one per subject, measures with no estimate left out."""
    import csv

    by: dict[str, dict] = {}
    with path.open(encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            d = by.setdefault(r["subject"], {"id": r["subject"], "sex": r["sex"], "status": "measured", "cm": {}})
            if r["estimate_cm"]:
                d["cm"][r["measure"]] = float(r["estimate_cm"])
    return list(by.values())


def score_synthetic(estimates: dict[str, list[dict]], truths: dict[str, dict], truth_key: str = "measures") -> dict:
    """Per estimator, height and sex: per measure the error against the set's truth (`measures`, taped arms down, or `measures_front`)."""
    out: dict = {"subjects": {s: sum(t["sex"] == s for t in truths.values()) for s in TEMPLATES}, "estimators": {}}
    for label, records in estimates.items():
        per: dict = {}
        for mode in sorted({r.get("heights", "exact") for r in records}):
            for sex in TEMPLATES:
                recs = [r for r in records if r.get("heights", "exact") == mode and r["sex"] == sex]
                answered = [r for r in recs if r["status"] == "measured" and r["cm"]]
                block = {"subjects": out["subjects"][sex], "answered": len(answered), "measures": {}}
                for n in TEMPLATES[sex]:
                    rows = [r for r in answered if n in r["cm"]]
                    if len(rows) < 2:
                        continue
                    est = np.array([r["cm"][n] for r in rows])
                    tru = np.array([(truths[r["id"]]["meta"].get(truth_key) if truth_key != "measures" else truths[r["id"]]["measures"])[n] for r in rows])
                    block["measures"][n] = score(est - tru, np.ones(len(rows)), target_cm(n))
                per[f"{mode}/{sex}"] = block
        out["estimators"][label] = per
    return out


def changed_truth(truths: dict[str, dict], threshold: float = 0.1) -> set[str]:
    """The measures whose truth this set re-taped by more than `threshold` cm on average (meta.measures_front against measures): their
    definition changed, so an estimator built for the old truth and one built for the new are not scored on one truth."""
    diff: dict[str, list[float]] = {}
    for t in truths.values():
        old = t["meta"].get("measures_front", {})
        for n, v in t["measures"].items():
            if n in old:
                diff.setdefault(n, []).append(abs(v - old[n]))
    return {n for n, d in diff.items() if np.mean(d) > threshold}


def paired_change(before: list[dict], after: list[dict], truths: dict[str, dict]) -> dict:
    """Per height, sex and measure, on the subjects both answered, both scored against the set's truth (taped arms down, today's
    definitions): the change in MAE from `before` to `after`, with a 95% interval from a paired bootstrap over subjects; `worse` when the whole
    interval lies above zero, `better` when below. A measure whose definition changed (`changed_truth`) gets no verdict: `before` was built
    for its old truth, so it also carries the MAE of each estimator against its own truth."""
    changed = changed_truth(truths)
    out: dict = {}
    by_before = {(r.get("heights", "exact"), r["id"]): r for r in before if r["status"] == "measured" and r["cm"]}
    for r in after:
        if r["status"] != "measured" or not r["cm"]:
            continue
        b = by_before.get((r.get("heights", "exact"), r["id"]))
        if b is None:
            continue
        t = truths[r["id"]]
        key = f"{r.get('heights', 'exact')}/{r['sex']}"
        for n in TEMPLATES[r["sex"]]:
            if n in r["cm"] and n in b["cm"]:
                old_t, new_t = t["meta"]["measures_front"][n], t["measures"][n]
                out.setdefault(key, {}).setdefault(n, []).append((abs(r["cm"][n] - new_t) - abs(b["cm"][n] - new_t), abs(b["cm"][n] - old_t), abs(r["cm"][n] - new_t)))
    res: dict = {}
    for key, by_name in out.items():
        res[key] = {}
        for n, rows in by_name.items():
            d = np.array([x[0] for x in rows])
            idx = np.random.default_rng(SEED).integers(0, len(d), (BOOT, len(d)))
            ci = interval(d[idx].mean(axis=1))
            verdict = "definition changed" if n in changed else "worse" if ci[0] > 0 else "better" if ci[1] < 0 else "no clear change"
            res[key][n] = {
                "n": len(d),
                "change": float(d.mean()),
                "ci": ci,
                "verdict": verdict,
                "before_own_truth": float(np.mean([x[1] for x in rows])),
                "after_own_truth": float(np.mean([x[2] for x in rows])),
            }
    return res


# ---- the stand-ins' own biases, learnt and taken off (measured, not shipped) ---------------------------------------------------------------


def fit_offsets(estimates: list[dict], truths: dict[str, dict], ids: set[str]) -> dict[str, dict[str, float]]:
    """Per height mode and sex ("exact/women"), per matched measure: the weighted mean error of the estimate against the tape on `ids`."""
    out: dict[str, dict[str, float]] = {}
    for r in estimates:
        if r["id"] not in ids or r["status"] != "measured":
            continue
        key = f"{r['heights']}/{r['sex']}"
        t = truths[r["id"]]
        for n, v in r["cm"].items():
            if n in t["meta"]["ansur_cm"]:
                out.setdefault(key, {}).setdefault(n, []).append((v - t["meta"]["ansur_cm"][n], t["meta"]["sample_weight"]))
    return {k: {n: float(sum(e * w for e, w in rows) / sum(w for _, w in rows)) for n, rows in by.items()} for k, by in out.items()}


def take_off(estimates: list[dict], offsets: dict[str, dict[str, float]], mode_map: dict[str, str] | None = None) -> list[dict]:
    """The estimates less the offset of their height mode and sex (`mode_map` maps a set's height modes onto the offsets' own)."""
    out = []
    for r in estimates:
        mode = r.get("heights", "exact")
        off = offsets.get(f"{(mode_map or {}).get(mode, mode)}/{r['sex']}", {})
        out.append(r | {"cm": {n: v - off.get(n, 0.0) for n, v in r["cm"].items()}} if r.get("cm") else r)
    return out


def counts(block: dict, field: str = "estimate_vs_tape") -> dict[str, int]:
    out = {"meets": 0, "unresolved": 0, "misses": 0}
    for m in block["measures"].values():
        sc = m[field] if field in m else m
        out[sc["verdict"]] += 1
    return out


def cell(sc: dict) -> str:
    m = sc["mae"]
    return f"{m['value']:.2f} [{m['ci'][0]:.2f}, {m['ci'][1]:.2f}]"


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


# ---- the comparison and its tables --------------------------------------------------------------------------------------------------------
# The rule for anything fitted on the stand-ins' tune half (routes, the typed weight's gate, a correction): it is kept only when it gains
# on the tune half by MARGIN_CM and costs nothing measurable on synthetic held-out captures. The scored half decides nothing.

POSE_MEASURES = ("sleeve_length", "chest", "bust", "sleeve_width", "biceps")  # whose front-pose truth differs from the arms-down one
STANDIN = ("ansur432-r3", "all_matched_wide")  # the stand-in set's folder under --sets, and the fit run its bodies come from
SYNTHETIC = ("v2-heldout", "arms_low", "arms_high", "arms_t")


def base_routes(meta: dict) -> dict[str, str]:
    """The routes a model was trained with; a model whose truth was taped in the photo pose reads its pose measures off the arms-down tape."""
    src = dict(meta["source"])
    if meta.get("truth_pose") != "down":
        src |= {n: "mesh" for n in POSE_MEASURES}
    return src


def read_truths(folder: Path) -> dict[str, dict]:
    return {p.name: json.loads((p / "truth.json").read_text(encoding="utf-8")) for p in sorted(folder.iterdir()) if (p / "truth.json").exists()}


def mean_mae(block: dict | None, field: str = "estimate_vs_tape") -> float:
    """The unweighted mean over a block's measures of their MAE: one number for a change that moves every measure."""
    vals = [(m[field] if field in m else m)["mae"]["value"] for m in (block or {}).get("measures", {}).values()]
    return float(np.mean(vals)) if vals else float("nan")


def benchmark_records(folder: Path) -> list[dict]:
    recs = []
    for mode, csv_name in (("exact", "subjects.csv"), ("typed", "subjects_typed.csv")):
        if (folder / csv_name).exists():
            recs += [r | {"heights": mode} for r in read_subjects_csv(folder / csv_name)]
    return recs


def height_correction(model_out: dict, sets_out: dict) -> dict:
    """The typed-height correction (the soldiers' mean over-report taken off a reported height): kept only when it lowers each sex's mean
    MAE on the tune half by MARGIN_CM. The synthetic sets' rows are reported beside it and decide nothing (nothing is tuned on them)."""
    tune = model_out["tune"]["estimators"]["training routes"]
    rows = {}
    for sex in TEMPLATES:
        a, b = tune.get(f"self/{sex}"), tune.get(f"self_corrected/{sex}")
        if a and b:
            rows[f"tune half, {sex}"] = {"typed": mean_mae(a), "corrected": mean_mae(b), "decides": True}
    for s, block in sets_out.items():
        est = block["estimators"]["training routes"]
        for sex in TEMPLATES:
            a, b = est.get(f"typed/{sex}"), est.get(f"typed_corrected/{sex}")
            if a and b:
                rows[f"{s}, {sex}"] = {"typed": mean_mae(a, None), "corrected": mean_mae(b, None), "decides": False}
    deciding = [v for v in rows.values() if v["decides"]]
    if not deciding:
        return {}
    return {"rows": rows, "kept": all(v["corrected"] <= v["typed"] - MARGIN_CM for v in deciding)}


def compare(args) -> dict:
    """Every model against the held-out half of the stand-ins and the synthetic sets: its training routes, the routes tuned on the tune half
    and kept by the rule, with the typed weight's gate (fitted on the tune half); beside the full-pipeline results of the estimator before."""
    tables = load(args.ansur)
    sample = json.loads((args.fits / "fit_sample.json").read_text(encoding="utf-8"))
    halves = split(tables, sample)
    truths = read_truths(args.sets / STANDIN[0])
    ids = {h: {i for i in truths if row_of(i) in halves[h][truths[i]["sex"]]} for h in SPLITS}
    down = standin_down(args.fits, STANDIN[1])
    exclude = {sex: set(sample[sex]["rows"]) for sex in TEMPLATES}
    guess = guess_model(tables, exclude, "self")
    out: dict = {"split": {h: {sex: len(halves[h][sex]) for sex in TEMPLATES} for h in SPLITS}, "models": {}, "standin": STANDIN[0]}
    if args.before:
        out["before"] = score_ansur({"before": read_jsonl(args.before)}, truths, tables, ids["score"], down)["estimators"]["before"]
    synth_truths = {s: read_truths(args.sets / args.synth_dir / s) for s in SYNTHETIC if (args.sets / args.synth_dir / s).is_dir()}
    before_synth: dict[str, list[dict]] = {}
    if args.before_synth:
        out["before_synth"] = {}
        for s, st in synth_truths.items():
            before_synth[s] = benchmark_records(args.before_synth / f"{s}-anny_fit_v1")
            out["before_synth"][s] = {
                "old_truth": score_synthetic({"b": before_synth[s]}, st, "measures_front")["estimators"]["b"],
                "new_truth": score_synthetic({"b": before_synth[s]}, st)["estimators"]["b"],
                "changed": sorted(changed_truth(st)),
            }
    for item in args.models:
        tag, model_dir = item.split("=", 1)
        meta = json.loads((Path(model_dir) / "meta.json").read_text(encoding="utf-8"))
        base = base_routes(meta)
        recs = read_jsonl(args.pred / f"{tag}-{STANDIN[0]}.jsonl")
        routes = tune_routes([r for r in recs if r["heights"] in ("exact", "self")], truths, ids["tune"], base, meta)
        kept = base | {n: r["route"] for n, r in routes.items()}
        base_est, kept_est = as_estimates(recs, base), as_estimates(recs, kept)
        gate = fit_gate(kept_est, truths, ids["tune"], guess, "self")
        est = {"training routes": base_est, "tuned routes": kept_est}
        for mode in ("exact", "self"):
            est[f"typed weight ({mode})"] = apply_gate(kept_est, truths, gate, mode)
        m: dict = {"truth_pose": meta.get("truth_pose", "front"), "truth_definitions": meta.get("truth_definitions"), "routes": routes, "kept": kept, "gate": gate}
        m["standins"] = score_ansur(est, truths, tables, ids["score"], down)
        m["tune"] = score_ansur({"training routes": base_est, "tuned routes": kept_est}, truths, tables, ids["tune"], down)
        m["synthetic"] = {}
        for s, st in synth_truths.items():
            path = args.pred / f"{tag}-{s}.jsonl"
            if path.exists():
                r = read_jsonl(path)
                m["synthetic"][s] = score_synthetic({"training routes": as_estimates(r, base), "tuned routes": as_estimates(r, kept)}, st)
                if s in before_synth:
                    m["synthetic"][s]["change"] = paired_change(before_synth[s], [x for x in as_estimates(r, kept) if x["heights"] in ("exact", "typed")], st)
        m["height_correction"] = height_correction(m, m["synthetic"])
        out["models"][tag] = m
    if args.full_tag:
        out["full"] = full_pipeline(args, out, truths, ids, down, tables, synth_truths, before_synth)
    return out


def full_pipeline(args, out: dict, truths: dict, ids: dict, down: dict, tables: dict, synth_truths: dict, before_synth: dict) -> dict:
    """The final model through the full service pipeline (dataset_validation.photos estimate, benchmark.run), scored like the rest, with the
    typed weight through the gate fitted for it; and, measured and not shipped, the stand-ins' own biases learnt on the tune half and taken off."""
    m = out["models"][args.full_tag]
    gate = m["gate"]
    recs = read_jsonl(args.full)
    est = {"full pipeline": recs}
    for mode in ("exact", "self"):
        est[f"typed weight ({mode})"] = apply_gate(recs, truths, gate, mode)
    tune_est = as_estimates(read_jsonl(args.pred / f"{args.full_tag}-{STANDIN[0]}.jsonl"), m["kept"])
    offsets = fit_offsets([r for r in tune_est if r["heights"] in ("exact", "self")], truths, ids["tune"])
    est["offsets taken off"] = take_off(recs, offsets)
    res: dict = {"tag": args.full_tag, "offsets": offsets, "standins": score_ansur(est, truths, tables, ids["score"], down), "synthetic": {}}
    for s, st in synth_truths.items():
        folder = args.full_synth / f"{args.full_tag}-{s}" if args.full_synth else None
        if folder is None or not (folder / "subjects.csv").exists():
            continue
        srecs = benchmark_records(folder)
        off = take_off(srecs, offsets, {"exact": "exact", "typed": "self"})
        res["synthetic"][s] = score_synthetic({"full pipeline": srecs, "offsets taken off": off}, st)
        res["synthetic"][s]["offset_change"] = paired_change(srecs, off, st | {k: v | {"meta": v["meta"] | {"measures_front": v["measures"]}} for k, v in st.items()})
        if s in before_synth:
            res["synthetic"][s]["change"] = paired_change(before_synth[s], srecs, st)
    return res


def write_tuning(model_dir: Path, result: dict, tag: str) -> None:
    """Writes into a model's meta what the tune half bought under the rule: the routes kept (`source`, with `routes_tuned` naming each
    change) and the typed weight's gate (reported height and weight, the inputs a customer types)."""
    path = model_dir / "meta.json"
    meta = json.loads(path.read_text(encoding="utf-8"))
    m = result["models"][tag]
    changed = {n: {"from": r["base"], "to": r["route"], "tune_mae": r["tune_mae"]} for n, r in m["routes"].items() if r["route"] != r["base"]}
    meta["source"] = dict(meta["source"]) | {n: c["to"] for n, c in changed.items()}
    meta["routes_tuned"] = changed
    gate = m["gate"]
    meta["weight_gate"] = {
        "sigmas": gate["sigmas"],
        "inputs": gate["inputs"],
        "rules": {sex: {n: {k: r[k] for k in ("beta", "sd", "release")} for n, r in rules.items()} for sex, rules in gate["rules"].items()},
    }
    path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")


def md(head: list[str], rows: list[list[str]]) -> str:
    align = ["---" if i == 0 else "---:" for i in range(len(head))]
    return "\n".join("| " + " | ".join(r) + " |" for r in [head, align, *rows])


def within(block: dict, field: str | None = "estimate_vs_tape") -> tuple[int, int]:
    """How many measures' MAE is at or under the target (the point estimate), of how many scored."""
    vals = [(m[field] if field else m) for m in block["measures"].values()]
    return sum(v["mae"]["value"] <= v["target"] for v in vals), len(vals)


def fmt_counts(c: dict[str, int]) -> str:
    return f"{c['meets']} / {c['unresolved']} / {c['misses']}"


VERDICT_MARK = {"meets": "m", "unresolved": "u", "misses": "x"}
HEIGHT_LABEL = {"exact": "measured height", "self": "typed (reported) height", "self_corrected": "typed height less the mean over-report", "typed": "typed height"}


def standin_table(block: dict, before: dict | None, weighted: dict | None) -> str:
    """One height and sex: before, after, after with a typed weight, the guess and the stand-in's own gap."""
    head = [
        "Measure",
        "Match",
        "Target (cm)",
        "Before: MAE [95% CI]",
        "Before",
        "After: MAE [95% CI]",
        "After",
        "Bias after",
        "With typed weight",
        "Height-and-weight guess",
        "Stand-in body against tape",
        "Photo reading against stand-in",
    ]
    rows = []
    for n, m in block["measures"].items():
        e = m["estimate_vs_tape"]
        b = (before or {}).get("measures", {}).get(n)
        wm = (weighted or {}).get("measures", {}).get(n)
        rows.append(
            [
                f"`{n}`",
                m["tier"],
                f"{e['target']:.1f}",
                cell(b["estimate_vs_tape"]) if b else "not run",
                b["estimate_vs_tape"]["verdict"] if b else "",
                cell(e),
                e["verdict"],
                f"{e['bias']['value']:+.2f}",
                f"{cell(wm['estimate_vs_tape'])} ({wm['estimate_vs_tape']['n']} given)" if wm else "withheld",
                f"{m['guess_vs_tape']['mae']['value']:.2f}",
                f"{m['standin_vs_tape']['mae']['value']:.2f} ({m['standin_vs_tape']['bias']['value']:+.2f})" if "standin_vs_tape" in m else "",
                f"{m['estimate_vs_standin']['mae']['value']:.2f} ({m['estimate_vs_standin']['bias']['value']:+.2f})" if "estimate_vs_standin" in m else "",
            ]
        )
    return md(head, rows)


def render_final(res: dict, steps: list[tuple[str, str, str]]) -> str:
    """The round-2 report's tables from a `compare` result with a full-pipeline run: counts, each height and sex before and after, what each
    fix bought (`steps`: label, model tag, variant), the decisions the tune half made, the offsets measured and not shipped, the synthetic sets."""
    full = res["full"]
    est = full["standins"]["estimators"]
    out = ["<!-- written by `python -m dataset_validation.accuracy tables --final` from a `compare` result -->", ""]
    head = ["Height", "Sex", "Before", "After", "After, with typed weight (girths given)"]
    rows = []
    for mode in ("exact", "self"):
        for sex in TEMPLATES:
            k = f"{mode}/{sex}"
            b, a, w = res.get("before", {}).get(k), est["full pipeline"].get(k), est[f"typed weight ({mode})"].get(k)
            given = sum(kind_of(n) == "circumference" for n in w["measures"]) if w else 0
            girths = sum(kind_of(n) == "circumference" for n in a["measures"]) if a else 0
            rows.append(
                [
                    HEIGHT_LABEL[mode],
                    sex,
                    fmt_counts(counts(b)) if b else "not run",
                    fmt_counts(counts(a)) if a else "",
                    f"{fmt_counts(counts(w))} ({given} of {girths})" if w else "",
                ]
            )
    out += ["Meets / unresolved / misses:", "", md(head, rows), ""]
    for mode in ("exact", "self"):
        for sex in TEMPLATES:
            k = f"{mode}/{sex}"
            blk = est["full pipeline"].get(k)
            if not blk:
                continue
            out += [f"#### {HEIGHT_LABEL[mode]}, {sex} (answered {blk['answered']} of {blk['subjects']}; refused {blk['refused'] or 'none'})", ""]
            out += [standin_table(blk, res.get("before", {}).get(k), est[f"typed weight ({mode})"].get(k)), ""]
    out += ["### What each fix bought", "", "Each column adds one change to the column before it; all on the same scored half and the same tape.", ""]
    for mode in ("exact", "self"):
        for sex in TEMPLATES:
            k = f"{mode}/{sex}"
            cols = [(label, res["models"][tag]["standins"]["estimators"][variant].get(k)) for label, tag, variant in steps]
            cols += [("final, full pipeline", est["full pipeline"].get(k)), ("final, typed weight", est[f"typed weight ({mode})"].get(k))]
            before = res.get("before", {}).get(k)
            names = list((before or cols[0][1])["measures"])
            rws = []
            for n in names:
                bm = (before or {}).get("measures", {}).get(n)
                r = [f"`{n}`", f"{target_of(n):.1f}", f"{bm['estimate_vs_tape']['mae']['value']:.2f} {VERDICT_MARK[bm['estimate_vs_tape']['verdict']]}" if bm else "not run"]
                for _, blk in cols:
                    mm = (blk or {}).get("measures", {}).get(n)
                    r.append(f"{mm['estimate_vs_tape']['mae']['value']:.2f} {VERDICT_MARK[mm['estimate_vs_tape']['verdict']]}" if mm else "withheld")
                rws.append(r)
            rws.append(["**counts**", "", fmt_counts(counts(before)) if before else ""] + [fmt_counts(counts(b)) if b else "" for _, b in cols])
            out += [
                f"#### {HEIGHT_LABEL[mode]}, {sex}: MAE (cm) and verdict (m meets, u unresolved, x misses)",
                "",
                md(["Measure", "Target (cm)", "Before"] + [c[0] for c in cols], rws),
                "",
            ]
    m = res["models"][full["tag"]]
    out += [
        "### Decided on the tune half",
        "",
        "Routes (weighted MAE against the tape on the tune half, both heights and sexes pooled; synthetic: the model's own held-out captures):",
        "",
    ]
    rws = []
    for n, r in m["routes"].items():
        rws.append([f"`{n}`", r["base"], r["route"], *(f"{r['tune_mae'][x]:.2f}" for x in SOURCES), *(f"{r['synthetic_mae'][x]:.2f}" for x in SOURCES)])
    out += [md(["Measure", "Trained route", "Kept route", "Tune: direct", "Tune: mesh", "Tune: mean", "Synthetic: direct", "Synthetic: mesh", "Synthetic: mean"], rws), ""]
    rws = []
    for sex, rules in m["gate"]["rules"].items():
        for n, r in rules.items():
            rws.append([sex, f"`{n}`", f"{r['tune_mae_photo']:.2f}", f"{r['tune_mae_guess']:.2f}", "released" if r["release"] else "withheld"])
    out += [
        "Typed weight's gate (reported height and weight; direct-definition girths only):",
        "",
        md(["Sex", "Girth", "Tune: photos", "Tune: guess", "With a typed weight"], rws),
        "",
    ]
    hc = m.get("height_correction") or {}
    if hc:
        rws = [[k, f"{v['typed']:.3f}", f"{v['corrected']:.3f}", f"{v['corrected'] - v['typed']:+.3f}", "yes" if v["decides"] else "no"] for k, v in hc["rows"].items()]
        head = ["Where", "Typed height", "Less the mean over-report", "Change", "Decides"]
        out += [f"Typed-height correction (mean MAE over measures; kept: {hc['kept']}):", "", md(head, rws), ""]
    out += ["### The stand-ins' own biases taken off (measured, not shipped)", ""]
    off = est["offsets taken off"]
    rws = []
    for mode in ("exact", "self"):
        for sex in TEMPLATES:
            k = f"{mode}/{sex}"
            a, o = est["full pipeline"].get(k), off.get(k)
            if a and o:
                rws.append([HEIGHT_LABEL[mode], sex, fmt_counts(counts(a)), fmt_counts(counts(o))])
    out += [md(["Height", "Sex", "After", "Offsets learnt on the tune half, taken off"], rws), ""]
    for mode in ("exact", "self"):
        for sex in TEMPLATES:
            k = f"{mode}/{sex}"
            a, o = est["full pipeline"].get(k), off.get(k)
            if not (a and o):
                continue
            rws = []
            for n, mm in a["measures"].items():
                om = o["measures"].get(n)
                rws.append(
                    [
                        f"`{n}`",
                        f"{full['offsets'].get(k, {}).get(n, float('nan')):+.2f}",
                        f"{cell(mm['estimate_vs_tape'])} {mm['estimate_vs_tape']['verdict']}",
                        f"{cell(om['estimate_vs_tape'])} {om['estimate_vs_tape']['verdict']}" if om else "",
                    ]
                )
            out += [f"#### {HEIGHT_LABEL[mode]}, {sex}", "", md(["Measure", "Offset (tune half)", "After", "Offset taken off"], rws), ""]
    rws = []
    for s, block in full["synthetic"].items():
        for k, a in block["estimators"]["full pipeline"].items():
            o = block["estimators"]["offsets taken off"].get(k)
            ch = block.get("offset_change", {}).get(k, {})
            worse = sum(c["verdict"] == "worse" for c in ch.values())
            rws.append(
                [
                    s,
                    k,
                    f"{mean_mae(a, None):.2f}",
                    f"{mean_mae(o, None):.2f}" if o else "",
                    f"{within(a, None)[0]} of {within(a, None)[1]}",
                    f"{within(o, None)[0]} of {within(o, None)[1]}" if o else "",
                    str(worse),
                ]
            )
    out += [
        "The same offsets on the synthetic held-out sets:",
        "",
        md(["Set", "Height/sex", "Mean MAE", "Mean MAE, offsets off", "Within target", "Within target, offsets off", "Measures worse"], rws),
        "",
    ]
    out += ["### Synthetic held-out sets", ""]
    for s, block in full["synthetic"].items():
        for k, after in block["estimators"]["full pipeline"].items():
            mode, sex = k.split("/")
            bs = res.get("before_synth", {}).get(s, {})
            got, scored = within(after, None)
            bo = bs.get("old_truth", {}).get(k)
            bgot = within(bo, None) if bo else ("", "")
            ch = block.get("change", {}).get(k, {})
            tally = {v: sum(c["verdict"] == v for c in ch.values()) for v in ("better", "no clear change", "worse", "definition changed")}
            title = f"#### {s}, {HEIGHT_LABEL[mode]}, {sex}: answered {after['answered']} of {after['subjects']}"
            title += f"; MAE within target on {got} of {scored} (before {bgot[0]} of {bgot[1]})"
            out += [
                title + f"; same truth: {tally['better']} better, {tally['no clear change']} no clear change, {tally['worse']} worse; {tally['definition changed']} redefined",
                "",
            ]
            bn = bs.get("new_truth", {}).get(k)
            rws = []
            for n, e in after["measures"].items():
                o, nn, c = (bo or {}).get("measures", {}).get(n), (bn or {}).get("measures", {}).get(n), ch.get(n)
                rws.append(
                    [
                        f"`{n}`",
                        f"{e['target']:.1f}",
                        cell(o) if o else "",
                        cell(nn) if nn else "",
                        cell(e),
                        e["verdict"],
                        f"{c['change']:+.2f} [{c['ci'][0]:+.2f}, {c['ci'][1]:+.2f}]" if c and c["verdict"] != "definition changed" else "",
                        c["verdict"] if c else "",
                    ]
                )
            out += [
                md(["Measure", "Target (cm)", "Before, its own truth", "Before, today's truth", "After, today's truth", "After", "Change, same truth [95% CI]", "Change"], rws),
                "",
            ]
    return "\n".join(out) + "\n"


# ---- main --------------------------------------------------------------------------------------------------------------------------------


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="stage", required=True)
    p = sub.add_parser("predict")
    p.add_argument("--model", type=Path, required=True)
    p.add_argument("--features", type=Path, required=True)
    p.add_argument("--set", type=Path, required=True)
    p.add_argument("--heights", nargs="+", default=["exact"])
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--workers", type=int, default=4)
    p.add_argument("--self-offset", nargs=2, type=float, metavar=("WOMEN", "MEN"), help="the mean over-report of a reported height, for the corrected modes")
    c = sub.add_parser("compare")
    c.add_argument("--ansur", type=Path, required=True)
    c.add_argument("--fits", type=Path, required=True, help="the oracle fits' folder (fit_sample.json, fit_<run>_<sex>.jsonl)")
    c.add_argument("--sets", type=Path, required=True, help=f"holds {STANDIN[0]} and SYNTH_DIR/<set> (truth.json per subject)")
    c.add_argument("--synth-dir", default="synth-r3", help="the folder under --sets holding the synthetic sets taped under today's definitions")
    c.add_argument("--pred", type=Path, required=True, help="the predict outputs, <tag>-<set>.jsonl")
    c.add_argument("--models", nargs="+", required=True, help="TAG=MODEL_DIR")
    c.add_argument("--before", type=Path, help="the full-pipeline estimates of the estimator before on the stand-ins (dataset_validation.photos estimate)")
    c.add_argument("--before-synth", type=Path, help="the folder of the benchmark runs before, <set>-anny_fit_v1/subjects.csv")
    c.add_argument("--full-tag", help="the model whose full-pipeline runs --full and --full-synth hold")
    c.add_argument("--full", type=Path, help="that model's full-pipeline estimates on the stand-ins' scored half")
    c.add_argument("--full-synth", type=Path, help="the folder of its benchmark runs, <tag>-<set>/subjects.csv")
    c.add_argument("--out", type=Path, required=True)
    r = sub.add_parser("tables")
    r.add_argument("results", type=Path)
    r.add_argument("--out", type=Path, required=True)
    r.add_argument("--steps", nargs="+", required=True, metavar="LABEL=TAG:VARIANT", help="the fixes in order, each a model and its variant (training routes, tuned routes)")
    t = sub.add_parser("tune")
    t.add_argument("results", type=Path)
    t.add_argument("--tag", required=True)
    t.add_argument("--model", type=Path, required=True)
    args = ap.parse_args(argv)
    if args.stage == "predict":
        offset = dict(zip(("women", "men"), args.self_offset, strict=True)) if args.self_offset else None
        records = predict(args.model, args.features, args.set, tuple(args.heights), args.workers, offset)
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text("".join(json.dumps(r) + "\n" for r in records), encoding="utf-8")
        refused = sum(bool(r["refused"]) for r in records)
        print(f"wrote {len(records)} captures ({refused} refused) to {args.out}", file=sys.stderr)
        return 0 if records else 1
    if args.stage == "compare":
        res = compare(args)
        if not res["models"]:
            print("no model scored", file=sys.stderr)
            return 1
        args.out.write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8")
        print(f"wrote {args.out}", file=sys.stderr)
        return 0
    if args.stage == "tables":
        res = json.loads(args.results.read_text(encoding="utf-8"))
        if "full" not in res:
            print("the tables need a compare run with --full-tag", file=sys.stderr)
            return 1
        steps = []
        for x in args.steps:
            label, rest = x.split("=", 1)
            tag, variant = rest.split(":", 1)
            steps.append((label, tag, variant))
        args.out.write_text(render_final(res, steps), encoding="utf-8")
        print(f"wrote {args.out}", file=sys.stderr)
        return 0
    if args.stage == "tune":
        write_tuning(args.model, json.loads(args.results.read_text(encoding="utf-8")), args.tag)
        print(f"wrote the kept routes and the weight gate into {args.model / 'meta.json'}", file=sys.stderr)
        return 0
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
