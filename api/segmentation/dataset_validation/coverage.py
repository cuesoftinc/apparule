"""B. Does the synthetic population span the real one: per-measure percentiles, and the joint height by chest, waist and hip."""

import numpy as np

from benchmark.fields import TEMPLATES
from dataset_validation.ansur import Table
from dataset_validation.measure_map import EXTRA, MAP, UNMATCHED
from dataset_validation.synthetic import SynTable

PERCENTILES = (1, 5, 50, 95, 99)
BOX_CM = 3.0  # a real subject is covered when a synthetic one lies within this in every axis of the joint
JOINTS = {
    "height_chest_hip": ("chest", "hip"),
    "height_chest_navel_hip": ("chest", "waist_navel", "hip"),
}  # the waist ANSUR tapes is at the navel: the synthetic navel girth is measured on the rebuilt bodies (levels.py)
RATIOS = {"waist_over_hip": ("waist_navel", "hip"), "waist_over_chest": ("waist_navel", "chest")}  # shape, not size
BMI_BINS = (0.0, 18.5, 25.0, 30.0, 35.0, 100.0)
GRID_CM = 5.0


def pct(x: np.ndarray) -> list[float]:
    return [float(v) for v in np.percentile(x[np.isfinite(x)], PERCENTILES)]


def rank_of(sample: np.ndarray, value: float) -> float:
    """The percentile of the sample at which `value` lies."""
    return float((sample < value).mean() * 100)


def axis_name(axis: str, sex: str) -> str:
    """The template's name for an axis: the chest girth is `bust` on the women's template and `chest` on the men's."""
    return ("bust" if sex == "women" else "chest") if axis == "chest" else axis


def column(t, axis: str, sex: str) -> np.ndarray:
    return t.height_cm if axis == "height" else t.cm[axis_name(axis, sex)]


def marginals(real: dict[str, Table], syn: dict[str, SynTable]) -> dict:
    out: dict = {}
    for sex, r in real.items():
        s = syn[sex]
        rows = {}
        for name in ("height", "bmi", *RATIOS, *TEMPLATES[sex], *EXTRA):
            if name == "height":
                rv, sv = r.height_cm, s.height_cm
            elif name == "bmi":
                rv, sv = r.bmi, s.bmi
            elif name in RATIOS:
                top, bottom = RATIOS[name]
                rv = r.cm[axis_name(top, sex)] / r.cm[axis_name(bottom, sex)]
                sv = s.cm[axis_name(top, sex)] / s.cm[axis_name(bottom, sex)]
            elif name in MAP and MAP[name].tier == UNMATCHED:
                continue
            else:
                rv, sv = r.cm[name], s.cm[name]
            rv = rv[np.isfinite(rv)]
            rows[name] = {
                "tier": "direct" if name in ("height", "bmi") else "proxy" if name in RATIOS else (MAP | EXTRA)[name].tier,
                "real": pct(rv),
                "synthetic": pct(sv),
                "real_outside_minmax": float(((rv < sv.min()) | (rv > sv.max())).mean()),
                "real_outside_p1_p99": float(((rv < np.percentile(sv, 1)) | (rv > np.percentile(sv, 99))).mean()),
                "synthetic_rank_of_real_p1": rank_of(sv, float(np.percentile(rv, 1))),
                "synthetic_rank_of_real_p99": rank_of(sv, float(np.percentile(rv, 99))),
            }
        out[sex] = {"n_real": int(r.n), "n_synthetic": int(s.n), "measures": rows}
    return out


def covered(real_pts: np.ndarray, syn_pts: np.ndarray, box: float = BOX_CM) -> tuple[np.ndarray, np.ndarray]:
    """Per real point: is a synthetic point within `box` in every axis, and the index of the nearest one (Chebyshev)."""
    best, which = np.empty(len(real_pts)), np.empty(len(real_pts), dtype=int)
    for i in range(0, len(real_pts), 500):
        d = np.abs(real_pts[i : i + 500, None, :] - syn_pts[None, :, :]).max(axis=2)
        best[i : i + 500], which[i : i + 500] = d.min(axis=1), d.argmin(axis=1)
    return best <= box, which


