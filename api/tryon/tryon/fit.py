"""Fit read-out: garment against body, per zone, in cm of ease with a label."""

from __future__ import annotations

from dataclasses import asdict, dataclass

import numpy as np

from .body import FOOT, LEG, TORSO, Body
from .garment import Garment
from .geometry import hull_perimeter, plane_section
from .measure import _limb_girth, girth_at, landmarks, measure_body

Z_AXIS = np.array([0.0, 0.0, 1.0])
LENGTH_TOLERANCE = 1.5


@dataclass(frozen=True)
class ZoneRule:
    zone: str
    min_ease: float  # below this the zone reads tight
    max_ease: float  # above this it reads loose
    parts: tuple[str, ...] | None = None
    leg: str | None = None  # read one leg, as the tailor's thigh and knee measures do


# Comfortable ease windows in cm, common dressmaking allowances; tunable per product decision.
RULES: dict[str, list[ZoneRule]] = {
    "dress": [ZoneRule("bust", 2.5, 10.0), ZoneRule("waist", 1.5, 6.0), ZoneRule("hip", 3.0, 12.0)],
    "kaftan": [
        ZoneRule("chest", 12.0, 40.0, ("body",)),
        ZoneRule("waist", 12.0, 45.0, ("body",)),
        ZoneRule("hip", 12.0, 45.0, ("body",)),
    ],
    "trousers": [
        ZoneRule("waist", 1.0, 8.0),
        ZoneRule("hip", 6.0, 22.0),
        ZoneRule("thigh", 6.0, 22.0, ("trousers_L",), "L"),
        ZoneRule("knee", 4.0, 20.0, ("trousers_L",), "L"),
    ],
}


@dataclass
class ZoneFit:
    zone: str
    body_cm: float
    garment_cm: float
    ease_cm: float
    window_cm: tuple[float, float]
    label: str  # fits | tight | loose (length: fits | short | long)


def zone_level(body: Body, zone: str) -> float:
    lm = landmarks(body)
    return {
        "bust": lm.bust,
        "chest": lm.bust,
        "waist": lm.waist,
        "hip": lm.hip,
        "thigh": lm.crotch - 4.0,
        "knee": lm.knee,
    }[zone]


def garment_girth(g: Garment, z: float, parts: tuple[str, ...] | None) -> float:
    mesh = g.mesh
    ok = np.ones(len(mesh.faces), bool)
    if parts is not None:
        keep = [i for i, n in enumerate(mesh.part_names) if n in parts]
        ok = np.isin(mesh.face_part, keep)
    pts = plane_section(mesh.vertices, mesh.faces, ok, np.array([0.0, 0.0, z]), Z_AXIS)
    return hull_perimeter(pts[:, :2]) if len(pts) >= 3 else 0.0


TIGHT_SHORTFALL = 1.0  # cm the cloth was forced beyond the drafted girth to stay off the skin


def label_for(ease: float, rule: ZoneRule, shortfall: float = 0.0) -> str:
    if shortfall > TIGHT_SHORTFALL or ease < rule.min_ease:
        return "tight"
    return "loose" if ease > rule.max_ease else "fits"


def zone_shortfall(g: Garment, z: float, actual: float, parts: tuple[str, ...] | None, leg: str | None = None) -> float:
    """cm by which the mesh girth exceeds the drafted girth where the draft was smaller than the body allows."""
    for sh in g.shells:
        if (parts is not None and sh.name not in parts) or (sh.name.startswith("trousers_") and leg is None):
            continue
        lv = np.asarray(sh.levels)
        if sh.meta.get("vertical", True) and lv.min() <= z <= lv.max():
            return float(actual - sh.envelope[int(np.abs(lv - z).argmin())])
    return 0.0


def fit_report(g: Garment, body: Body) -> list[ZoneFit]:
    out: list[ZoneFit] = []
    for rule in RULES[g.draft.kind]:
        z = zone_level(body, rule.zone)
        b = _limb_girth(body, z, rule.leg) if rule.leg else girth_at(body, z, (TORSO, LEG, FOOT))
        gc = garment_girth(g, z, rule.parts)
        e = gc - b
        out.append(ZoneFit(rule.zone, round(b, 1), round(gc, 1), round(e, 1), (rule.min_ease, rule.max_ease), label_for(e, rule, zone_shortfall(g, z, gc, rule.parts, rule.leg))))
    target, actual = length_pair(g, body)
    d = actual - target
    out.append(
        ZoneFit("length", round(target, 1), round(actual, 1), round(d, 1), (-LENGTH_TOLERANCE, LENGTH_TOLERANCE),
                "fits" if abs(d) <= LENGTH_TOLERANCE else "short" if d < 0 else "long")
    )  # fmt: skip
    return out


def length_pair(g: Garment, body: Body) -> tuple[float, float]:
    """(length this person needs, length read back from the mesh), cm."""
    own = measure_body(body)
    lm = landmarks(body)
    zmin = float(g.mesh.vertices[:, 2].min())
    k = g.draft.kind
    if k == "dress":
        return own["gown_length"], lm.hps - zmin
    if k == "kaftan":
        body_part = [i for i, n in enumerate(g.mesh.part_names) if n == "body"]
        sel = np.isin(g.mesh.part, body_part)
        return round(0.46 * own["top_length"] + own["waist_to_knee"] - 6.0, 1), lm.hps - float(g.mesh.vertices[sel, 2].min())
    return own["trouser_length"], float(g.mesh.vertices[:, 2].max()) - zmin


def as_dicts(zs: list[ZoneFit]) -> list[dict]:
    return [asdict(z) for z in zs]
