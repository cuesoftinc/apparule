"""Runs the production estimator on every subject and scores it against the truth.

    python -m benchmark.run DATA_DIR [--out RESULTS_DIR] [--limit N] [--heights exact|typed|both]

The estimator is called exactly as the service calls it: CapturePipeline._measure with
the two encoded photos, the height and the template's measure names. Every subject is scored at
its exact stature and with a typed one (what a user would enter: the stature off by up to 2 cm,
rounded to the nearest cm or the nearest inch), and both are reported. Writes results.md (the
tables), results.csv and results_typed.csv (per measure), pooled.csv, tail.csv and subjects.csv (every error).
Run it from api/segmentation (the package imports as `benchmark`).
"""

import argparse
import datetime as dt
import sys
import time
import zlib
from collections import Counter
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

from benchmark import scoring
from benchmark.dataset import Subject, load_dataset
from benchmark.fields import TEMPLATES

NOTE_SYNTHETIC = "The bodies are Anny meshes rendered as photos; the truth is taped on the mesh. These are not scores on real people."
TYPED_NOISE_CM = 2.0  # a typed height is the stature plus a uniform error in this range, then rounded
CM_PER_IN = 2.54


@dataclass
class Run:
    subjects: list[Subject]
    mode: str = "exact"
    records: list[scoring.Record] = field(default_factory=list)
    qc_failures: list[tuple[str, str, str]] = field(default_factory=list)  # subject, pose, code
    refusals: dict[str, str] = field(default_factory=dict)  # subject -> why the estimator refused it (code not_measurable only)
    suspect_height: list[str] = field(default_factory=list)
    heights: dict[str, float] = field(default_factory=dict)  # the height each subject was scored with
    seconds: list[float] = field(default_factory=list)  # wall-clock time of each subject's estimate, QC included

    @property
    def scored_subjects(self) -> int:
        return len({r.subject for r in self.records})


def typed_height(subject_id: str, stature_cm: float) -> float:
    """A realistic typed height: the stature plus a uniform error of up to 2 cm, rounded to the nearest cm or
    (for half the subjects, by a fixed hash of the id) the nearest inch. Deterministic per subject."""
    rng = np.random.default_rng(zlib.crc32(subject_id.encode()))
    noisy = stature_cm + rng.uniform(-TYPED_NOISE_CM, TYPED_NOISE_CM)
    unit = CM_PER_IN if rng.random() < 0.5 else 1.0
    return float(np.clip(round(noisy / unit) * unit, 100.0, 230.0))


def height_for(subject: Subject, mode: str) -> float:
    return subject.height_cm if mode == "exact" else typed_height(subject.id, subject.height_cm)


def measure_subject(pipeline, subject: Subject, height_cm: float | None = None, weight_kg: float | None = None) -> dict:
    """The estimator's result for one subject, as the service computes it (with the weight the person typed, when given)."""
    images = {"front": subject.image("front"), "side": subject.image("side")}
    names = [n for n in TEMPLATES[subject.sex] if n in subject.truth_cm]
    height = subject.height_cm if height_cm is None else height_cm
    msg = {"height_cm": height, "template": subject.sex, "measures": [{"name": n} for n in names]}
    return pipeline._measure(images, msg if weight_kg is None else msg | {"weight_kg": weight_kg})


def run_subjects(pipeline, subjects: list[Subject], mode: str = "exact") -> Run:
    run = Run(subjects, mode)
    for s in subjects:
        run.heights[s.id] = height = height_for(s, mode)
        started = time.perf_counter()
        result = measure_subject(pipeline, s, height)
        run.seconds.append(time.perf_counter() - started)
        if result["status"] != "measured":
            qc = result["qc"]
            run.qc_failures.append((s.id, qc["pose"], qc["code"]))
            if qc["code"] == "not_measurable" and (why := getattr(pipeline, "last_refusal", None)):
                run.refusals[s.id] = why
            continue
        if result["meta"].get("height_suspect"):
            run.suspect_height.append(s.id)
        got = {m["name"]: m for m in result["measurements"]}
        for name, truth in s.truth_cm.items():
            m = got.get(name)
            run.records.append(scoring.Record(s.id, s.sex, name, truth, None if m is None else m["value_cm"], None if m is None else m["confidence"]))
    return run


def label_of(subjects: list[Subject]) -> str:
    sources = {s.source for s in subjects}
    if sources == {"synthetic-anny"}:
        return "SYNTHETIC"
    if sources == {"tape"}:
        return "TAPE"
    return "MIXED (SYNTHETIC and TAPE)"


