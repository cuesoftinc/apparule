"""Runs the dataset validation and writes every number to a folder outside the repository.

    python -m dataset_validation.run STAGE --ansur DIR --out DIR [--mendeley DIR] [--synth-train DIR --synth-heldout DIR]
        [--per-stratum 12 --workers 4 --seed 20261205 --runs all_matched direct_only all_matched_wide]

Stages: map, coverage, prior (numpy only; coverage and prior read the navel levels once `levels` has run); levels (torch and anny: the navel girth and landmark
heights of the synthetic bodies); fit (torch and anny); refit (a finished fit again under today's tape, from its own bodies, `--from DIR`);
summary (the fit's numbers again, from its saved fits); all.
Dataset files are read from the paths given and never copied.
Run it from api/segmentation. See docs/measurement/dataset-validation.md; `make dataset-validation`.
"""

import argparse
import json
import sys
from pathlib import Path

from benchmark.fields import TEMPLATES
from dataset_validation import analysis, ansur, coverage, levels, mendeley, prior
from dataset_validation.measure_map import EXTRA, MAP, measures, unmatched
from dataset_validation.synthetic import load as load_synthetic

SEED = 20261205


def write(out: Path, name: str, data: dict) -> None:
    (out / name).write_text(json.dumps(data, indent=1) + "\n", encoding="utf-8")
    print(f"wrote {out / name}", flush=True)


def stage_map(real: dict[str, ansur.Table], out: Path) -> None:
    rows = {}
    for n, m in {**MAP, **EXTRA}.items():
        rows[n] = {
            "tier": m.tier,
            "columns": [[c, k] for c, k in m.columns],
            "note": m.note,
            "mendeley": m.mendeley,
            "templates": [s for s in TEMPLATES if n in TEMPLATES[s]],
            "extra": n in EXTRA,
        }
    counts = {s: {"template": len(TEMPLATES[s]), "direct": len(measures(s, "direct")), "proxy": len(measures(s, "proxy")), "unmatched": list(unmatched(s))} for s in TEMPLATES}
    assert all(c["direct"] + c["proxy"] + len(c["unmatched"]) == c["template"] for c in counts.values())
    write(out, "map.json", {"measures": rows, "counts": counts, "ansur_n": {s: t.n for s, t in real.items()}})


def attach_levels(syn_sets: dict, folders: dict, out: Path) -> None:
    """Gives each synthetic table the navel girth and landmark heights `levels` measured, as `levels` and as the `waist_navel` measure."""
    for name, syn in syn_sets.items():
        path = out / f"levels_{name}.json"
        if not path.exists():
            continue
        for sex, arrays in levels.load(path, folders[name]).items():
            syn[sex].levels = arrays
            syn[sex].cm["waist_navel"] = arrays["waist_navel"]


def stage_levels(folders: dict, out: Path, workers: int) -> None:
    for name, folder in folders.items():
        write(out, f"levels_{name}.json", levels.measure(folder, workers))


def stage_coverage(real, syn_sets: dict, mend, out: Path) -> None:
    result: dict = {"sets": {}}
    for name, syn in syn_sets.items():
        result["sets"][name] = {
            "n": {s: t.n for s, t in syn.items()},
            "marginals": coverage.marginals(real, syn),
            "joints": coverage.joints(real, syn),
            "holes": coverage.holes(real, syn),
        }
        if mend is not None:
            result["sets"][name]["mendeley_marginals"] = coverage.mendeley_marginals(mend, syn)
        if all(t.levels is not None for t in syn.values()):
            result["sets"][name]["navel_offset"] = coverage.navel_offset(syn)
    write(out, "coverage.json", result)


