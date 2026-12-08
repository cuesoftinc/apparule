"""Round 2 of the real-people validation: the estimator scored on a fixed held-out half of the ANSUR II stand-ins, tuned only on the other half.

The stand-ins are the photos of section E (docs/measurement/dataset-validation.md): Anny bodies fitted to real soldiers' own tape and rendered,
from the fit in the trained ranges (`all_matched`) and from the fit in the wider ranges (`all_matched_wide`, closer to the people). Each
stratum of the fit's sample (height tercile by BMI band, 12 subjects) is split in two by a fixed seed: `score` is never used to choose or
tune anything, `tune` is where anything fitted to real people is fitted. The synthetic held-out sets are scored against their arms-down truth.

    predict  --model DIR --features NPZ --set SET_DIR --heights exact self --out FILE.jsonl [--workers 4]
    ansur    --records LABEL=FILE.jsonl ... --set SET_DIR --fits FIT_DIR --run all_matched --ansur DIR --out RESULTS.json [--split score]
    synth    --records LABEL=FILE.jsonl ... --set SET_DIR --out RESULTS.json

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
from dataset_validation.measure_map import MAP, kind_of, scored_names, target_of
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
    over-report (`self_corrected`, `offset` per sex), or the benchmark's typed height."""
    if mode == "exact":
        return float(truth["height_cm"])
    if mode == "self":
        return float(truth["meta"]["height_self_cm"])
    if mode == "self_corrected":
        return float(truth["meta"]["height_self_cm"]) - (offset or {})[truth["sex"]]
    from benchmark.run import typed_height

    return typed_height(subject_id, float(truth["height_cm"]))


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
# With a typed weight, each girth's photo estimate p is moved towards the height-and-weight guess g by a share a fitted on the tune
# half (p + a (g - p), least squares, a in [0, 1]); a girth is released only where the photo reading alone beats the guess on the tune half, and a
# person's girth is withheld ("could not be measured well") when p lies more than GATE_SIGMAS of the guess's own spread from g. Lengths
# are left as the photos read them.

GATE_SIGMAS = 3.0
MARGIN_CM = 0.05  # the blend must beat the guess by at least this on the tune half to be released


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


def fit_gate(estimates: list[dict], truths: dict[str, dict], ids: set[str], model: dict, mode: str) -> dict:
    """On the tune half: per sex and measure the share of the move towards the guess, the tune MAE of the blend and of the guess, and
    whether the measure is released. The gate's format is the one anny_fit.estimate.gated reads from a model's meta (`weight_gate`)."""
    rules: dict = {}
    for sex in TEMPLATES:
        rules[sex] = {}
        recs = [r for r in estimates if r["heights"] == mode and r["sex"] == sex and r["id"] in ids and r["status"] == "measured"]
        for n in matched(sex):
            rows = [r for r in recs if n in r["cm"]]
            if len(rows) < 10 or kind_of(n) != "circumference":  # the gate is on girths: a weight says little about a length
                continue
            w = np.array([truths[r["id"]]["meta"]["sample_weight"] for r in rows])
            p = np.array([r["cm"][n] for r in rows])
            t = np.array([truths[r["id"]]["meta"]["ansur_cm"][n] for r in rows])
            g = np.array([guess_value(model, sex, n, *inputs_of(truths[r["id"]], mode)) for r in rows])
            d = g - p
            a = float(np.clip((w * d * (t - p)).sum() / max((w * d * d).sum(), 1e-9), 0.0, 1.0))
            mae_p, mae_b, mae_g = (float((w * np.abs(x - t)).sum() / w.sum()) for x in (p, p + a * d, g))
            # released only where the photo reading on its own beats the guess: a blend that leans on the guess is the guess, not a measurement
            release = bool(mae_p <= mae_g - MARGIN_CM)
            rules[sex][n] = model[sex][n] | {
                "share": round(a, 4),
                "release": release,
                "tune_mae_photo": round(mae_p, 3),
                "tune_mae_blend": round(mae_b, 3),
                "tune_mae_guess": round(mae_g, 3),
            }
    return {"sigmas": GATE_SIGMAS, "inputs": "reported height and weight" if mode == "self" else "measured stature and weight", "rules": rules}


