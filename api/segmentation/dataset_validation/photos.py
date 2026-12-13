"""E. The photo estimators on real-shaped bodies, scored against the real people's own tape.

No public set pairs photos of people with their tape. So each subject's body from the oracle fit of C (`all_matched`: an Anny body fitted to
the subject's own ANSUR II tape) is posed as the capture guide asks (front arms 40 to 50 degrees out, side 5 to 12) and rendered as front and
side photos the way the synthetic benchmark renders them. An estimator reads those photos with a height (the measured stature, or the
height the person reported, as a customer types it) and its answer is compared with the subject's ANSUR tape, with the mesh's own tape
(the photo-reading error alone) and with the guess from height and weight. The photos are SYNTHETIC: a mannequin of a real person's shape,
never a photo of a person, so this cannot show what real clothes, hair, light or cameras do.

    render   FIT_DIR --ansur DIR --out SET_DIR [--workers 2] [--run all_matched|all_matched_wide]
    estimate SET_DIR --method anny_fit_v1 --heights exact self --out FILE.jsonl [--workers 2]
    summarise SET_DIR --ansur DIR --estimates NAME=FILE.jsonl ... --out RESULTS.json

Run from api/segmentation with `python -I -c "import sys; sys.path.insert(0, '.'); from dataset_validation.photos import main; raise SystemExit(main())" ...`.
"""

import argparse
import json
import multiprocessing as mp
import sys
import time
from pathlib import Path

import numpy as np

from benchmark.fields import TEMPLATES
from dataset_validation.analysis import interval, verdict
from dataset_validation.ansur import Table, load
from dataset_validation.measure_map import MAP, UNMATCHED, target_of
from dataset_validation.prior import fit_predict

SEED = 20261207
BOOT = 2000
FRONT_DEG = (40.0, 50.0)  # the capture guide's arms (benchmark/synth/generate.py FRONT_DEG, SIDE_DEG)
SIDE_DEG = (5.0, 12.0)
LABEL = "SYNTHETIC photos of an Anny body fitted to a real ANSUR II subject's own tape (C, the oracle fit in meta.fit_run); not a photo of a person"
HEIGHTS = ("exact", "self")  # the measured stature; the height the person reported (Heightin)


def subject_id(sex: str, row: int) -> str:
    return f"ansur_{sex}_{row:04d}"


def matched(sex: str) -> tuple[str, ...]:
    """The template's measures that have an ANSUR II column (direct or proxy)."""
    return tuple(n for n in TEMPLATES[sex] if MAP[n].tier != UNMATCHED)


# ---- render ----------------------------------------------------------------------------------------------------------------------------

_W: dict = {}


def _init_render(size: tuple[int, int]) -> None:
    import torch

    torch.set_num_threads(1)
    from anny_fit.body import FitModel

    _W["model"] = FitModel()
    _W["size"] = size


def render_subject(model, job: dict, size: tuple[int, int]) -> dict:
    """One subject's photos and truth.json content; the measures are the fitted body's, taped with the arms hanging (anny_fit.body.DOWN_DEG),
    and the front-pose mesh's tape is kept under meta.measures_front."""
    from benchmark.body_truth import BodyTape
    from benchmark.synth.anny_body import arm_pose
    from benchmark.synth.generate import HELDOUT, draw_look
    from benchmark.synth.render import render
    from dataset_validation.fit import to_stature

    bodies, sex, stature = model.bodies, job["sex"], job["height_cm"]
    rng = np.random.default_rng([SEED, job["row"], 0 if sex == "women" else 1])
    front_deg, side_deg = float(rng.uniform(*FRONT_DEG)), float(rng.uniform(*SIDE_DEG))
    meshes = {}
    for view, deg in (("front", front_deg), ("side", side_deg)):
        body = bodies.build(job["shape"], arm_pose(bodies, job["shape"], deg, 80))
        meshes[view] = to_stature(body.vertices, body.joints, stature / 100.0)
    v, j = meshes["front"]
    front_truth = BodyTape(v, model.faces, j, bodies.arm_mask, bodies.waist_ring(v)).measure(sex)
    from anny_fit.tape import build_shape, tape_measure

    down = tape_measure(model, build_shape(model, job["shape"], stature / 100.0), sex)
    if any(n not in down for n in TEMPLATES[sex]):
        raise ValueError("the arms-down body cannot be taped")
    look = draw_look(rng, HELDOUT)
    seed = int(rng.integers(1 << 31))
    images = {view: render(meshes[view][0], model.faces, view, bodies.region, look, size, seed + k) for k, view in enumerate(("front", "side"))}
    data = {
        "schema": 1,
        "source": "synthetic-anny",
        "label": LABEL,
        "sex": sex,
        "height_cm": round(stature, 1),
        "measures": {n: round(float(down[n]), 2) for n in TEMPLATES[sex]},
        "meta": {
            "measures_front": front_truth.cm,
            "fit_run": job.get("run", "all_matched"),
            "ansur_row": job["row"],
            "sample_weight": job["weight"],
            "height_self_cm": job["height_self_cm"],
            "weight_kg": job["weight_kg"],
            "weight_self_kg": job["weight_self_kg"],
            "dod_race": job["race"],
            "ansur_cm": job["ansur_cm"],
            "arm_abduction_deg": {"front": round(front_deg, 1), "side": round(side_deg, 1)},
            "phenotype": {k: round(float(x), 4) for k, x in job["shape"].items()},
            "camera": {"vfov_deg": round(look.vfov_deg, 1), "camera_height": round(look.camera_height, 3), "fill": round(look.fill, 3)},
        },
    }
    return {"truth": data, "images": images}


