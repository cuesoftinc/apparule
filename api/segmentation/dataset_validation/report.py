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
from dataset_validation.measure_map import target_of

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


def read_benchmark(folder: Path, csv_name: str) -> dict[str, dict[str, dict[str, float]]]:
    """The benchmark's mean absolute error per sex and measure, from its per-subject file (the pooled results.csv mixes the sexes)."""
    path = folder / csv_name.replace("results", "subjects")
    rows = list(csv.DictReader(path.open(encoding="utf-8")))
    if not rows:
        raise ValueError(f"{path}: no rows")
    acc: dict[str, dict[str, list[float]]] = {}
    for r in rows:
        if r["error_cm"] not in ("", "nan"):
            acc.setdefault(r["sex"], {}).setdefault(r["measure"], []).append(abs(float(r["error_cm"])))
    return {sex: {m: {"mae": sum(v) / len(v), "n": len(v)} for m, v in per.items()} for sex, per in acc.items()}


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
    rows = []
    for n, r in m["measures"].items():
        if r["extra"]:
            cols = " ".join(("+" if k > 0 else "-") + c for c, k in r["columns"]).lstrip("+")
            rows.append([f"`{n}`", r["tier"], f"`{cols}`", r["note"]])
    out["map_extra"] = md(["Mesh measure", "Match", "ANSUR II column", "Definition"], rows)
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
        for j in ("height_chest_hip", "height_chest_navel_hip"):
            row = [
                sex,
                " x ".join(cov["sets"]["train"]["joints"][sex][j]["axes"]).replace("waist_navel", "waist at the navel"),
                str(cov["sets"]["train"]["joints"][sex][j]["n_real"]),
            ]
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
        for set_name in ("train", "heldout"):
            e = cov["sets"][set_name].get("navel_offset", {}).get(sex)
            if e:
                g, lv = e["girth_cm"], e["level_cm"]
                rows.append([sex, set_name, str(e["n"]), f"{g['p10']:+.2f} / {g['median']:+.2f} / {g['p90']:+.2f}", f"{lv['p10']:+.2f} / {lv['median']:+.2f} / {lv['p90']:+.2f}"])
    out["navel_offset"] = md(
        [
            "Sex",
            "Synthetic set",
            "Bodies",
            "Navel girth minus natural waist girth, same body (cm): p10 / median / p90",
            "Navel height minus waist ring height (cm): p10 / median / p90",
        ],
        rows,
    )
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
            if n == "waist_navel":  # the same ANSUR column and the same errors as `waist`
                continue
            syn = pri["synthetic"][sex]["measures"].get(n)
            row = [
                f"`{n}`",
                r["tier"],
                f1(r["sd"]),
                f2(r["sex_mean"]["mae"]),
                f2(r["height"]["mae"]),
                f2(r["height_weight"]["mae"]),
                f2(r["height_weight_self"]["mae"]),
                f2(r["height_typed"]["mae"]),
                f2(r["height_weight_typed"]["mae"]),
                f2(syn["height"]["mae"]) if syn else "none",
            ]
            if bench:
                row += [bench_cell(bench[0], sex, n), bench_cell(bench[1], sex, n)]
            row += [f1(target_of(n))]
            rows.append(row)
        heads = [
            "Measure",
            "Match",
            "Tape SD (cm)",
            "Sex only MAE",
            "Height MAE",
            "Height and measured weight MAE",
            "Height and reported weight MAE",
            "Reported height MAE",
            "Reported height and weight MAE",
            "Same prior on synthetic MAE",
        ]
        if bench:
            heads += [f"Estimator, synthetic {sex} only, exact height MAE", f"Estimator, synthetic {sex} only, typed height MAE"]
        out[f"prior_{sex}"] = md(heads + ["Target MAE"], rows)
    rows = []
    for sex in SEXES:
        for key, v in pri["weight_ranges"][sex].items():
            model, group = key.split(":")
            rows.append([sex, model.replace("_", " "), group, f"{v['min'][1]:.2f} (`{v['min'][0]}`)", f"{v['max'][1]:.2f} (`{v['max'][0]}`)"])
    out["prior_ranges"] = md(["Sex", "Model", "Measures", "Lowest MAE (cm)", "Highest MAE (cm)"], rows)
    out["prior_n"] = md(["Sex", "Subjects with every column", "Of them Black (DODRace 2)"], [[s, str(pri["ansur"][s]["n"]), str(pri["ansur"][s]["n_black"])] for s in SEXES])
    rows = []
    for sex in SEXES:
        tested = pri["race"][sex]
        kept = [(n, e) for n, e in tested.items() if n != "waist_navel" and survives(e)]
        for n, e in kept:
            rows.append([sex, f"`{n}`", str(e["n_black"]), str(e["n_other"]), signed_ci(e["raw"]), signed_ci(e["controlled"])])
    out["prior_race"] = md(
        ["Sex", "Measure", "Black subjects", "Other subjects", "Black minus other (cm), raw [95% CI]", "Black minus other (cm), height and weight held fixed [95% CI]"], rows
    )
    if "length_spread" in pri:
        rows = []
        for sex in SEXES:
            for n, e in pri["length_spread"][sex].items():
                syn_same = e["synthetic_same_landmarks"]
                syn_mesh = e["synthetic_mesh_definition"]
                rows.append(
                    [
                        sex,
                        f"`{n}`",
                        f2(e["real"]),
                        "none" if syn_same is None else f2(syn_same),
                        "none" if syn_same is None else f"{e['real'] / syn_same:.2f}",
                        "none" if syn_mesh is None else f2(syn_mesh),
                        "none" if syn_mesh is None else f"{e['real'] / syn_mesh:.2f}",
                    ]
                )
        out["length_spread"] = md(
            [
                "Sex",
                "Drop between landmarks",
                "Real, height-only MAE (cm)",
                "Synthetic, same landmarks",
                "Real over synthetic",
                "Synthetic, the mesh's own definition",
                "Real over synthetic",
            ],
            rows,
        )
    seg = pri["segments"]
    out["segments"] = md(
        ["Sex", "Subjects", "Acromion to radiale (cm, median)", "Radiale to stylion", "Sum", "Sleeve outseam", "Sum minus outseam, mean [95% CI]"],
        [
            [
                s,
                str(seg[s]["n"]),
                f1(seg[s]["acromion_radiale_median"]),
                f1(seg[s]["radiale_stylion_median"]),
                f1(seg[s]["segments_sum_median"]),
                f1(seg[s]["outseam_median"]),
                signed_ci({"value": seg[s]["sum_minus_outseam_mean"], "ci": seg[s]["sum_minus_outseam_ci"]}),
            ]
            for s in SEXES
        ],
    )
    if "mendeley" in pri:
        rows = []
        for sex in SEXES:
            for n, r in pri["mendeley"][sex]["measures"].items():
                rows.append([sex, f"`{n}`", str(pri["mendeley"][sex]["n"]), f1(r["sd"]), f2(r["sex_mean"]["mae"]), f2(r["height"]["mae"])])
        out["prior_mendeley"] = md(["Sex", "Measure", "Subjects", "SD (cm)", "Sex only MAE", "Height MAE"], rows)

    if (run / "fit.json").exists():
        out.update(fit_tables(load(run, "fit.json"), pri))
    return out


