"""Garment drafts: design numbers worked out from tailor measurements, no body needed.

A knot pins the ring circumference at a height measured down from the high point of the
shoulder. `abs` knots are absolute girths (a measurement plus ease); `ease` knots are cm
added to whatever body the garment is fitted on.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from .measure import MEN, WOMEN

DEFAULT_EASE_DRESS = {"top": 3.5, "bust": 5.0, "under_bust": 4.0, "waist": 3.0, "hip": 5.0, "thigh": 4.0, "knee": 3.5}
DEFAULT_EASE_KAFTAN = {"yoke": 1.5, "chest": 20.0, "waist": 24.0, "hip": 22.0, "sleeve_root": 4.0, "biceps": 14.0, "cuff": 22.0}
DEFAULT_EASE_TROUSERS = {"waist": 3.0, "hip": 12.0, "thigh": 14.0, "knee": 8.0, "hem": 6.0}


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


def _need(m: dict[str, float], keys: tuple[str, ...], template: tuple[str, ...]) -> None:
    missing = [k for k in keys if k not in m]
    if missing:
        raise ValueError(f"measures missing {missing}; template has {len(template)} fields")


def estimate_hip(m: dict[str, float]) -> float:
    """The women's template has no hip. Thigh over 0.57 is the usual thigh-to-hip ratio."""
    return round(max(m["bust"], m["thigh"] / 0.57), 1)


def draft_dress(m: dict[str, float], hip: float | None = None, ease: dict[str, float] | None = None) -> Draft:
    """Fitted strapless mermaid gown from the women's 17 measures (hip optional)."""
    _need(m, ("bust", "under_bust", "waist", "shoulder_to_bust_point", "shoulder_to_under_bust",
              "shoulder_to_waist", "half_length", "waist_to_knee", "gown_length"), WOMEN)  # fmt: skip
    e = {**DEFAULT_EASE_DRESS, **(ease or {})}
    notes = []
    if hip is None and "hip" in m:
        hip = m["hip"]
        notes.append(f"hip {hip} cm taken from the body, it is not one of the women's 17 measures")
    if hip is None:
        hip = estimate_hip(m)
        notes.append(f"hip not in the women's template, estimated {hip} cm from thigh")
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
        e, notes,
    )  # fmt: skip


def draft_kaftan(m: dict[str, float], length_cm: float | None = None, ease: dict[str, float] | None = None) -> Draft:
    """Long kaftan (tunic, set-in sleeves, V neck) from the men's 14 measures.

    Men's template has no shoulder-to-waist: waist sits at 0.46 of the top length, hip at
    top_length / 1.35, which is how the capture pipeline derives top_length from the hip row.
    """
    _need(m, ("chest", "waist", "hip", "top_length", "biceps", "sleeve_length", "shoulder", "waist_to_knee"), MEN)
    e = {**DEFAULT_EASE_KAFTAN, **(ease or {})}
    base = m["top_length"]
    length = length_cm or round(0.46 * base + m["waist_to_knee"] - 6.0, 1)  # hem 6 cm above the knee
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
        {"sleeve_root": e["sleeve_root"], "biceps_ease": e["biceps"], "cuff_ease": e["cuff"]}, e, [],
    )  # fmt: skip


def draft_trousers(m: dict[str, float], ease: dict[str, float] | None = None) -> Draft:
    """Straight trousers from the men's measures. The rise is trouser_length minus inseam."""
    _need(m, ("waist", "hip", "thigh", "knee", "trouser_length", "trouser_inseam", "waist_to_knee"), MEN)
    e = {**DEFAULT_EASE_TROUSERS, **(ease or {})}
    rise = m["trouser_length"] - m["trouser_inseam"]
    knots = [
        Knot("waist", 0.0, "abs", m["waist"] + e["waist"]),
        Knot("hip", 0.4 * m["waist_to_knee"], "abs", m["hip"] + e["hip"]),
        Knot("thigh", rise + 4.0, "abs", m["thigh"] + e["thigh"]),
        Knot("knee", m["waist_to_knee"], "abs", m["knee"] + e["knee"]),
        Knot("hem", m["trouser_length"], "abs", m["knee"] + e["hem"]),
    ]
    return Draft(
        "trousers", "straight", "male", dict(m), knots,
        {"trouser_length": m["trouser_length"], "inseam": m["trouser_inseam"], "rise": rise},
        {}, e, [],
    )  # fmt: skip