def _render_task(job: dict) -> str:
    import cv2

    folder = Path(job["out"]) / subject_id(job["sex"], job["row"])
    if (folder / "truth.json").exists():
        return f"{folder.name}: kept"
    try:
        res = render_subject(_W["model"], job, _W["size"])
    except Exception as e:  # one body the tape cannot read is recorded, never the end of the run
        return f"{folder.name}: FAILED {type(e).__name__}: {e}"
    folder.mkdir(parents=True, exist_ok=True)
    for view, img in res["images"].items():
        cv2.imwrite(str(folder / f"{view}.jpg"), img, [cv2.IMWRITE_JPEG_QUALITY, 92])
    (folder / "truth.json").write_text(json.dumps(res["truth"], indent=2) + "\n", encoding="utf-8")
    return f"{folder.name}: {res['truth']['height_cm']} cm"


def render_jobs(fit_dir: Path, tables: dict[str, Table], out: Path, run_name: str = "all_matched") -> list[dict]:
    """One job per sampled subject whose oracle fit has a body; the sample weights come from the fit's own sample (fit_sample.json)."""
    sample = json.loads((fit_dir / "fit_sample.json").read_text(encoding="utf-8"))
    jobs = []
    for sex, t in tables.items():
        weights = dict(zip(sample[sex]["rows"], sample[sex]["weights"], strict=True))
        for line in (fit_dir / f"fit_{run_name}_{sex}.jsonl").read_text(encoding="utf-8").splitlines():
            r = json.loads(line)
            if not r.get("final"):
                continue
            i = r["row"]
            jobs.append(
                {
                    "out": str(out),
                    "sex": sex,
                    "row": i,
                    "weight": weights[i],
                    "shape": r["final"]["shape"],
                    "height_cm": float(t.height_cm[i]),
                    "height_self_cm": float(t.height_self_cm[i]),
                    "weight_kg": float(t.weight_kg[i]),
                    "weight_self_kg": float(t.weight_self_kg[i]),
                    "race": int(t.race[i]),
                    "ansur_cm": {n: round(float(t.cm[n][i]), 2) for n in matched(sex)},
                    "run": run_name,
                }
            )
    return jobs


# ---- estimate --------------------------------------------------------------------------------------------------------------------------


def _init_estimate(method: str) -> None:
    import torch

    torch.set_num_threads(1)
    from benchmark.run import build_pipeline

    _W["pipeline"], _W["analyzer"] = build_pipeline(method)