def report(runs: list[Run], method: str, thresholds: str, data_name: str) -> str:
    """The report for one or two runs of the same subjects (exact and typed heights)."""
    first = runs[0]
    label = label_of(first.subjects)
    n = len(first.subjects)
    lines = [
        f"# {label} baseline: {method} against known measurements",
        "",
        f"**{label}.** " + (NOTE_SYNTHETIC if label == "SYNTHETIC" else "Scores against tape measurements."),
        "",
        f"- Dataset: `{data_name}`, {n} subjects ({sum(s.sex == 'women' for s in first.subjects)} women, {sum(s.sex == 'men' for s in first.subjects)} men)",
        f"- Estimator: `{method}`, QC thresholds `{thresholds}`, called as production calls it",
        f"- Run on {dt.date.today().isoformat()}; error is estimate minus truth, so a negative bias reads short",
        "- Target (C21, a dated default): mean absolute error at most 2.0 cm on circumferences and 1.5 cm on lengths",
        "- Heights: exact is the mesh's stature to 0.1 cm; typed is the stature off by up to 2 cm, rounded to the nearest cm or inch, as a user types it",
    ]
    for run in runs:
        scored = f"subjects scored {run.scored_subjects} of {n} (coverage {run.scored_subjects / n:.1%})"
        lines.append(
            f"- {run.mode.capitalize()} height: {scored}; QC failures {len(run.qc_failures)}; height flagged suspect {len(run.suspect_height)}"
            + (f"; time per capture median {np.median(run.seconds):.2f} s, mean {np.mean(run.seconds):.2f} s" if run.seconds else "")
        )
    lines.append("")
    for run in runs:
        if run.qc_failures:
            by_code = Counter((pose, code) for _, pose, code in run.qc_failures)
            lines += [f"## QC failures ({run.mode} height)", "", "| Pose | Code | Subjects |", "| --- | --- | ---: |"]
            lines += [f"| {pose} | {code} | {count} |" for (pose, code), count in sorted(by_code.items())]
            lines += ["", "Failed subjects: " + ", ".join(sorted(s for s, _, _ in run.qc_failures))]
            if run.refusals:
                lines += ["", "Refused by the estimator: " + ", ".join(f"{s} ({why})" for s, why in sorted(run.refusals.items()))]
            lines += [""]
    lines += ["## Summary (medians, so no broken measure dominates)", ""]
    for run in runs:
        lines += [f"**{run.mode.capitalize()} height**", "", scoring.pooled_table(scoring.pooled(run.records)), ""]
    lines += ["## Tail (what the medians hide)", ""]
    for run in runs:
        lines += [f"**{run.mode.capitalize()} height**", "", scoring.tail_table(scoring.tails(run.records)), ""]
    exact = scoring.per_measure(first.records)
    if len(runs) == 2:
        lines += ["## Per measure, exact against typed height", "", scoring.compare_table(exact, scoring.per_measure(runs[1].records), "exact", "typed"), ""]
    lines += [f"## Per measure ({first.mode} height)", "", scoring.stats_table(exact), ""]
    within = sum(s.within_target for s in exact)
    lines += [f"{within} of {len(exact)} measures are within target ({first.mode} height).", ""]
    for sex, sex_stats in scoring.by_sex(first.records).items():
        lines += [f"## {sex.capitalize()} only ({first.mode} height)", "", scoring.stats_table(sex_stats), ""]
    return "\n".join(lines)


def build_pipeline(method: str | None = None):
    from estimators import METHODS
    from estimators import build_pipeline as build
    from pose.detector import PoseAnalyzer

    here = Path(__file__).resolve().parent.parent
    analyzer = PoseAnalyzer(str(here / "pose_landmarker.task"), str(here / "selfie_segmenter.tflite"))
    method = method or METHODS[0]
    return build(method, store=None, analyzer=analyzer), analyzer


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("data", type=Path, help="folder of subject folders")
    ap.add_argument("--out", type=Path, default=None, help="where to write results.md, results.csv, subjects.csv (default: print only)")
    ap.add_argument("--limit", type=int, default=0, help="score only the first N subjects")
    ap.add_argument("--method", default=None, help="the estimator, by name (estimators.METHODS); default mediapipe_2d_v2")
    ap.add_argument("--heights", choices=("exact", "typed", "both"), default="both", help="the height given to the estimator")
    args = ap.parse_args(argv)

    subjects = load_dataset(args.data)
    if args.limit:
        subjects = subjects[: args.limit]
    pipeline, analyzer = build_pipeline(args.method)
    try:
        modes = ("exact", "typed") if args.heights == "both" else (args.heights,)
        runs = [run_subjects(pipeline, subjects, m) for m in modes]
    finally:
        analyzer.close()

    from app.config import QC

    md = report(runs, pipeline.method, QC.version, args.data.name)
    print(md)
    if args.out:
        args.out.mkdir(parents=True, exist_ok=True)
        (args.out / "results.md").write_text(md + "\n", encoding="utf-8")
        for run in runs:
            suffix = "" if run.mode == "exact" else "_typed"
            (args.out / f"results{suffix}.csv").write_text(scoring.stats_csv(scoring.per_measure(run.records)), encoding="utf-8")
            (args.out / f"subjects{suffix}.csv").write_text(scoring.records_csv(run.records), encoding="utf-8")
        (args.out / "pooled.csv").write_text(scoring.pooled_csv({r.mode: scoring.pooled(r.records) for r in runs}), encoding="utf-8")
        (args.out / "tail.csv").write_text(scoring.tail_csv({r.mode: scoring.tails(r.records) for r in runs}), encoding="utf-8")
        print(f"\nwrote {args.out}/results.md and the csv files", file=sys.stderr)
    return 0 if all(r.records for r in runs) else 2


if __name__ == "__main__":
    raise SystemExit(main())
