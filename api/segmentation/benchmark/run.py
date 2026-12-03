"""Runs the production estimator on every subject and scores it against the truth.

    python -m benchmark.run DATA_DIR [--out RESULTS_DIR] [--limit N]

The estimator is called exactly as the service calls it: CapturePipeline._measure with
the two encoded photos, the height and the template's measure names. Writes
results.md (the table), results.csv (per measure) and subjects.csv (every error).
Run it from api/segmentation (the package imports as `benchmark`).
"""

import argparse
import datetime as dt
import sys
from collections import Counter
from dataclasses import dataclass, field
from pathlib import Path

from benchmark import scoring
from benchmark.dataset import Subject, load_dataset
from benchmark.fields import TEMPLATES

NOTE_SYNTHETIC = "The bodies are Anny meshes rendered as photos; the truth is taped on the mesh. These are not scores on real people."


@dataclass
class Run:
    subjects: list[Subject]
    records: list[scoring.Record] = field(default_factory=list)
    qc_failures: list[tuple[str, str, str]] = field(default_factory=list)  # subject, pose, code
    suspect_height: list[str] = field(default_factory=list)

    @property
    def scored_subjects(self) -> int:
        return len({r.subject for r in self.records})


def measure_subject(pipeline, subject: Subject) -> dict:
    """The estimator's result for one subject, as the service computes it."""
    images = {"front": subject.image("front"), "side": subject.image("side")}
    names = [n for n in TEMPLATES[subject.sex] if n in subject.truth_cm]
    return pipeline._measure(images, {"height_cm": subject.height_cm, "measures": [{"name": n} for n in names]})


def run_subjects(pipeline, subjects: list[Subject]) -> Run:
    run = Run(subjects)
    for s in subjects:
        result = measure_subject(pipeline, s)
        if result["status"] != "measured":
            qc = result["qc"]
            run.qc_failures.append((s.id, qc["pose"], qc["code"]))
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


def report(run: Run, method: str, thresholds: str, data_name: str) -> str:
    label = label_of(run.subjects)
    n = len(run.subjects)
    stats = scoring.per_measure(run.records)
    pooled = scoring.pooled(run.records)
    lines = [
        f"# {label} baseline: mediapipe_2d_v2 against known measurements",
        "",
        f"**{label}.** " + (NOTE_SYNTHETIC if label == "SYNTHETIC" else "Scores against tape measurements."),
        "",
        f"- Dataset: `{data_name}`, {n} subjects ({sum(s.sex == 'women' for s in run.subjects)} women, {sum(s.sex == 'men' for s in run.subjects)} men)",
        f"- Estimator: `{method}`, QC thresholds `{thresholds}`, called as production calls it",
        f"- Run on {dt.date.today().isoformat()}; error is estimate minus truth, so a negative bias reads short",
        f"- Subjects scored: {run.scored_subjects} of {n}; QC failures: {len(run.qc_failures)}; height flagged suspect: {len(run.suspect_height)}",
        "- Target (C21, a dated default): mean absolute error at most 2.0 cm on circumferences and 1.5 cm on lengths",
        "",
    ]
    if run.qc_failures:
        by_code = Counter((pose, code) for _, pose, code in run.qc_failures)
        lines += ["## QC failures", "", "| Pose | Code | Subjects |", "| --- | --- | ---: |"]
        lines += [f"| {pose} | {code} | {count} |" for (pose, code), count in sorted(by_code.items())]
        lines += ["", "Failed subjects: " + ", ".join(sorted(s for s, _, _ in run.qc_failures)), ""]
    lines += ["## Pooled", "", scoring.stats_table(pooled), "", "## Per measure", "", scoring.stats_table(stats), ""]
    within = sum(s.within_target for s in stats)
    lines += [f"{within} of {len(stats)} measures are within target.", ""]
    for sex, sex_stats in scoring.by_sex(run.records).items():
        lines += [f"## {sex.capitalize()} only", "", scoring.stats_table(sex_stats), ""]
    return "\n".join(lines)


def build_pipeline():
    from pipeline import CapturePipeline
    from pose.detector import PoseAnalyzer

    here = Path(__file__).resolve().parent.parent
    analyzer = PoseAnalyzer(str(here / "pose_landmarker.task"), str(here / "selfie_segmenter.tflite"))
    return CapturePipeline(store=None, analyzer=analyzer), analyzer


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("data", type=Path, help="folder of subject folders")
    ap.add_argument("--out", type=Path, default=None, help="where to write results.md, results.csv, subjects.csv (default: print only)")
    ap.add_argument("--limit", type=int, default=0, help="score only the first N subjects")
    args = ap.parse_args(argv)

    subjects = load_dataset(args.data)
    if args.limit:
        subjects = subjects[: args.limit]
    pipeline, analyzer = build_pipeline()
    try:
        run = run_subjects(pipeline, subjects)
    finally:
        analyzer.close()

    from app.config import QC
    from pipeline import METHOD

    md = report(run, METHOD, QC.version, args.data.name)
    print(md)
    if args.out:
        args.out.mkdir(parents=True, exist_ok=True)
        (args.out / "results.md").write_text(md + "\n", encoding="utf-8")
        (args.out / "results.csv").write_text(scoring.stats_csv(scoring.pooled(run.records) + scoring.per_measure(run.records)), encoding="utf-8")
        (args.out / "subjects.csv").write_text(scoring.records_csv(run.records), encoding="utf-8")
        print(f"\nwrote {args.out}/results.md, results.csv, subjects.csv", file=sys.stderr)
    return 0 if run.records else 2


if __name__ == "__main__":
    raise SystemExit(main())