def _estimate_task(job: dict) -> dict:
    from benchmark.dataset import load_subject
    from benchmark.run import measure_subject

    s = load_subject(Path(job["folder"]))
    meta = json.loads((s.path / "truth.json").read_text(encoding="utf-8"))["meta"]
    height = s.height_cm if job["heights"] == "exact" else float(meta["height_self_cm"])
    weight = None if not job.get("weight") else float(meta["weight_kg"] if job["heights"] == "exact" else meta["weight_self_kg"])
    pipeline = _W["pipeline"]
    started = time.perf_counter()
    out = {"id": s.id, "sex": s.sex, "heights": job["heights"], "height_cm": height, "weight_kg": weight}
    try:
        result = measure_subject(pipeline, s, height, weight)
    except Exception as e:  # recorded, never the end of the run
        return out | {"status": "error", "error": f"{type(e).__name__}: {e}", "seconds": time.perf_counter() - started}
    out |= {"status": result["status"], "seconds": time.perf_counter() - started}
    if result["status"] != "measured":
        out |= {"qc": result.get("qc"), "refusal": getattr(pipeline, "last_refusal", None)}
    else:
        out |= {
            "height_suspect": bool(result["meta"].get("height_suspect")),
            "cm": {m["name"]: m["value_cm"] for m in result["measurements"]},
        }
    return out


def estimate(set_dir: Path, method: str, heights: tuple[str, ...], out: Path, workers: int, weight: bool = False) -> int:
    """Every subject at every height, appended to `out` as it lands; subjects already in `out` are kept (a run resumes). With `weight` the
    capture carries the weight that goes with the height (measured with the stature, reported with the reported height)."""
    done = set()
    if out.exists():
        done = {(r["id"], r["heights"]) for r in map(json.loads, out.read_text(encoding="utf-8").splitlines())}
    folders = sorted(p for p in set_dir.iterdir() if (p / "truth.json").exists())
    jobs = [{"folder": str(p), "heights": h, "weight": weight} for h in heights for p in folders if (p.name, h) not in done]
    print(f"{method}: {len(jobs)} captures to read ({len(done)} kept)", flush=True)
    started = time.time()
    with mp.get_context("spawn").Pool(workers, _init_estimate, (method,)) as pool:
        for k, res in enumerate(pool.imap_unordered(_estimate_task, jobs, chunksize=1), 1):
            res["method"] = method
            with out.open("a", encoding="utf-8") as f:
                f.write(json.dumps(res) + "\n")
            if k % 20 == 0:
                print(f"{method} {k}/{len(jobs)} {time.time() - started:.0f} s", flush=True)
    return len(jobs)


# ---- summarise -------------------------------------------------------------------------------------------------------------------------


def weighted(values: np.ndarray, w: np.ndarray, idx: np.ndarray) -> dict:
    """Weighted mean with its 95% interval over subjects (the bootstrap draws are row indices into `values`)."""
    point = float((values * w).sum() / w.sum())
    draws = (values[idx] * w[idx]).sum(axis=1) / w[idx].sum(axis=1)
    return {"value": point, "ci": interval(draws)}


def score(err: np.ndarray, w: np.ndarray, name: str, seed: int = SEED) -> dict:
    """MAE and bias with intervals, the weighted share within the target and the verdict, of errors (estimate minus tape) of one measure."""
    idx = np.random.default_rng(seed).integers(0, len(err), (BOOT, len(err)))
    a = np.abs(err)
    mae = weighted(a, w, idx)
    target = target_of(name)
    return {
        "n": int(len(err)),
        "mae": mae,
        "bias": weighted(err, w, idx),
        "within_target": float((w * (a <= target)).sum() / w.sum()),
        "target": target,
        "verdict": verdict(mae["ci"], target),
    }


def worst(rows: list[dict], est: np.ndarray, tape: np.ndarray, k: int = 5) -> list[dict]:
    """The `k` subjects with the largest error against the tape, largest first."""
    items = [{"id": r["id"], "error_cm": round(float(x - y), 2), "estimate": float(x), "tape": float(y)} for r, x, y in zip(rows, est, tape, strict=True)]
    return sorted(items, key=lambda d: -abs(d["error_cm"]))[:k]


def read_set(set_dir: Path) -> dict[str, dict]:
    return {p.name: json.loads((p / "truth.json").read_text(encoding="utf-8")) for p in sorted(set_dir.iterdir()) if (p / "truth.json").exists()}


