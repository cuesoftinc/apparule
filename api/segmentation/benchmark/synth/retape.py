"""Re-tapes the truth of synthetic sets with both arms hanging (anny_fit.body.DOWN_DEG), the posture the truth is now taped in.

    python -m benchmark.synth.retape set SRC_DIR DST_DIR [--workers 4]        a subject-folder set, copied with its truth.json re-taped
    python -m benchmark.synth.retape npz SRC.npz DST.npz [--workers 4]        the arrays of anny_fit.dataset, measures replaced

Each body is rebuilt from the phenotype its truth.json (or the arrays) recorded, scaled to the recorded stature, posed arms down and taped
by benchmark.body_truth.BodyTape. A set's truth.json keeps the old values under meta.measures_front (taped on the front-pose mesh, the
earlier definition) and states the pose in meta.truth_pose. `--check N` re-tapes the first N bodies in their recorded front pose too and
prints how far that lands from the stored truth, which says the rebuild is the body that was taped. Needs torch and anny.
"""

import argparse
import json
import multiprocessing as mp
import shutil
import sys
import time
from pathlib import Path

import numpy as np

from benchmark.body_truth import TRUTH_DEFINITIONS
from benchmark.fields import ALL_NAMES, TEMPLATES

TRUTH_POSE = "arms hanging 5 degrees from the sides (anny_fit.body.DOWN_DEG)"
_W: dict = {}


def _init() -> None:
    import torch

    torch.set_num_threads(1)
    from anny_fit.body import FitModel

    _W["model"] = FitModel()


def tape_down(model, sex: str, phenotype: dict[str, float], stature_cm: float) -> dict[str, float]:
    """The template's measures of the body with this phenotype, scaled to the stature and taped with the arms hanging; {} when it cannot be read."""
    from anny_fit.tape import build_shape, tape_measure

    return tape_measure(model, build_shape(model, phenotype, stature_cm / 100.0), sex)


def tape_front(model, sex: str, phenotype: dict[str, float], stature_cm: float, front_deg: float) -> dict[str, float]:
    """The same body taped the earlier way: on the front-pose mesh at its recorded arm angle (benchmark.synth.generate)."""
    from benchmark.body_truth import BodyTape, MeasureError
    from benchmark.synth.anny_body import arm_pose
    from dataset_validation.fit import to_stature

    bodies = model.bodies
    body = bodies.build(phenotype, arm_pose(bodies, phenotype, front_deg, 80))
    v, j = to_stature(body.vertices, body.joints, stature_cm / 100.0)
    try:
        return BodyTape(v, model.faces, j, bodies.arm_mask, bodies.waist_ring(v)).measure(sex).cm
    except MeasureError:
        return {}


def _task(job: dict) -> dict:
    model = _W["model"]
    out = {"key": job["key"]}
    try:
        out["down"] = tape_down(model, job["sex"], job["phenotype"], job["stature_cm"])
        if job.get("check"):
            out["front"] = tape_front(model, job["sex"], job["phenotype"], job["stature_cm"], job["front_deg"])
    except Exception as e:  # one body the tape cannot read is recorded, never the end of the run
        out["error"] = f"{type(e).__name__}: {e}"
    return out


def run(jobs: list[dict], workers: int) -> dict[str, dict]:
    done: dict[str, dict] = {}
    started = time.time()
    with mp.get_context("spawn").Pool(workers, _init) as pool:
        for k, res in enumerate(pool.imap_unordered(_task, jobs, chunksize=4), 1):
            done[res["key"]] = res
            if k % 200 == 0 or k == len(jobs):
                print(f"retaped {k}/{len(jobs)} {time.time() - started:.0f} s", flush=True)
    return done


def report_check(jobs: list[dict], done: dict[str, dict], stored: dict[str, dict[str, float]]) -> None:
    """How far the rebuilt body taped in its recorded front pose lands from the stored truth, and how far arms down moves each measure."""
    rebuild, pose = {}, {}
    for j in jobs:
        r = done[j["key"]]
        if not j.get("check") or not r.get("front") or not r.get("down"):
            continue
        for n, v in r["front"].items():
            if n in stored[j["key"]]:
                rebuild.setdefault(n, []).append(v - stored[j["key"]][n])
            if n in r["down"]:
                pose.setdefault(n, []).append(r["down"][n] - v)
    for n in ALL_NAMES:
        if n in rebuild:
            a, p = np.array(rebuild[n]), np.array(pose[n])
            p5, p95 = np.percentile(p, [5, 95])
            print(f"  {n:24s} rebuild max |front - stored| {np.abs(a).max():5.2f} cm (n {len(a)}); arms down minus front: mean {p.mean():+6.2f}, p5 {p5:+6.2f}, p95 {p95:+6.2f}")