def apply_gate(estimates: list[dict], truths: dict[str, dict], gate: dict, mode: str) -> list[dict]:
    """The estimates of one height mode with a typed weight, through the estimator's own gate (anny_fit.estimate.gated)."""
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
    names = sorted({n for sex in TEMPLATES for n in matched(sex)})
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


def paired_change(before: list[dict], after: list[dict], truths: dict[str, dict]) -> dict:
    """Per height, sex and measure, on the subjects both answered: the change in MAE from `before` (scored on the truth it was built for,
    `meta.measures_front`) to `after` (on the arms-down truth), with a 95% interval from a paired bootstrap over subjects; `worse` when the
    whole interval lies above zero, `better` when below."""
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
                old = abs(b["cm"][n] - t["meta"]["measures_front"][n])
                new = abs(r["cm"][n] - t["measures"][n])
                out.setdefault(key, {}).setdefault(n, []).append(new - old)
    res: dict = {}
    for key, by_name in out.items():
        res[key] = {}
        for n, d in by_name.items():
            d = np.array(d)
            idx = np.random.default_rng(SEED).integers(0, len(d), (BOOT, len(d)))
            ci = interval(d[idx].mean(axis=1))
            res[key][n] = {"n": len(d), "change": float(d.mean()), "ci": ci, "verdict": "worse" if ci[0] > 0 else "better" if ci[1] < 0 else "no clear change"}
    return res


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

POSE_MEASURES = ("sleeve_length", "chest", "bust", "sleeve_width", "biceps")  # whose front-pose truth differs from the arms-down one
STANDINS = {"wide": ("ansur432-wide", "all_matched_wide"), "trained": ("ansur432", "all_matched")}
SYNTHETIC = ("v2-heldout", "arms_low", "arms_high", "arms_t")


def base_routes(meta: dict) -> dict[str, str]:
    """The routes a model was trained with; a model whose truth was taped in the photo pose reads its pose measures off the arms-down tape."""
    src = dict(meta["source"])
    if meta.get("truth_pose") != "down":
        src |= {n: "mesh" for n in POSE_MEASURES}
    return src


def read_truths(folder: Path) -> dict[str, dict]:
    return {p.name: json.loads((p / "truth.json").read_text(encoding="utf-8")) for p in sorted(folder.iterdir()) if (p / "truth.json").exists()}