def prior_guess(tables: dict[str, Table], truths: dict[str, dict]) -> dict[str, dict[str, dict[str, float]]]:
    """Per subject, per measure: the height-and-weight guess fitted on every ANSUR subject of the sex outside the sample, on the measured
    stature and weight (`exact`), or on the height and weight the people reported (`self`), the guess a customer's typed inputs give."""
    out: dict[str, dict[str, dict[str, float]]] = {"exact": {}, "self": {}}
    for sex, t in tables.items():
        ids = [k for k, v in truths.items() if v["sex"] == sex]
        rows = np.array([truths[k]["meta"]["ansur_row"] for k in ids], dtype=int)
        train = np.ones(t.n, dtype=bool)
        train[rows] = False
        inputs = {"exact": (t.height_cm, t.weight_kg), "self": (t.height_self_cm, t.weight_self_kg)}
        for n in matched(sex):
            for mode, (h, w) in inputs.items():
                ok = train & np.isfinite(t.cm[n]) & np.isfinite(h) & np.isfinite(w)
                pred = fit_predict("height_weight", (h[ok], w[ok], t.cm[n][ok]), (h[rows], w[rows]))
                for k, p in zip(ids, pred, strict=True):
                    out[mode].setdefault(k, {})[n] = float(p)
    return out


def summarise(set_dir: Path, tables: dict[str, Table], estimates: dict[str, Path]) -> dict:
    """Per estimator, height and sex: coverage, and per measure the error against ANSUR's tape and against the mesh's, beside the guess from
    height and weight and the mesh's own error on the same subjects (those the estimator answered)."""
    truths = read_set(set_dir)
    guess = prior_guess(tables, truths)
    out: dict = {"subjects": {s: sum(v["sex"] == s for v in truths.values()) for s in TEMPLATES}, "estimators": {}}
    for label, path in estimates.items():
        records = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]
        per_est: dict = {}
        for heights in HEIGHTS:
            for sex in TEMPLATES:
                recs = [r for r in records if r["heights"] == heights and r["sex"] == sex]
                if not recs:
                    continue
                answered = [r for r in recs if r["status"] == "measured"]
                refusals: dict[str, int] = {}
                for r in recs:
                    if r["status"] != "measured":
                        why = r.get("refusal") or (r.get("qc") or {}).get("code") or r.get("error", "error")
                        refusals[why] = refusals.get(why, 0) + 1
                block = {
                    "subjects": len(recs),
                    "answered": len(answered),
                    "refused": refusals,
                    "seconds_median": float(np.median([r["seconds"] for r in recs])),
                    "measures": {},
                }
                for n in matched(sex):
                    rows = [r for r in answered if n in r["cm"]]
                    if len(rows) < 2:
                        continue
                    t = [truths[r["id"]] for r in rows]
                    w = np.array([x["meta"]["sample_weight"] for x in t])
                    est = np.array([r["cm"][n] for r in rows])
                    tape = np.array([x["meta"]["ansur_cm"][n] for x in t])
                    mesh = np.array([x["measures"][n] for x in t])
                    prior = np.array([guess[heights][r["id"]][n] for r in rows])
                    block["measures"][n] = {
                        "tier": MAP[n].tier,
                        "estimate_vs_tape": score(est - tape, w, n),
                        "estimate_vs_mesh": score(est - mesh, w, n),
                        "mesh_vs_tape": score(mesh - tape, w, n),
                        "guess_vs_tape": score(prior - tape, w, n),
                        "worst": worst(rows, est, tape),
                    }
                per_est[f"{heights}/{sex}"] = block
        out["estimators"][label] = per_est
    return out


def read_records(path: Path) -> list[dict]:
    """A benchmark subjects.csv as rows with numbers; a measure the estimator did not return has estimate None."""
    import csv

    with path.open(encoding="utf-8", newline="") as f:
        return [r | {"truth_cm": float(r["truth_cm"]), "estimate_cm": float(r["estimate_cm"]) if r["estimate_cm"] else None} for r in csv.DictReader(f)]