def fit_tables(fit: dict, pri: dict) -> dict[str, str]:
    out: dict[str, str] = {}
    for run_name, per_sex in fit["runs"].items():
        for sex in SEXES:
            rows = []
            for n, r in per_sex[sex]["measures"].items():
                d, a = r["down"], r["a45"]
                rows.append(
                    [
                        f"`{n}`",
                        r["tier"],
                        "yes" if r["fitted"] else "no",
                        ci_cell(d),
                        signed_ci({"value": d["bias"], "ci": d["bias_ci"]}),
                        pc(d["within_target"]),
                        ci_cell(a),
                        signed_ci({"value": a["bias"], "ci": a["bias_ci"]}),
                        f1(r["target"]),
                        result_of(r, "verdict"),
                        result_of(r, "verdict_a45"),
                    ]
                )
            out[f"fit_{run_name}_{sex}"] = md(
                [
                    "Measure",
                    "Match",
                    "Fitted to",
                    "MAE, arms down (cm) [95% CI]",
                    "Bias, arms down (cm) [95% CI]",
                    "Within target",
                    "MAE, arms at 45 degrees [95% CI]",
                    "Bias, arms at 45 degrees [95% CI]",
                    "Target MAE",
                    "Result, arms down",
                    "Result, 45 degrees",
                ],
                rows,
            )
    rows = []
    for run_name, per_sex in fit["runs"].items():
        for sex in SEXES:
            d = per_sex[sex]
            counts = {"meets": 0, "unresolved": 0, "misses": 0}
            for r in d["measures"].values():
                if counted(r):
                    counts[r["verdict"]] += 1
            rows.append([run_name, sex, str(sum(counts.values())), str(counts["meets"]), str(counts["unresolved"]), str(counts["misses"])])
    out["fit_counts"] = md(["Run", "Sex", "Measures counted", "Meet the target", "Interval spans the target", "Miss the target"], rows)
    rows = []
    for run_name, per_sex in fit["runs"].items():
        for sex in SEXES:
            d = per_sex[sex]
            rows.append(
                [
                    run_name,
                    sex,
                    f"{d['n_fitted']} of {d['n']}",
                    pc(d["converged_share"]),
                    f"{d['starts_median']:.0f} / {d['starts_max']}",
                    f"{pc(d['gap_within_tolerance'])}",
                    f"{100 * d['gap_to_second_median']:.1f}% / {100 * d['gap_to_second_p90']:.1f}%",
                    f"{100 * d['first_batch_to_final_gain_median']:.1f}% / {100 * d['first_batch_to_final_gain_p90']:.1f}%",
                    pc(d["fit_at_bounds"]),
                    ", ".join(f"{k} {v:.0%}" for k, v in sorted(d["bound_share"].items(), key=lambda kv: -kv[1])[:3]),
                    f"{d['seconds_per_fit']:.0f}",
                ]
            )
    out["fit_conv"] = md(
        [
            "Run",
            "Sex",
            "Subjects read",
            "Search stopped on the tolerance",
            "Starts: median / most",
            "Best two starts within 3% of each other",
            "Gap from best to second best start: median / p90",
            "Lower cost than the first three starts: median / p90",
            "Fits with a parameter at its range limit (ethnicity corners excluded)",
            "Most often at a limit",
            "Seconds per subject",
        ],
        rows,
    )
    rows = []
    for sex in SEXES:
        for n, e in fit["runs"]["all_matched"][sex]["pose"].items():
            m = fit["runs"]["all_matched"][sex]["measures"][n]
            rows.append(
                [
                    sex,
                    f"`{n}`",
                    signed_ci({"value": e["a45_minus_down"], "ci": e["ci"]}),
                    signed_ci({"value": m["down"]["bias"], "ci": m["down"]["bias_ci"]}),
                    signed_ci({"value": m["a45"]["bias"], "ci": m["a45"]["bias_ci"]}),
                ]
            )
    out["fit_pose"] = md(
        ["Sex", "Measure", "Same body: 45 degrees minus arms down (cm) [95% CI]", "Against ANSUR, arms down: bias [95% CI]", "Against ANSUR, 45 degrees: bias [95% CI]"], rows
    )
    rows = []
    for sex in SEXES:
        for name in ("sleeve_length", "sleeve_outseam"):
            m = fit["runs"]["all_matched"][sex]["measures"][name]
            for pose, label in (("down", "arms down"), ("a45", "45 degrees")):
                x = m[pose]
                rows.append(
                    [
                        sex,
                        "joint chord (acromion, elbow, wrist)" if name == "sleeve_length" else "surface tape (over the deltoid, spanning the elbow)",
                        label,
                        signed_ci({"value": x["bias"], "ci": x["bias_ci"]}),
                        f"{x['mae']:.2f} [{x['mae_ci'][0]:.2f}, {x['mae_ci'][1]:.2f}]",
                    ]
                )
    out["fit_sleeve"] = md(["Sex", "Mesh definition", "Pose", "Bias against ANSUR (cm) [95% CI]", "MAE (cm) [95% CI]"], rows)
    rows = []
    for sex in SEXES:
        for run_name in ("all_matched", "direct_only"):
            d = fit["runs"][run_name][sex]["measures"]
            for name in ("sleeve_length", "sleeve_outseam"):
                x = d[name]["down"]
                rows.append([sex, run_name, f"`{name}`", "yes" if d[name]["fitted"] else "no", signed_ci({"value": x["bias"], "ci": x["bias_ci"]})])
    out["fit_sleeve_runs"] = md(["Sex", "Run", "Measure", "Fitted to", "Bias against ANSUR, arms down (cm) [95% CI]"], rows)
    rows = []
    for sex in SEXES:
        for label, e in fit["runs"]["all_matched"][sex]["offsets"].items():
            rows.append([sex, label.replace("_cm", "").replace("_", " "), signed_ci({"value": e["mean"], "ci": e["ci"]}), f"{e['p10']:+.2f} / {e['p90']:+.2f}", str(e["n"])])
    out["fit_offsets"] = md(["Sex", "Same fitted mesh, arms down (cm)", "Mean [95% CI]", "p10 / p90", "Bodies"], rows)
    rows = []
    for sex in SEXES:
        a = fit["runs"]["all_matched"][sex]["measures"]
        w = fit["runs"]["all_matched_wide"][sex]["measures"]
        for n in a:
            if a[n]["tier"] == "output":
                continue
            rows.append([sex, f"`{n}`", ci_cell(a[n]["down"]), ci_cell(w[n]["down"])])
    out["fit_wide"] = md(["Sex", "Measure", "MAE (cm), trained ranges [95% CI]", "MAE (cm), wide ranges [95% CI]"], rows)
    rows = []
    for sex in SEXES:
        d, a = fit["runs"]["direct_only"][sex]["measures"], fit["runs"]["all_matched"][sex]["measures"]
        for n in d:
            if not d[n]["fitted"] and d[n]["tier"] != "output":
                x = d[n]["down"]
                rows.append([sex, f"`{n}`", d[n]["tier"], signed_ci({"value": x["bias"], "ci": x["bias_ci"]}), f"{x['mae']:.2f}", f2(x["p90"]), ci_cell(a[n]["down"])])
    out["fit_heldout"] = md(["Sex", "Measure", "Match", "Bias (cm) [95% CI]", "MAE (cm)", "p90 (cm)", "MAE when fitted to every matched measure [95% CI]"], rows)
    survivors = []
    tested = 0
    for sex in SEXES:
        for n, e in fit["runs"]["all_matched"][sex]["groups"].items():
            tested += 1
            c = e["controlled"]
            if survives(e):
                survivors.append([sex, f"`{n}`", str(e["n_black"]), str(e["n_other"]), signed_ci(e["raw"]), signed_ci(c)])
    out["fit_race"] = md(
        ["Sex", "Measure", "Black subjects", "Other subjects", "Black minus other (cm), raw [95% CI]", "Black minus other (cm), height and weight held fixed [95% CI]"],
        survivors or [["none", "none", "0", "0", "none", "none"]],
    )
    rows = []
    for sex in SEXES:
        fit_m = fit["runs"]["all_matched"][sex]["measures"]
        pr = fit["prior_on_sample"][sex]["measures"]
        for n, e in pr.items():
            if n not in fit_m:
                continue
            rows.append(
                [
                    sex,
                    f"`{n}`",
                    ci_cell(fit_m[n]["down"]),
                    f"{e['height']['mae']:.2f} [{e['height']['ci'][0]:.2f}, {e['height']['ci'][1]:.2f}]",
                    f"{e['height_weight']['mae']:.2f} [{e['height_weight']['ci'][0]:.2f}, {e['height_weight']['ci'][1]:.2f}]",
                    f"{e['height_weight_self']['mae']:.2f} [{e['height_weight_self']['ci'][0]:.2f}, {e['height_weight_self']['ci'][1]:.2f}]",
                    "yes" if fit_m[n]["fitted"] else "no",
                ]
            )
    out["fit_vs_prior"] = md(
        [
            "Sex",
            "Measure",
            "Fitted to every matched measure, MAE [95% CI]",
            "Height only [95% CI]",
            "Height and measured weight [95% CI]",
            "Height and reported weight [95% CI]",
            "Fitted to its own tape",
        ],
        rows,
    )
    return out