def compare(args) -> dict:
    """Every model against the held-out half of both stand-in sets and the synthetic sets: its training routes, the routes tuned on the wide
    stand-ins' tune half, and with a typed weight (gate fitted on that half); beside the full-pipeline results of the estimator before."""
    tables = load(args.ansur)
    sample = json.loads((args.fits / "fit_sample.json").read_text(encoding="utf-8"))
    halves = split(tables, sample)
    standins = {}
    for key, (name, run) in STANDINS.items():
        truths = read_truths(args.sets / name)
        ids = {h: {i for i in truths if row_of(i) in halves[h][truths[i]["sex"]]} for h in SPLITS}
        standins[key] = {"name": name, "truths": truths, "ids": ids, "down": standin_down(args.fits, run)}
    exclude = {sex: set(sample[sex]["rows"]) for sex in TEMPLATES}
    guess = {mode: guess_model(tables, exclude, mode) for mode in ("exact", "self")}
    out: dict = {"split": {h: {sex: len(halves[h][sex]) for sex in TEMPLATES} for h in SPLITS}, "models": {}, "before": {}}
    for item in args.before or []:
        key, path = item.split("=", 1)
        if not Path(path).is_file():
            print(f"no estimates before for {key}: {path}", file=sys.stderr)
            continue
        sd = standins[key]
        out["before"][key] = score_ansur({"before": read_jsonl(Path(path))}, sd["truths"], tables, sd["ids"]["score"], sd["down"])["estimators"]["before"]
    synth_truths = {s: read_truths(args.sets / "synth-down" / s) for s in SYNTHETIC if (args.sets / "synth-down" / s).is_dir()}
    before_synth_records: dict[str, list[dict]] = {}
    if args.before_synth:
        out["before_synth"] = {}
        for s, truths in synth_truths.items():
            folder = args.before_synth / f"{s}-anny_fit_v1"
            recs = []
            for mode, csv_name in (("exact", "subjects.csv"), ("typed", "subjects_typed.csv")):
                recs += [r | {"heights": mode} for r in read_subjects_csv(folder / csv_name)] if (folder / csv_name).exists() else []
            before_synth_records[s] = recs
            out["before_synth"][s] = {
                "old_truth": score_synthetic({"b": recs}, truths, "measures_front")["estimators"]["b"],
                "new_truth": score_synthetic({"b": recs}, truths)["estimators"]["b"],
            }
    for item in args.models:
        tag, model_dir = item.split("=", 1)
        meta = json.loads((Path(model_dir) / "meta.json").read_text(encoding="utf-8"))
        base = base_routes(meta)
        recs = {k: read_jsonl(args.pred / f"{tag}-{sd['name']}.jsonl") for k, sd in standins.items()}
        wide = standins["wide"]
        routes = tune_routes(recs["wide"], wide["truths"], wide["ids"]["tune"], base, meta)
        tuned = base | {n: r["route"] for n, r in routes.items()}
        base_est = {k: as_estimates(v, base) for k, v in recs.items()}
        tuned_est = {k: as_estimates(v, tuned) for k, v in recs.items()}
        gates = {mode: fit_gate(base_est["wide"], wide["truths"], wide["ids"]["tune"], guess[mode], mode) for mode in ("exact", "self")}
        model_out: dict = {"truth_pose": meta.get("truth_pose", "front"), "routes": routes, "gates": gates, "standins": {}, "synthetic": {}}
        for k, sd in standins.items():
            est = {"training routes": base_est[k], "tuned routes": tuned_est[k]}
            for mode in ("exact", "self"):
                est[f"typed weight ({mode})"] = apply_gate(base_est[k], sd["truths"], gates[mode], mode)
            model_out["standins"][k] = score_ansur(est, sd["truths"], tables, sd["ids"]["score"], sd["down"])
        for s, truths in synth_truths.items():
            path = args.pred / f"{tag}-{s}.jsonl"
            if path.exists():
                r = read_jsonl(path)
                model_out["synthetic"][s] = score_synthetic({"training routes": as_estimates(r, base), "tuned routes": as_estimates(r, tuned)}, truths)
                if s in before_synth_records:
                    variants = (("training routes", base), ("tuned routes", tuned))
                    model_out["synthetic"][s]["change"] = {v: paired_change(before_synth_records[s], as_estimates(r, src), truths) for v, src in variants}
        out["models"][tag] = model_out
    if args.full_tag:
        out["full"] = full_pipeline(args, out, standins, tables, synth_truths, before_synth_records)
    return out


def full_pipeline(args, out: dict, standins: dict, tables: dict, synth_truths: dict, before_synth: dict) -> dict:
    """The final model through the full service pipeline (dataset_validation.photos estimate, benchmark.run), scored like the rest; with a
    typed weight through the gate fitted for that model (the estimator applies the same function to the same measures)."""
    gates = out["models"][args.full_tag]["gates"]
    res: dict = {"tag": args.full_tag, "standins": {}, "synthetic": {}}
    for item in args.full or []:
        key, path = item.split("=", 1)
        sd = standins[key]
        recs = read_jsonl(Path(path))
        est = {"full pipeline": recs}
        for mode in ("exact", "self"):
            est[f"typed weight ({mode})"] = apply_gate(recs, sd["truths"], gates[mode], mode)
        res["standins"][key] = score_ansur(est, sd["truths"], tables, sd["ids"]["score"], sd["down"])
    for s, truths in synth_truths.items():
        folder = args.full_synth / f"{args.full_tag}-{s}" if args.full_synth else None
        if folder is None or not (folder / "subjects.csv").exists():
            continue
        recs = []
        for mode, csv_name in (("exact", "subjects.csv"), ("typed", "subjects_typed.csv")):
            if (folder / csv_name).exists():
                recs += [r | {"heights": mode} for r in read_subjects_csv(folder / csv_name)]
        res["synthetic"][s] = score_synthetic({"full pipeline": recs}, truths)
        if s in before_synth:
            res["synthetic"][s]["change"] = paired_change(before_synth[s], recs, truths)
    return res