def synthetic_summary(set_dir: Path, results: dict[str, Path], train_dir: Path) -> dict:
    """A synthetic set scored by the benchmark (results: estimator label to its benchmark.run output folder): per height, sex and measure,
    the MAE with its interval and the share within target, beside the guess from height and Anny's mass fitted on the training set
    (fed the same typed height the estimator was given)."""
    from benchmark.run import typed_height
    from dataset_validation.synthetic import load as load_synthetic

    truths = {p.name: json.loads((p / "truth.json").read_text(encoding="utf-8")) for p in sorted(set_dir.iterdir()) if (p / "truth.json").exists()}
    train = load_synthetic(train_dir)
    out: dict = {"subjects": {s: sum(t["sex"] == s for t in truths.values()) for s in TEMPLATES}, "estimators": {}}
    for label, folder in results.items():
        per: dict = {}
        for heights, name in (("exact", "subjects.csv"), ("typed", "subjects_typed.csv")):
            recs = read_records(folder / name)
            for sex in TEMPLATES:
                answered = sorted({r["subject"] for r in recs if r["sex"] == sex})
                block = {"subjects": out["subjects"][sex], "answered": len(answered), "measures": {}}
                ids = [k for k, t in truths.items() if t["sex"] == sex]
                stature = np.array([truths[k]["height_cm"] for k in ids])
                given = stature if heights == "exact" else np.array([typed_height(k, h) for k, h in zip(ids, stature, strict=True)])
                mass = np.array([truths[k]["meta"]["bmi_anny"] for k in ids]) * (stature / 100.0) ** 2
                t = train[sex]
                for n in TEMPLATES[sex]:
                    rows = [r for r in recs if r["sex"] == sex and r["measure"] == n and r["estimate_cm"] is not None]
                    if len(rows) < 2:
                        continue
                    err = np.array([r["estimate_cm"] - r["truth_cm"] for r in rows])
                    w = np.ones(len(rows))
                    guess = dict(zip(ids, fit_predict("height_weight", (t.height_cm, t.weight_kg, t.cm[n]), (given, mass)), strict=True))
                    g_err = np.array([guess[r["subject"]] - r["truth_cm"] for r in rows])
                    block["measures"][n] = {"estimate_vs_truth": score(err, w, n), "guess_vs_truth": score(g_err, w, n)}
                per[f"{heights}/{sex}"] = block
        out["estimators"][label] = per
    return out


def cell(sc: dict) -> str:
    """MAE [95% interval] (cm)."""
    m = sc["mae"]
    return f"{m['value']:.2f} [{m['ci'][0]:.2f}, {m['ci'][1]:.2f}]"


def share(sc: dict) -> str:
    return f"{sc['within_target']:.0%}"


def md(head: list[str], rows: list[list[str]]) -> str:
    align = ["---" if i == 0 else "---:" for i in range(len(head))]
    return "\n".join("| " + " | ".join(r) + " |" for r in [head, align, *rows])


def photo_table(res: dict, heights: str, sex: str, main: str = "anny_fit_v1", old: str = "mediapipe_2d_v2") -> str:
    """One sex at one height: the estimator against the real tape beside the guess and the old estimator, and its error split into
    the mesh's own gap to the tape and the photo reading."""
    est = res["estimators"][main][f"{heights}/{sex}"]
    prev = res["estimators"].get(old, {}).get(f"{heights}/{sex}")
    rows = []
    for n, m in est["measures"].items():
        e, g = m["estimate_vs_tape"], m["guess_vs_tape"]
        o = prev["measures"].get(n) if prev else None
        rows.append(
            [
                f"`{n}`",
                m["tier"],
                f"{e['target']:.1f}",
                cell(e),
                share(e),
                e["verdict"],
                cell(g),
                share(g),
                cell(o["estimate_vs_tape"]) if o else "none",
                f"{m['mesh_vs_tape']['mae']['value']:.2f}",
                f"{m['estimate_vs_mesh']['mae']['value']:.2f}",
            ]
        )
    head = [
        "Measure",
        "Match",
        "Target (cm)",
        f"{main} MAE (cm) [95% CI]",
        "Within target",
        "Result",
        "Height-and-weight guess MAE [95% CI]",
        "Guess within target",
        f"{old} MAE [95% CI]",
        "Fitted body against tape (cm)",
        "Photo reading against fitted body (cm)",
    ]
    return md(head, rows)


def synthetic_table(res: dict, heights: str, sex: str, main: str = "anny_fit_v1", old: str = "mediapipe_2d_v2") -> str:
    est = res["estimators"][main][f"{heights}/{sex}"]
    prev = res["estimators"].get(old, {}).get(f"{heights}/{sex}")
    rows = []
    for n, m in est["measures"].items():
        e, g = m["estimate_vs_truth"], m["guess_vs_truth"]
        o = prev["measures"].get(n) if prev else None
        rows.append([f"`{n}`", f"{e['target']:.1f}", cell(e), share(e), e["verdict"], cell(g), share(g), cell(o["estimate_vs_truth"]) if o else "none"])
    head = ["Measure", "Target (cm)", f"{main} MAE (cm) [95% CI]", "Within target", "Result", "Height-and-weight guess MAE [95% CI]", "Guess within target", f"{old} MAE [95% CI]"]
    return md(head, rows)


