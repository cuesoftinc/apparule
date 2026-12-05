"""Renders the tables of docs/measurement/dataset-validation.md from the numbers `run` wrote.

    python -m dataset_validation.report RUN_DIR --doc ../../docs/measurement/dataset-validation.md [--benchmark EXACT_DIR TYPED_DIR]

The document's hand-written text stays; every block between `<!-- table:NAME -->` and `<!-- /table:NAME -->` is replaced by the table of that name.
A block with no table of its name, or a table no block asks for, is an error: nothing is skipped silently.
"""

import argparse
import csv
import json
import re
import sys
from pathlib import Path

from benchmark.fields import TEMPLATES

SEXES = ("women", "men")


def md(headers: list[str], rows: list[list[str]]) -> str:
    if not rows:
        raise ValueError("a table with no rows")
    lines = ["| " + " | ".join(headers) + " |", "| " + " | ".join("---" if i == 0 else "---:" if _numeric(r[i] for r in rows) else "---" for i in range(len(headers))) + " |"]
    lines += ["| " + " | ".join(r) + " |" for r in rows]
    return "\n".join(lines)


def _numeric(cells) -> bool:
    return all(re.fullmatch(r"[-+0-9.,/ %a-z]*", c) and any(ch.isdigit() for ch in c) for c in cells)


def f1(x: float) -> str:
    return f"{x:.1f}"


def f2(x: float) -> str:
    return f"{x:.2f}"


def pc(x: float) -> str:
    return f"{100 * x:.1f}%"


def five(v: list[float]) -> str:
    return " / ".join(f"{x:.1f}" for x in v)


def load(run: Path, name: str) -> dict:
    return json.loads((run / name).read_text(encoding="utf-8"))


def read_benchmark(folder: Path, csv_name: str) -> dict[str, dict[str, float]]:
    path = folder / csv_name
    rows = list(csv.DictReader(path.open(encoding="utf-8")))
    if not rows:
        raise ValueError(f"{path}: no rows")
    return {r["measure"]: {"mae": float(r["mae_cm"]), "n": int(r["n"])} for r in rows}