def write_tuning(model_dir: Path, result: dict, tag: str) -> None:
    """Writes the typed-weight gate fitted on the wide stand-ins' tune half (reported height and weight, the inputs a customer types) into a
    model's meta. The routes stay the ones training chose on synthetic captures: tuning them on the stand-ins moved no scored MAE by more
    than its noise (docs/measurement/real-people-accuracy.md)."""
    path = model_dir / "meta.json"
    meta = json.loads(path.read_text(encoding="utf-8"))
    m = result["models"][tag]
    gate = m["gates"]["self"]
    meta["weight_gate"] = {
        "sigmas": gate["sigmas"],
        "inputs": gate["inputs"],
        "rules": {sex: {n: {k: r[k] for k in ("beta", "sd", "share", "release")} for n, r in rules.items()} for sex, rules in gate["rules"].items()},
    }
    path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")


def standin_table(block: dict, before: dict | None, weighted: dict | None) -> str:
    """One stand-in set, height and sex: before, after (tuned routes), after with a typed weight, the guess and the stand-in's own gap."""
    head = [
        "Measure",
        "Match",
        "Target (cm)",
        "Before: MAE [95% CI]",
        "Before",
        "After: MAE [95% CI]",
        "After",
        "Bias after",
        "With typed weight: MAE [95% CI] (released)",
        "With weight",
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
                f"{cell(wm['estimate_vs_tape'])} ({wm['estimate_vs_tape']['n']} of {weighted['answered']})" if wm else ("withheld" if weighted else ""),
                wm["estimate_vs_tape"]["verdict"] if wm else "",
                f"{m['guess_vs_tape']['mae']['value']:.2f}",
                f"{m['standin_vs_tape']['mae']['value']:.2f}" if "standin_vs_tape" in m else "",
                f"{m['estimate_vs_standin']['mae']['value']:.2f}" if "estimate_vs_standin" in m else "",
            ]
        )
    return md(head, rows)


def steps_table(res: dict, key: str, mode: str, sex: str, steps: list[tuple[str, str, str]]) -> str:
    """One stand-in set, height and sex: the MAE [95% CI] and verdict after each step (label, model tag, variant), the before first."""
    k = f"{mode}/{sex}"
    before = res["before"].get(key, {}).get(k)
    blocks = [(label, res["models"][tag]["standins"][key]["estimators"][variant].get(k)) for label, tag, variant in steps]
    names = list(blocks[0][1]["measures"])
    head = ["Measure", "Target (cm)", "Before"] + [label for label, _ in blocks]
    rows = []
    for n in names:
        b = (before or {}).get("measures", {}).get(n)
        row = [f"`{n}`", f"{target_of(n):.1f}", f"{cell(b['estimate_vs_tape'])} {b['estimate_vs_tape']['verdict']}" if b else "not run"]
        for _, blk in blocks:
            m = (blk or {}).get("measures", {}).get(n)
            row.append(f"{cell(m['estimate_vs_tape'])} {m['estimate_vs_tape']['verdict']}" if m else "withheld")
        rows.append(row)
    rows.append(["**counts**", "", fmt_counts(counts(before)) if before else ""] + [fmt_counts(counts(blk)) if blk else "" for _, blk in blocks])
    return md(head, rows)