def verdict_counts(res: dict, key: str, heights: str, sex: str, main: str = "anny_fit_v1", field: str = "estimate_vs_tape") -> dict[str, int]:
    out = {"meets": 0, "unresolved": 0, "misses": 0}
    for m in res["estimators"][main][f"{heights}/{sex}"]["measures"].values():
        out[m[field]["verdict"]] += 1
    return out


# ---- main ------------------------------------------------------------------------------------------------------------------------------


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="stage", required=True)
    r = sub.add_parser("render")
    r.add_argument("fit_dir", type=Path)
    r.add_argument("--ansur", type=Path, required=True)
    r.add_argument("--out", type=Path, required=True)
    r.add_argument("--workers", type=int, default=2)
    r.add_argument("--size", default="960x1280")
    r.add_argument("--limit", type=int, default=0)
    r.add_argument("--run", default="all_matched", help="the oracle fit whose bodies are photographed (all_matched or all_matched_wide)")
    e = sub.add_parser("estimate")
    e.add_argument("set_dir", type=Path)
    e.add_argument("--method", required=True)
    e.add_argument("--heights", nargs="+", choices=HEIGHTS, default=list(HEIGHTS))
    e.add_argument("--out", type=Path, required=True)
    e.add_argument("--workers", type=int, default=2)
    e.add_argument("--weight", action="store_true", help="give the estimator the weight too, as a customer who types it")
    tb = sub.add_parser("table")
    tb.add_argument("results", type=Path, help="the JSON of summarise or synthetic")
    tb.add_argument("--heights", required=True)
    tb.add_argument("--sex", required=True, choices=sorted(TEMPLATES))
    y = sub.add_parser("synthetic")
    y.add_argument("set_dir", type=Path)
    y.add_argument("--train", type=Path, required=True)
    y.add_argument("--results", nargs="+", required=True, help="LABEL=BENCHMARK_OUT_DIR")
    y.add_argument("--out", type=Path, required=True)
    s = sub.add_parser("summarise")
    s.add_argument("set_dir", type=Path)
    s.add_argument("--ansur", type=Path, required=True)
    s.add_argument("--estimates", nargs="+", required=True, help="LABEL=FILE.jsonl")
    s.add_argument("--out", type=Path, required=True)
    args = ap.parse_args(argv)

    if args.stage == "render":
        jobs = render_jobs(args.fit_dir, load(args.ansur), args.out, args.run)
        if args.limit:
            jobs = jobs[: args.limit]
        args.out.mkdir(parents=True, exist_ok=True)
        size = tuple(int(x) for x in args.size.split("x"))
        failed = 0
        with mp.get_context("spawn").Pool(args.workers, _init_render, (size,)) as pool:
            for k, line in enumerate(pool.imap_unordered(_render_task, jobs, chunksize=1), 1):
                failed += "FAILED" in line
                print(f"{k}/{len(jobs)} {line}", flush=True)
        print(f"rendered {len(jobs) - failed} of {len(jobs)}", flush=True)
        return 0 if failed < len(jobs) else 1
    if args.stage == "estimate":
        n = estimate(args.set_dir, args.method, tuple(args.heights), args.out, args.workers, args.weight)
        print(f"read {n} captures into {args.out}", flush=True)
        return 0
    if args.stage == "table":
        res = json.loads(args.results.read_text(encoding="utf-8"))
        first = next(iter(next(iter(res["estimators"].values())).values()))["measures"]
        kind = synthetic_table if "estimate_vs_truth" in next(iter(first.values())) else photo_table
        print(kind(res, args.heights, args.sex))
        return 0
    if args.stage == "synthetic":
        res = synthetic_summary(args.set_dir, {k: Path(v) for k, v in (x.split("=", 1) for x in args.results)}, args.train)
        args.out.write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8")
        print(f"wrote {args.out}", flush=True)
        return 0
    estimates = dict(x.split("=", 1) for x in args.estimates)
    res = summarise(args.set_dir, load(args.ansur), {k: Path(v) for k, v in estimates.items()})
    if not any(res["estimators"].values()):
        print("no estimate read", file=sys.stderr)
        return 1
    args.out.write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8")
    print(f"wrote {args.out}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