def stage_prior(real, syn_train, syn_heldout, mend, out: Path) -> None:
    result = {"ansur": prior.on_table(real), "synthetic": prior.on_synthetic(syn_train, syn_heldout), "folds": prior.FOLDS, "seed": prior.SEED}
    result["weight_ranges"] = analysis.weight_ranges(result)
    result["race"] = analysis.race_prior(real)
    result["segments"] = analysis.ansur_segments(real)
    if syn_train[next(iter(syn_train))].levels is not None:
        result["length_spread"] = analysis.length_spread(real, syn_train)
    if mend is not None:
        result["mendeley"] = prior.on_mendeley(mend)
    write(out, "prior.json", result)


def summary(real, sample: dict, out: Path, runs: tuple[str, ...]) -> dict:
    """The fit's numbers (intervals, convergence, pose, offsets, groups) and the prior on the same subjects."""
    result = analysis.summarise_fit(real, sample, out, runs)
    result["prior_on_sample"] = analysis.fit_vs_prior(real, sample, result)
    return result


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("stage", choices=["map", "levels", "coverage", "prior", "fit", "refit", "summary", "all"])
    ap.add_argument("--ansur", type=Path, required=True)
    ap.add_argument("--mendeley", type=Path)
    ap.add_argument("--synth-train", type=Path)
    ap.add_argument("--synth-heldout", type=Path)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--per-stratum", type=int, default=12)
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--seed", type=int, default=SEED)
    ap.add_argument("--runs", nargs="+")
    ap.add_argument("--from", dest="prev", type=Path, help="refit: the finished fit's folder whose subjects are fitted again under today's tape")
    args = ap.parse_args(argv)
    args.out.mkdir(parents=True, exist_ok=True)
    real = ansur.load(args.ansur)
    mend, screen = mendeley.load(args.mendeley) if args.mendeley else (None, None)
    train = load_synthetic(args.synth_train) if args.synth_train else None
    heldout = load_synthetic(args.synth_heldout) if args.synth_heldout else None
    stage = args.stage
    folders = {"train": args.synth_train, "heldout": args.synth_heldout}
    syn_sets = {k: v for k, v in {"train": train, "heldout": heldout}.items() if v}
    manifest = {
        "ansur_rows": {s: t.n for s, t in real.items()},
        "ansur_sha256": {f: ansur.sha256(args.ansur / f) for f in ansur.FILES.values()},
        "mendeley_screen": screen.__dict__ if screen else None,
        "seed": args.seed,
    }
    if stage in ("map", "all"):
        write(args.out, "manifest.json", manifest)
        stage_map(real, args.out)
    if stage in ("levels", "all"):
        if not (train and heldout):
            sys.exit("levels needs --synth-train and --synth-heldout")
        stage_levels(folders, args.out, args.workers)
    attach_levels(syn_sets, folders, args.out)
    if stage in ("coverage", "all"):
        stage_coverage(real, syn_sets, mend, args.out)
    if stage in ("prior", "all"):
        if not (train and heldout):
            sys.exit("prior needs --synth-train and --synth-heldout")
        stage_prior(real, train, heldout, mend, args.out)
    if stage == "summary":  # the tables of a finished fit, again, without fitting
        from dataset_validation import fit

        sample = json.loads((args.out / "fit_sample.json").read_text(encoding="utf-8"))
        runs = tuple(args.runs) if args.runs else tuple(fit.RUNS)
        write(args.out, "fit.json", summary(real, sample, args.out, runs))
    if stage == "refit":
        from dataset_validation import fit

        if not args.prev:
            sys.exit("refit needs --from (the finished fit to start from)")
        runs = tuple(args.runs) if args.runs else tuple(fit.RUNS)
        write(args.out, "fit_sample.json", fit.refit(real, args.prev, args.out, args.workers, runs))
    if stage in ("fit", "all"):
        from dataset_validation import fit

        if not train:
            sys.exit("fit needs --synth-train (the bank that starts each fit)")
        runs = tuple(args.runs) if args.runs else tuple(fit.RUNS)
        sample = fit.run(real, train, args.out, args.per_stratum, args.seed, args.workers, runs)
        write(args.out, "fit_sample.json", sample)
        write(args.out, "fit.json", summary(real, sample, args.out, runs))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
