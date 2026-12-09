"""Garment drafts: design numbers worked out from tailor measurements, no body needed.

A knot pins the ring circumference at a height measured down from the high point of the
shoulder. `abs` knots are absolute girths (a measurement plus ease); `ease` knots are cm
added to whatever body the garment is fitted on.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from numbers import Real

from .measure import HARD_RANGE, MEN, RANGES, WOMEN

DEFAULT_EASE_DRESS = {"top": 3.5, "bust": 5.0, "under_bust": 4.0, "waist": 3.0, "hip": 5.0, "thigh": 4.0, "knee": 3.5}
DEFAULT_EASE_KAFTAN = {"yoke": 1.5, "chest": 20.0, "waist": 24.0, "hip": 22.0, "sleeve_root": 4.0, "biceps": 14.0, "cuff": 22.0}
# Straight trousers: the leg is as wide at the knee and hem as at the thigh line, less `taper`.
DEFAULT_EASE_TROUSERS = {"waist": 3.0, "hip": 12.0, "thigh": 6.0, "taper": 0.0}
HIP_ESTIMATE_ERROR_CM = 3.0  # typical error of `estimate_hip` on the review bodies, in the note


@dataclass(frozen=True)
class Knot:
    name: str
    drop: float  # cm below the high point of the shoulder (waist for trousers)
    kind: str  # "abs" or "ease"
    value: float


@dataclass
class Draft:
    kind: str  # dress | kaftan | trousers
    style: str
    sex: str
    measures: dict[str, float]
    knots: list[Knot]
    lengths: dict[str, float]
    params: dict[str, float] = field(default_factory=dict)
    ease: dict[str, float] = field(default_factory=dict)
    notes: list[str] = field(default_factory=list)
    sources: dict[str, str] = field(default_factory=dict)  # where a drafted value came from, e.g. hip: measured | estimated


class MeasureError(ValueError):
    """A measure is missing, not a number, out of range, or inconsistent with another."""


def _need(m: dict[str, float], keys: tuple[str, ...], template: tuple[str, ...]) -> None:
    missing = [k for k in keys if k not in m]
    if missing:
        raise MeasureError(f"measures missing {missing}; template has {len(template)} fields")


def check_measures(m: dict[str, float], keys: tuple[str, ...], shorter_than: tuple[tuple[str, str], ...] = ()) -> list[str]:
    """Raise `MeasureError` on a value the vault would reject or a pair that cannot both be true.

    Returns advisory notes for values outside the vault's advisory range (a double-check, not an error).
    `shorter_than` lists (a, b) pairs that need m[a] < m[b], such as drops down the body.
    """
    lo, hi = HARD_RANGE
    notes = []
    for k in keys:
        v = m[k]
        if isinstance(v, bool) or not isinstance(v, Real) or not math.isfinite(v):
            raise MeasureError(f"{k} must be a number in cm, got {v!r}")
        if v <= 0:
            raise MeasureError(f"{k} must be positive, got {v} cm")
        if not lo <= v <= hi:
            raise MeasureError(f"{k} {v} cm is outside {lo:g} to {hi:g} cm")
        if k in RANGES and not RANGES[k][0] <= v <= RANGES[k][1]:
            notes.append(f"{k} {v} cm is outside the usual {RANGES[k][0]} to {RANGES[k][1]} cm, double-check it")
    for a, b in shorter_than:
        if a in keys and b in keys and not m[a] < m[b]:
            raise MeasureError(f"{a} {m[a]} cm must be shorter than {b} {m[b]} cm; the two look swapped")
    return notes


def estimate_hip(m: dict[str, float]) -> float:
    """Hip girth from bust and thigh for a person whose hip was not measured.

    The mean of thigh over 0.54 and bust plus 12 cm, which sat within 1.5 cm of the three review
    women's hips (they set it, so it is not evidence of accuracy). Measure the hip when you can.
    """
    return round(0.5 * (m["thigh"] / 0.54 + m["bust"] + 12.0), 1)


def kaftan_length(m: dict[str, float]) -> float:
    """Drop from the high point of the shoulder to a mid-calf hem: waist drop, waist to knee, half the shin."""
    return round(0.46 * m["top_length"] + m["waist_to_knee"] + 0.5 * m["shin"], 1)


def draft_dress(m: dict[str, float], hip: float | None = None, ease: dict[str, float] | None = None) -> Draft:
    """Fitted strapless mermaid gown from the women's 18 measures; `hip` is drafted as measured.

    A hip is estimated (and the draft says so) only when the measures carry none, as for older
    sessions taken before the template gained a hip row.
    """
    keys = ("bust", "under_bust", "waist", "shoulder_to_bust_point", "shoulder_to_under_bust", "shoulder_to_waist", "half_length", "waist_to_knee", "gown_length")
    _need(m, keys, WOMEN)
    order = (("shoulder_to_bust_point", "shoulder_to_under_bust"), ("shoulder_to_under_bust", "shoulder_to_waist"),
             ("shoulder_to_waist", "half_length"), ("half_length", "gown_length"))  # fmt: skip
    notes = check_measures(m, keys, order)
    e = {**DEFAULT_EASE_DRESS, **(ease or {})}
    source = "measured"
    if hip is not None:
        notes += check_measures({"hip": hip}, ("hip",))
        source = "given"
    elif "hip" in m:
        notes += check_measures(m, ("hip",))
        hip = m["hip"]
    else:
        _need(m, ("thigh",), WOMEN)
        notes += check_measures(m, ("thigh",))
        hip = estimate_hip(m)
        source = "estimated"
        notes.append(f"hip not measured: estimated {hip} cm from bust and thigh, about +-{HIP_ESTIMATE_ERROR_CM:g} cm, so the hip fit is an estimate")
    d_bust = m["shoulder_to_bust_point"]
    d_knee = m["shoulder_to_waist"] + m["waist_to_knee"]
    hem = m["gown_length"]
    flare = d_knee - 2.0
    knots = [
        Knot("top", d_bust - 8.0, "ease", e["top"]),
        Knot("bust", d_bust, "abs", m["bust"] + e["bust"]),
        Knot("under_bust", m["shoulder_to_under_bust"], "abs", m["under_bust"] + e["under_bust"]),
        Knot("waist", m["shoulder_to_waist"], "abs", m["waist"] + e["waist"]),
        Knot("hip", m["half_length"], "abs", hip + e["hip"]),
        Knot("thigh", m["half_length"] + 14.0, "ease", e["thigh"]),
        Knot("flare", flare, "ease", e["knee"]),
    ]
    return Draft(
        "dress", "mermaid", "female", dict(m), knots,
        {"gown_length": hem, "flare_start": flare, "bust": d_bust},
        {"hip": hip, "hem_fabric": round(2.1 * hip, 1), "fold_fraction": 0.18, "folds": 9, "lift_max": 6.5},
        e, notes, {"hip": source},
    )  # fmt: skip


def draft_kaftan(m: dict[str, float], length_cm: float | None = None, ease: dict[str, float] | None = None) -> Draft:
    """Long kaftan (tunic, set-in sleeves, V neck) with a mid-calf hem, from the men's 14 measures.

    Men's template has no shoulder-to-waist: waist sits at 0.46 of the top length, hip at
    top_length / 1.35, which is how the capture pipeline derives top_length from the hip row.
    """
    keys = ("chest", "waist", "hip", "top_length", "biceps", "sleeve_length", "shoulder", "waist_to_knee", "shin")
    _need(m, keys, MEN)
    notes = check_measures(m, keys)
    e = {**DEFAULT_EASE_KAFTAN, **(ease or {})}
    base = m["top_length"]
    length = length_cm or kaftan_length(m)
    if not 0.46 * base < length:
        raise MeasureError(f"kaftan length {length} cm does not reach below the waist ({0.46 * base:.1f} cm)")
    knots = [
        Knot("yoke", 0.0, "ease", e["yoke"]),
        Knot("yoke_low", 10.0, "ease", e["yoke"]),
        Knot("chest", 22.0, "abs", m["chest"] + e["chest"]),
        Knot("waist", 0.46 * base, "abs", m["waist"] + e["waist"]),
        Knot("hip", base / 1.35, "abs", m["hip"] + e["hip"]),
        Knot("hem", length, "ease", e["hip"] + 6.0),
    ]
    return Draft(
        "kaftan", "long_kaftan", "male", dict(m), knots,
        {"top_length": length, "sleeve_length": m["sleeve_length"]},
        {"sleeve_root": e["sleeve_root"], "biceps_ease": e["biceps"], "cuff_ease": e["cuff"]}, e, notes,
    )  # fmt: skip


def draft_trousers(m: dict[str, float], ease: dict[str, float] | None = None) -> Draft:
    """Straight trousers from the men's measures: one leg width from the thigh line to the hem.

    The rise is trouser_length minus inseam. The leg girth is the thigh plus its ease, kept to
    the hem, less `taper` when a narrower leg is wanted.
    """
    keys = ("waist", "hip", "thigh", "knee", "trouser_length", "trouser_inseam", "waist_to_knee")
    _need(m, keys, MEN)
    notes = check_measures(m, keys, (("trouser_inseam", "trouser_length"), ("waist_to_knee", "trouser_length"), ("knee", "thigh")))
    e = {**DEFAULT_EASE_TROUSERS, **(ease or {})}
    rise = m["trouser_length"] - m["trouser_inseam"]
    leg = m["thigh"] + e["thigh"] - e["taper"]
    knots = [
        Knot("waist", 0.0, "abs", m["waist"] + e["waist"]),
        Knot("hip", 0.4 * m["waist_to_knee"], "abs", m["hip"] + e["hip"]),
        Knot("thigh", rise + 4.0, "abs", m["thigh"] + e["thigh"]),
        Knot("knee", m["waist_to_knee"], "abs", leg),
        Knot("hem", m["trouser_length"], "abs", leg),
    ]
    return Draft(
        "trousers", "straight", "male", dict(m), knots,
        {"trouser_length": m["trouser_length"], "inseam": m["trouser_inseam"], "rise": rise},
        {}, e, notes,
    )  # fmt: skip