def tables(run: Path, bench: tuple[dict, dict] | None) -> dict[str, str]:
    out: dict[str, str] = {}
    m = load(run, "map.json")
    man = load(run, "manifest.json")
    out["map_counts"] = md(
        ["Template", "Measures", "Direct", "Proxy", "Unmatched"],
        [[s, str(c["template"]), str(c["direct"]), str(c["proxy"]), f"{len(c['unmatched'])}: " + ", ".join(c["unmatched"])] for s, c in m["counts"].items()],
    )
    for sex in SEXES:
        rows = []
        for n in TEMPLATES[sex]:
            r = m["measures"][n]
            cols = " ".join(("+" if k > 0 else "-") + c for c, k in r["columns"]).lstrip("+") or "none"
            rows.append([f"`{n}`", r["tier"], f"`{cols}`" if r["columns"] else "none", r["mendeley"] or "none", r["note"]])
        out[f"map_{sex}"] = md(["Measure", "Match", "ANSUR II column", "Mendeley", "Where the definitions differ"], rows)
    s = man["mendeley_screen"]
    if s:
        out["mendeley_screen"] = md(
            ["Screen", "Subjects"],
            [
                ["rows in the file", str(s["rows"])],
                ["gender stated", str(s["gender_known"])],
                ["age 18 or over", str(s["adults"])],
                ["of those, height below 130 cm", str(s["adult_height_below_130_cm"])],
                ["of those, median height (cm)", f1(s["adult_median_height_cm"])],
                ["of those, height 147 to 203 cm (kept)", str(s["adult_height_plausible"])],
            ],
        )

    cov = load(run, "coverage.json")
    for set_name in ("train", "heldout"):
        if set_name not in cov["sets"]:
            continue
        c = cov["sets"][set_name]
        for sex in SEXES:
            rows = []
            for n, r in c["marginals"][sex]["measures"].items():
                rows.append(
                    [
                        f"`{n}`",
                        r["tier"],
                        five(r["real"]) if "ratio" not in n and "over" not in n else " / ".join(f"{x:.2f}" for x in r["real"]),
                        five(r["synthetic"]) if "ratio" not in n and "over" not in n else " / ".join(f"{x:.2f}" for x in r["synthetic"]),
                        pc(r["real_outside_minmax"]),
                        pc(r["real_outside_p1_p99"]),
                    ]
                )
            out[f"marginals_{set_name}_{sex}"] = md(
                ["Measure", "Match", "Real p1 / 5 / 50 / 95 / 99", "Synthetic p1 / 5 / 50 / 95 / 99", "Real outside synthetic min-max", "Real outside synthetic p1-p99"], rows
            )
    rows = []
    for sex in SEXES:
        for j in ("height_chest_hip", "height_chest_waist_hip"):
            row = [sex, " x ".join(cov["sets"]["train"]["joints"][sex][j]["axes"]), str(cov["sets"]["train"]["joints"][sex][j]["n_real"])]
            for set_name in ("train", "heldout"):
                e = cov["sets"][set_name]["joints"][sex][j]
                row += [pc(e["covered"]), str(e["uncovered_n"])]
            e = cov["sets"]["train"]["joints"][sex][j]
            row += [f1(e["uncovered_median"]["bmi"]) if e["uncovered_median"]["bmi"] else "none"]
            rows.append(row)
    out["joint_cover"] = md(
        ["Sex", "Joint", "Real subjects", "Covered by train-v3 (4000)", "Not covered", "Covered by v2-heldout (64)", "Not covered", "Median BMI of those train-v3 misses"], rows
    )
    rows = []
    for sex in SEXES:
        e = cov["sets"]["train"]["joints"][sex]["height_chest_hip"]
        for b, v in e["by_bmi"].items():
            rows.append([sex, b, str(v["real_n"]), pc(v["real_share"]), pc(v["synthetic_share"]), "none" if v["covered"] is None else pc(v["covered"])])
    out["joint_bmi"] = md(["Sex", "BMI band", "Real subjects", "Real share", "train-v3 share", "Real covered (height x chest x hip, 3 cm)"], rows)
    rows = []
    for sex in SEXES:
        for set_name in ("train", "heldout"):
            e = cov["sets"][set_name]["joints"][sex]["height_chest_hip"]["waist_real_minus_neighbour"]
            rows.append([sex, set_name, str(e["n"]), f1(e["p10"]), f1(e["median"]), f1(e["p90"])])
    out["waist_offset"] = md(["Sex", "Synthetic set", "Matched subjects", "p10 (cm)", "Median (cm)", "p90 (cm)"], rows)
    rows = []
    for sex in SEXES:
        for pair, v in cov["sets"]["train"]["holes"][sex].items():
            cells = "; ".join(
                f"{k0} {a[0]:.0f}-{a[1]:.0f} / {k1} {b[0]:.0f}-{b[1]:.0f} ({n})"
                for c in v["cells"][:3]
                for (k0, a), (k1, b), n in [(list(c.items())[0], list(c.items())[1], c["real_n"])]
            )
            rows.append([sex, pair.replace("_", " x "), str(v["real_in_empty_cells"]), pc(v["real_share_in_empty_cells"]), cells or "none"])
    out["holes"] = md(["Sex", "Grid (5 cm cells)", "Real subjects in empty cells", "Share", "Largest empty cells (real subjects)"], rows)
    if "mendeley_marginals" in cov["sets"]["train"]:
        rows = []
        for sex in SEXES:
            for n, r in cov["sets"]["train"]["mendeley_marginals"][sex]["measures"].items():
                rows.append([sex, f"`{n}`", str(cov["sets"]["train"]["mendeley_marginals"][sex]["n_real"]), five(r["real"]), five(r["synthetic"])])
        out["mendeley_marginals"] = md(["Sex", "Measure", "Mendeley adults kept", "Mendeley p1 / 5 / 50 / 95 / 99", "train-v3 p1 / 5 / 50 / 95 / 99"], rows)

    pri = load(run, "prior.json")
    for sex in SEXES:
        rows = []
        for n, r in pri["ansur"][sex]["measures"].items():
            syn = pri["synthetic"][sex]["measures"][n]
            row = [
                f"`{n}`",
                r["tier"],
                f1(r["sd"]),
                f2(r["sex_mean"]["mae"]),
                f2(r["height"]["mae"]),
                f2(r["height"]["p90"]),
                f2(r["height_weight"]["mae"]),
                f2(r["height_weight"]["p90"]),
            ]
            row += [f2(syn["height"]["mae"])]
            if bench:
                row += [f2(bench[0][n]["mae"]) if n in bench[0] else "none", f2(bench[1][n]["mae"]) if n in bench[1] else "none"]
            row += [f1(__import__("benchmark.fields", fromlist=["target_cm"]).target_cm(n))]
            rows.append(row)
        heads = ["Measure", "Match", "Tape SD (cm)", "Sex only MAE", "Height MAE", "Height p90", "Height and weight MAE", "Height and weight p90", "Same prior on synthetic MAE"]
        if bench:
            heads += ["Estimator, synthetic, exact height MAE", "Estimator, synthetic, typed height MAE"]
        out[f"prior_{sex}"] = md(heads + ["Target MAE"], rows)
    rows = []
    for sex in SEXES:
        for n, r in pri["ansur"][sex]["measures"].items():
            b = r["height"]["black"]
            a = r["height"]
            rows.append([sex, f"`{n}`", f2(a["mae"]), f2(b["mae"]), f"{b['bias']:+.2f}"])
    out["prior_black"] = md(["Sex", "Measure", "Height MAE, all subjects", "Height MAE, Black subjects", "Mean error, Black subjects (prediction minus tape)"], rows)
    out["prior_n"] = md(["Sex", "Subjects with every column", "Of them Black (DODRace 2)"], [[s, str(pri["ansur"][s]["n"]), str(pri["ansur"][s]["n_black"])] for s in SEXES])
    if "mendeley" in pri:
        rows = []
        for sex in SEXES:
            for n, r in pri["mendeley"][sex]["measures"].items():
                rows.append([sex, f"`{n}`", str(pri["mendeley"][sex]["n"]), f1(r["sd"]), f2(r["sex_mean"]["mae"]), f2(r["height"]["mae"])])
        out["prior_mendeley"] = md(["Sex", "Measure", "Subjects", "SD (cm)", "Sex only MAE", "Height MAE"], rows)

    if (run / "fit.json").exists():
        fit = load(run, "fit.json")
        for run_name, per_sex in fit["runs"].items():
            for sex in SEXES:
                d = per_sex[sex]
                rows = []
                for n, r in d["measures"].items():
                    rows.append(
                        [
                            f"`{n}`",
                            r["tier"],
                            "yes" if r["fitted"] else "no",
                            str(r["n"]),
                            f2(r["mae"]),
                            f2(r["p90"]),
                            f"{r['bias']:+.2f}",
                            f2(r["sd"]),
                            f2(r["mae_weighted"]),
                            pc(r["within_target"]),
                            f1(r["tape_sd"]),
                        ]
                    )
                out[f"fit_{run_name}_{sex}"] = md(
                    ["Measure", "Match", "Fitted to", "n", "MAE (cm)", "p90 (cm)", "Bias (cm)", "SD (cm)", "Weighted MAE", "Within target", "Tape SD (cm)"], rows
                )
        rows = []
        for run_name, per_sex in fit["runs"].items():
            for sex in SEXES:
                d = per_sex[sex]
                p = d["fixed_pose_vs_own_pose_max_cm"]
                rows.append(
                    [
                        run_name,
                        sex,
                        str(d["n"]),
                        str(d["tape_failed"]),
                        pc(d["fit_at_bounds"]),
                        ", ".join(f"{k} {v:.0%}" for k, v in sorted(d["bound_share"].items(), key=lambda kv: -kv[1])[:3]),
                        f1(d["seconds_per_fit"]),
                        "none" if p is None else f"{p['median']:.2f} / {p['max']:.2f}",
                    ]
                )
        out["fit_summary"] = md(
            [
                "Run",
                "Sex",
                "Subjects fitted",
                "Tape failed",
                "Fits with a shape parameter at its range limit (ethnicity corners excluded)",
                "Most often at a limit (share of fits)",
                "Seconds per fit",
                "Fixed against own arm pose, largest gap per subject: median / max (cm)",
            ],
            rows,
        )
        race = []
        for sex in SEXES:
            for n, r in fit["runs"]["all_matched"][sex]["measures"].items():
                race.append(
                    [
                        sex,
                        f"`{n}`",
                        str(r["black"]["n"]),
                        f"{r['black']['bias']:+.2f}",
                        f2(r["black"]["mae"]),
                        str(r["others"]["n"]),
                        f"{r['others']['bias']:+.2f}",
                        f2(r["others"]["mae"]),
                    ]
                )
        out["fit_race"] = md(["Sex", "Measure", "Black subjects", "Bias (cm)", "MAE (cm)", "Other subjects", "Bias (cm)", "MAE (cm)"], race)
        rows = []
        for sex in SEXES:
            a = fit["runs"]["all_matched"][sex]["measures"]
            for n, r in a.items():
                pr = pri["ansur"][sex]["measures"][n]
                rows.append([sex, f"`{n}`", f2(r["mae"]), f2(pr["height"]["mae"]), f2(pr["height_weight"]["mae"]), f"{r['mae'] - pr['height']['mae']:+.2f}"])
        out["fit_vs_prior"] = md(["Sex", "Measure", "Fitted to every matched measure, MAE", "Height only, MAE", "Height and weight, MAE", "Fitted minus height only"], rows)
        rows = []
        for sex in SEXES:
            a, w = fit["runs"]["all_matched"][sex]["measures"], fit["runs"]["all_matched_wide"][sex]["measures"]
            for n in a:
                rows.append([sex, f"`{n}`", f2(a[n]["mae"]), f2(w[n]["mae"]), f2(a[n]["p90"]), f2(w[n]["p90"])])
        out["fit_wide"] = md(["Sex", "Measure", "MAE, trained ranges", "MAE, wide ranges", "p90, trained", "p90, wide"], rows)
        rows = []
        for sex in SEXES:
            d, a = fit["runs"]["direct_only"][sex]["measures"], fit["runs"]["all_matched"][sex]["measures"]
            for n in d:
                if not d[n]["fitted"]:
                    rows.append([sex, f"`{n}`", d[n]["tier"], f"{d[n]['bias']:+.2f}", f2(d[n]["sd"]), f2(d[n]["mae"]), f2(d[n]["p90"]), f2(a[n]["mae"])])
        out["fit_heldout"] = md(["Sex", "Measure", "Match", "Bias (cm)", "SD (cm)", "MAE (cm)", "p90 (cm)", "MAE when fitted to every matched measure"], rows)
    return out