def joints(real: dict[str, Table], syn: dict[str, SynTable]) -> dict:
    out: dict = {}
    for sex, r in real.items():
        s = syn[sex]
        out[sex] = {}
        for jname, axes in JOINTS.items():
            ok = np.isfinite(r.height_cm)
            for a in axes:
                ok &= np.isfinite(column(r, a, sex))
            rp = np.column_stack([r.height_cm[ok], *[column(r, a, sex)[ok] for a in axes]])
            sp = np.column_stack([s.height_cm, *[column(s, a, sex) for a in axes]])
            hit, nearest = covered(rp, sp)
            bmi = r.bmi[ok]
            cut = np.digitize(bmi, BMI_BINS[1:-1])
            tert = np.digitize(rp[:, 0], np.percentile(rp[:, 0], [33.3, 66.7]))
            by_bmi = {}
            for b in range(len(BMI_BINS) - 1):
                m = cut == b
                sb = np.digitize(s.bmi, BMI_BINS[1:-1]) == b
                by_bmi[f"{BMI_BINS[b]:g} to {BMI_BINS[b + 1]:g}"] = {
                    "real_n": int(m.sum()),
                    "real_share": float(m.mean()),
                    "synthetic_share": float(sb.mean()),
                    "covered": float(hit[m].mean()) if m.any() else None,
                }
            entry = {
                "axes": ["height", *axes],
                "box_cm": BOX_CM,
                "n_real": int(ok.sum()),
                "covered": float(hit.mean()),
                "by_bmi": by_bmi,
                "by_height_tertile": {f"t{t + 1}": {"real_n": int((tert == t).sum()), "covered": float(hit[tert == t].mean())} for t in range(3)},
                "uncovered_median": {"height": float(np.median(rp[~hit, 0])) if (~hit).any() else None, "bmi": float(np.median(bmi[~hit])) if (~hit).any() else None},
                "uncovered_n": int((~hit).sum()),
            }
            if jname == "height_chest_hip":  # the navel girth of the nearest synthetic neighbour by height, chest and hip alone
                gap = column(r, "waist_navel", sex)[ok][hit] - column(s, "waist_navel", sex)[nearest[hit]]
                gap = gap[np.isfinite(gap)]
                entry["waist_real_minus_neighbour"] = {
                    "median": float(np.median(gap)),
                    "p10": float(np.percentile(gap, 10)),
                    "p90": float(np.percentile(gap, 90)),
                    "n": int(hit.sum()),
                }
            out[sex][jname] = entry
    return out


def navel_offset(syn: dict[str, SynTable]) -> dict:
    """On the synthetic bodies, one mesh each: the girth at the navel minus the girth at the natural waist, and the navel's height minus the waist ring's."""
    out = {}
    for sex, s in syn.items():
        d = s.cm["waist_navel"] - s.cm["waist"]
        level = s.levels["navel"] - s.levels["waist_ring"]
        d, level = d[np.isfinite(d)], level[np.isfinite(level)]
        out[sex] = {
            "n": int(len(d)),
            "girth_cm": {"median": float(np.median(d)), "p10": float(np.percentile(d, 10)), "p90": float(np.percentile(d, 90)), "mean": float(d.mean())},
            "level_cm": {"median": float(np.median(level)), "p10": float(np.percentile(level, 10)), "p90": float(np.percentile(level, 90))},
        }
    return out


def holes(real: dict[str, Table], syn: dict[str, SynTable], top: int = 12) -> dict:
    """The height by chest, height by hip and chest by hip grid cells (5 cm) holding real subjects and no synthetic one, most real first."""
    out: dict = {}
    pairs = (("height", "chest"), ("height", "hip"), ("chest", "hip"))
    for sex, r in real.items():
        s = syn[sex]

        out[sex] = {}
        for a, b in pairs:
            ra, rb = column(r, a, sex), column(r, b, sex)
            sa, sb = column(s, a, sex), column(s, b, sex)
            cells: dict[tuple[int, int], int] = {}
            for x, y in zip(ra, rb, strict=True):
                k = (int(np.floor(x / GRID_CM)), int(np.floor(y / GRID_CM)))
                cells[k] = cells.get(k, 0) + 1
            have = {(int(np.floor(x / GRID_CM)), int(np.floor(y / GRID_CM))) for x, y in zip(sa, sb, strict=True)}
            empty = sorted(((n, k) for k, n in cells.items() if k not in have), reverse=True)
            total = sum(n for n, _ in empty)
            out[sex][f"{a}_{b}"] = {
                "real_in_empty_cells": int(total),
                "real_share_in_empty_cells": float(total / len(ra)),
                "cells": [{a: [k[0] * GRID_CM, (k[0] + 1) * GRID_CM], b: [k[1] * GRID_CM, (k[1] + 1) * GRID_CM], "real_n": int(n)} for n, k in empty[:top]],
            }
    return out


def mendeley_marginals(real: dict, syn: dict[str, SynTable]) -> dict:
    """The screened Mendeley adults' labelled columns against the synthetic set (labels only: the definitions are not stated)."""
    out: dict = {}
    for sex, r in real.items():
        s = syn[sex]
        rows = {"height": {"real": pct(r.height_cm), "synthetic": pct(s.height_cm)}}
        for n, rv in r.cm.items():
            if n in TEMPLATES[sex]:
                rows[n] = {"real": pct(rv), "synthetic": pct(s.cm[n])}
        out[sex] = {"n_real": int(r.n), "measures": rows}
    return out