def retape_set(src: Path, dst: Path, workers: int, check: int) -> int:
    folders = sorted(p for p in src.iterdir() if (p / "truth.json").exists())
    truths = {p.name: json.loads((p / "truth.json").read_text(encoding="utf-8")) for p in folders}
    jobs = []
    for k, (name, t) in enumerate(truths.items()):
        jobs.append(
            {
                "key": name,
                "sex": t["sex"],
                "phenotype": t["meta"]["phenotype"],
                "stature_cm": float(t["height_cm"]),
                "front_deg": float(t["meta"]["arm_abduction_deg"]["front"]),
                "check": k < check,
            }
        )
    done = run(jobs, workers)
    report_check(jobs, done, {k: t["measures"] for k, t in truths.items()})
    dst.mkdir(parents=True, exist_ok=True)
    failed = 0
    for p in folders:
        r = done[p.name]
        t = truths[p.name]
        if not r.get("down") or any(n not in r["down"] for n in TEMPLATES[t["sex"]]):
            failed += 1
            print(f"  {p.name}: not re-taped ({r.get('error', 'a landmark was not found')})", file=sys.stderr)
            continue
        (dst / p.name).mkdir(exist_ok=True)
        for view in ("front", "side"):
            shutil.copy2(p / f"{view}.jpg", dst / p.name / f"{view}.jpg")
        t = dict(t)
        t["meta"] = dict(t["meta"], measures_front=t["meta"].get("measures_front", t["measures"]), truth_pose=TRUTH_POSE, truth_definitions=TRUTH_DEFINITIONS)
        t["measures"] = {n: round(float(r["down"][n]), 2) for n in TEMPLATES[t["sex"]]}
        t["label"] = "SYNTHETIC: an Anny mesh, taped with the arms hanging, rendered; not a real person"
        (dst / p.name / "truth.json").write_text(json.dumps(t, indent=2) + "\n", encoding="utf-8")
    print(f"{len(folders) - failed} of {len(folders)} subjects re-taped into {dst}", flush=True)
    return failed


def retape_npz(src: Path, dst: Path, workers: int, check: int) -> int:
    from anny_fit.dataset import PARAMS, SEXES, Arrays

    arrays = Arrays.load(src)
    jobs = []
    for i in range(len(arrays)):
        phenotype = {k: float(v) for k, v in zip(PARAMS, arrays.params[i], strict=True) if np.isfinite(v)}
        jobs.append(
            {
                "key": str(i),
                "sex": SEXES[int(arrays.sex[i])],
                "phenotype": phenotype,
                "stature_cm": float(arrays.height_cm[i]),
                "front_deg": float(arrays.arm_deg[i, 0]),
                "check": i < check,
            }
        )
    done = run(jobs, workers)
    stored = {str(i): {n: float(arrays.measures[i, j]) for j, n in enumerate(ALL_NAMES) if np.isfinite(arrays.measures[i, j])} for i in range(len(arrays))}
    report_check(jobs, done, stored)
    measures = np.full_like(arrays.measures, np.nan)
    keep = []
    for i in range(len(arrays)):
        r = done[str(i)]
        names = TEMPLATES[SEXES[int(arrays.sex[i])]]
        if r.get("down") and all(n in r["down"] for n in names):
            keep.append(i)
            for n in names:
                measures[i, ALL_NAMES.index(n)] = r["down"][n]
    from dataclasses import replace

    out = replace(arrays, measures=measures).take(np.array(keep, dtype=int))
    dst.parent.mkdir(parents=True, exist_ok=True)
    out.save(dst)
    print(f"{len(keep)} of {len(arrays)} captures re-taped into {dst}", flush=True)
    return len(arrays) - len(keep)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("kind", choices=["set", "npz"])
    ap.add_argument("src", type=Path)
    ap.add_argument("dst", type=Path)
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--check", type=int, default=0, help="also re-tape the first N in their recorded front pose against the stored truth")
    args = ap.parse_args(argv)
    if args.dst.resolve() == args.src.resolve():
        sys.exit("the re-taped copy must not overwrite its source")
    failed = (retape_set if args.kind == "set" else retape_npz)(args.src, args.dst, args.workers, args.check)
    return 0 if failed == 0 else 3


if __name__ == "__main__":
    raise SystemExit(main())