MATERIAL_CM = 0.5  # a group difference smaller than this is inside ANSUR's own repeatability for a derived length


def survives(e: dict) -> bool:
    """A group effect is kept when it is still there with height and weight held fixed: its interval excludes zero and it is at least MATERIAL_CM."""
    c = e["controlled"]
    return (c["ci"][0] > 0 or c["ci"][1] < 0) and abs(c["value"]) >= MATERIAL_CM


def counted(r: dict) -> bool:
    """A measure counts towards a pass or a miss unless the fit was told its own proxy tape."""
    return (not r["fitted"]) or r["tier"] == "direct"


def result_of(r: dict, key: str = "verdict") -> str:
    return r[key] if counted(r) else "not counted (fitted to its own proxy tape)"


def ci_cell(d: dict) -> str:
    return f"{d['mae']:.2f} [{d['mae_ci'][0]:.2f}, {d['mae_ci'][1]:.2f}]"


def signed_ci(e: dict) -> str:
    return f"{e['value']:+.2f} [{e['ci'][0]:+.2f}, {e['ci'][1]:+.2f}]"


def bench_cell(b: dict, sex: str, n: str) -> str:
    e = b.get(sex, {}).get(n)
    return f"{e['mae']:.2f} (n {e['n']})" if e else "none"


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