def synthetic_table(after: dict, before_old: dict | None, before_new: dict | None) -> str:
    head = ["Measure", "Target (cm)", "Before, old truth: MAE [95% CI]", "Before, arms-down truth", "After, arms-down truth", "After"]
    rows = []
    for n, e in after["measures"].items():
        bo = (before_old or {}).get("measures", {}).get(n)
        bn = (before_new or {}).get("measures", {}).get(n)
        rows.append([f"`{n}`", f"{e['target']:.1f}", cell(bo) if bo else "", cell(bn) if bn else "", cell(e), e["verdict"]])
    return md(head, rows)


def md(head: list[str], rows: list[list[str]]) -> str:
    align = ["---" if i == 0 else "---:" for i in range(len(head))]
    return "\n".join("| " + " | ".join(r) + " |" for r in [head, align, *rows])


def within(block: dict, field: str | None = "estimate_vs_tape") -> tuple[int, int]:
    """How many measures' MAE is at or under the target (the point estimate), of how many scored."""
    vals = [(m[field] if field else m) for m in block["measures"].values()]
    return sum(v["mae"]["value"] <= v["target"] for v in vals), len(vals)


VERDICT_MARK = {"meets": "m", "unresolved": "u", "misses": "x"}
HEIGHT_LABEL = {"exact": "measured height", "self": "typed (reported) height", "self_corrected": "typed height less the mean over-report", "typed": "typed height"}


def counts_table(res: dict, tags: list[str]) -> str:
    """Meets / unresolved / misses per stand-in set, height and sex: before, then each model's tuned routes and with a typed weight."""
    head = ["Stand-ins", "Height", "Sex", "Before"] + [f"{t}" for t in tags] + [f"{tags[-1]} with typed weight"]
    rows = []
    for key in STANDINS:
        for mode in ("exact", "self"):
            for sex in TEMPLATES:
                k = f"{mode}/{sex}"
                b = res["before"].get(key, {}).get(k)
                row = [key, HEIGHT_LABEL[mode], sex, fmt_counts(counts(b)) if b else "not run"]
                for t in tags:
                    row.append(fmt_counts(counts(res["models"][t]["standins"][key]["estimators"]["training routes"][k])))
                wblock = res["models"][tags[-1]]["standins"][key]["estimators"][f"typed weight ({mode})"].get(k)
                row.append(fmt_counts(counts(wblock)) + f", {len(wblock['measures'])} released" if wblock else "")
                rows.append(row)
    return md(head, rows)


def fmt_counts(c: dict[str, int]) -> str:
    return f"{c['meets']} / {c['unresolved']} / {c['misses']}"


def render(res: dict, tag: str, tags: list[str]) -> str:
    """Every table of the round-2 report from a `compare` result."""
    out = ["<!-- written by `python -m dataset_validation.accuracy tables` -->", "", "Meets / unresolved / misses:", "", counts_table(res, tags), ""]
    m = res["models"][tag]
    for key in STANDINS:
        for mode in ("exact", "self"):
            for sex in TEMPLATES:
                k = f"{mode}/{sex}"
                est = m["standins"][key]["estimators"]
                blk = est["training routes"][k]
                out += [f"#### {key} stand-ins, {HEIGHT_LABEL[mode]}, {sex} (answered {blk['answered']} of {blk['subjects']})", ""]
                out += [standin_table(blk, res["before"].get(key, {}).get(k), est[f"typed weight ({mode})"].get(k)), ""]
    for s, block in m["synthetic"].items():
        for k, after in block["estimators"]["training routes"].items():
            mode, sex = k.split("/")
            bs = res.get("before_synth", {}).get(s, {})
            got, scored = within(after, None)
            out += [f"#### {s}, {HEIGHT_LABEL[mode]}, {sex} (answered {after['answered']} of {after['subjects']}; {got} of {scored} measures' MAE within target)", ""]
            out += [synthetic_table(after, bs.get("old_truth", {}).get(k), bs.get("new_truth", {}).get(k)), ""]
    return "\n".join(out) + "\n"