def substitute(doc: str, rendered: dict[str, str]) -> str:
    asked = set(re.findall(r"<!-- table:([a-z0-9_]+) -->", doc))
    if not asked:
        raise ValueError("the document asks for no table")
    missing = asked - set(rendered)
    if missing:
        raise ValueError(f"no table of these names: {sorted(missing)}")
    unused = set(rendered) - asked
    if unused:
        raise ValueError(f"tables the document does not ask for: {sorted(unused)}")
    for name in asked:
        doc = re.sub(rf"(<!-- table:{name} -->)\n.*?(<!-- /table:{name} -->)", lambda m, t=rendered[name]: f"{m.group(1)}\n{t}\n{m.group(2)}", doc, flags=re.S)
    return doc


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("run", type=Path)
    ap.add_argument("--doc", type=Path, required=True)
    ap.add_argument("--benchmark", nargs=2, type=Path, metavar=("EXACT_DIR", "TYPED_DIR"))
    ap.add_argument("--list", action="store_true", help="print the names of the tables and stop")
    args = ap.parse_args(argv)
    bench = (read_benchmark(args.benchmark[0], "results.csv"), read_benchmark(args.benchmark[1], "results_typed.csv")) if args.benchmark else None
    rendered = tables(args.run, bench)
    if args.list:
        print("\n".join(sorted(rendered)))
        return 0
    doc = args.doc.read_text(encoding="utf-8")
    args.doc.write_text(substitute(doc, rendered), encoding="utf-8")
    print(f"{len(rendered)} tables written to {args.doc}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