def render_final(res: dict, steps: list[tuple[str, str]]) -> str:
    """The round-2 report's tables: before against the final model through the full pipeline, per stand-in set, height and sex; what each
    fix bought (`steps`: label, model tag, read from cached features); the synthetic sets with each before-to-after change."""
    full = res["full"]
    out = ["<!-- written by `python -m dataset_validation.accuracy tables --final` from a `compare` result -->", ""]
    head = ["Stand-ins", "Height", "Sex", "Before", "After", "After, with typed weight (girths released)"]
    rows = []
    for key in STANDINS:
        if key not in full["standins"]:
            continue
        est = full["standins"][key]["estimators"]
        for mode in ("exact", "self"):
            for sex in TEMPLATES:
                k = f"{mode}/{sex}"
                b = res["before"].get(key, {}).get(k)
                a, w = est["full pipeline"].get(k), est[f"typed weight ({mode})"].get(k)
                wg = sum(kind_of(n) == "circumference" for n in w["measures"]) if w else 0
                tg = sum(kind_of(n) == "circumference" for n in a["measures"]) if a else 0
                rows.append(
                    [
                        key,
                        HEIGHT_LABEL[mode],
                        sex,
                        fmt_counts(counts(b)) if b else "not run",
                        fmt_counts(counts(a)) if a else "",
                        f"{fmt_counts(counts(w))} ({wg} of {tg})" if w else "",
                    ]
                )
    out += ["Meets / unresolved / misses:", "", md(head, rows), ""]
    for key in STANDINS:
        if key not in full["standins"]:
            continue
        est = full["standins"][key]["estimators"]
        for mode in ("exact", "self"):
            for sex in TEMPLATES:
                k = f"{mode}/{sex}"
                blk = est["full pipeline"].get(k)
                if not blk:
                    continue
                out += [f"#### {key} stand-ins, {HEIGHT_LABEL[mode]}, {sex} (answered {blk['answered']} of {blk['subjects']}; refused {blk['refused'] or 'none'})", ""]
                out += [standin_table(blk, res["before"].get(key, {}).get(k), est[f"typed weight ({mode})"].get(k)), ""]
    out += ["### What each fix bought", ""]
    for key in STANDINS:
        for mode in ("exact", "self"):
            for sex in TEMPLATES:
                k = f"{mode}/{sex}"
                cols = [(label, res["models"][tag]["standins"][key]["estimators"]["training routes"].get(k)) for label, tag in steps]
                cols.append(("final, full pipeline", full["standins"].get(key, {}).get("estimators", {}).get("full pipeline", {}).get(k)))
                cols.append(("final, typed weight", full["standins"].get(key, {}).get("estimators", {}).get(f"typed weight ({mode})", {}).get(k)))
                before = res["before"].get(key, {}).get(k)
                names = list(cols[0][1]["measures"])
                head = ["Measure", "Target (cm)", "Before"] + [c[0] for c in cols]
                rws = []
                for n in names:
                    bm = (before or {}).get("measures", {}).get(n)
                    r = [f"`{n}`", f"{target_of(n):.1f}", f"{bm['estimate_vs_tape']['mae']['value']:.2f}" if bm else "not run"]
                    for _, blk in cols:
                        m = (blk or {}).get("measures", {}).get(n)
                        r.append(f"{m['estimate_vs_tape']['mae']['value']:.2f} {VERDICT_MARK[m['estimate_vs_tape']['verdict']]}" if m else "withheld")
                    rws.append(r)
                rws.append(["**counts**", "", fmt_counts(counts(before)) if before else ""] + [fmt_counts(counts(b)) if b else "" for _, b in cols])
                out += [f"#### {key} stand-ins, {HEIGHT_LABEL[mode]}, {sex}: MAE (cm) and verdict (m meets, u unresolved, x misses)", "", md(head, rws), ""]
    out += ["### Synthetic held-out sets", ""]
    for s, block in full["synthetic"].items():
        for k, after in block["estimators"]["full pipeline"].items():
            mode, sex = k.split("/")
            bs = res.get("before_synth", {}).get(s, {})
            got, scored = within(after, None)
            bo = bs.get("old_truth", {}).get(k)
            bgot = within(bo, None) if bo else ("", "")
            title = f"#### {s}, {HEIGHT_LABEL[mode]}, {sex}: answered {after['answered']} of {after['subjects']}"
            out += [f"{title}; MAE within target on {got} of {scored} (before {bgot[0]} of {bgot[1]})", ""]
            ch = block.get("change", {}).get(k, {})
            head = ["Measure", "Target (cm)", "Before, its own truth", "After, arms-down truth", "After", "Change [95% CI]", "Change"]
            rws = []
            for n, e in after["measures"].items():
                o = (bo or {}).get("measures", {}).get(n)
                c = ch.get(n)
                rws.append(
                    [
                        f"`{n}`",
                        f"{e['target']:.1f}",
                        cell(o) if o else "",
                        cell(e),
                        e["verdict"],
                        f"{c['change']:+.2f} [{c['ci'][0]:+.2f}, {c['ci'][1]:+.2f}]" if c else "",
                        c["verdict"] if c else "",
                    ]
                )
            out += [md(head, rws), ""]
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
    p.add_argument("--self-offset", nargs=2, type=float, metavar=("WOMEN", "MEN"), help="the mean over-report of a reported height, for `self_corrected`")
    c = sub.add_parser("compare")
    c.add_argument("--ansur", type=Path, required=True)
    c.add_argument("--fits", type=Path, required=True, help="the oracle fits' folder (fit_sample.json, fit_<run>_<sex>.jsonl)")
    c.add_argument("--sets", type=Path, required=True, help="holds ansur432, ansur432-wide and synth-down/<set> (truth.json per subject)")
    c.add_argument("--pred", type=Path, required=True, help="the predict outputs, <tag>-<set>.jsonl")
    c.add_argument("--models", nargs="+", required=True, help="TAG=MODEL_DIR")
    c.add_argument("--before", nargs="*", help="STANDIN=FILE.jsonl: the full-pipeline estimates of the estimator before (dataset_validation.photos estimate)")
    c.add_argument("--before-synth", type=Path, help="the folder of the benchmark runs before, <set>-anny_fit_v1/subjects.csv")
    c.add_argument("--full-tag", help="the model whose full-pipeline runs --full and --full-synth hold")
    c.add_argument("--full", nargs="*", help="STANDIN=FILE.jsonl: that model's full-pipeline estimates on the held-out half")
    c.add_argument("--full-synth", type=Path, help="the folder of its benchmark runs, <tag>-<set>/subjects.csv")
    c.add_argument("--out", type=Path, required=True)
    r = sub.add_parser("tables")
    r.add_argument("results", type=Path)
    r.add_argument("--tag", required=True, help="the model whose per-measure tables are written")
    r.add_argument("--tags", nargs="+", help="models shown side by side in the counts table (default: the one)")
    r.add_argument("--out", type=Path, required=True)
    r.add_argument("--final", nargs="*", metavar="LABEL=TAG", help="the report's tables (needs a compare run with --full-tag): the fixes as LABEL=TAG, in order")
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
        if args.final is not None:
            text = render_final(res, [tuple(x.split("=", 1)) for x in args.final])
        else:
            text = render(res, args.tag, args.tags or [args.tag])
        args.out.write_text(text, encoding="utf-8")
        print(f"wrote {args.out}", file=sys.stderr)
        return 0
    if args.stage == "tune":
        write_tuning(args.model, json.loads(args.results.read_text(encoding="utf-8")), args.tag)
        print(f"wrote the weight gate into {args.model / 'meta.json'}", file=sys.stderr)
        return 0
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
