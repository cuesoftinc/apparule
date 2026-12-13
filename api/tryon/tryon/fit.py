"""Fit read-out: garment against body, per zone, in cm of ease with a label."""

from __future__ import annotations

from dataclasses import asdict, dataclass

import numpy as np

from .body import FOOT, LEG, TORSO, Body
from .clearance import BodySurface, garment_clearance
from .draft import kaftan_length
from .garment import Garment
from .geometry import hull_perimeter, plane_section
from .measure import _limb_girth, girth_at, landmarks, measure_body

Z_AXIS = np.array([0.0, 0.0, 1.0])
LENGTH_TOLERANCE = 1.5
ZONE_BAND = 3.0  # cm either side of a zone's height read for clearance and forced movement
MAX_GAP_DEG = 90.0  # a section whose cloth leaves a wider arc than this does not cover the zone
CLEARANCE_FLOOR = 0.0  # cm; cloth closer to the skin than this reads tight
NOT_COVERED = "not covered"


@dataclass(frozen=True)
class ZoneRule:
    zone: str
    min_ease: float  # below this the zone reads tight
    max_ease: float  # above this it reads loose
    parts: tuple[str, ...] | None = None
    leg: str | None = None  # read one leg, as the tailor's thigh and knee measures do


# Ease windows in cm are product decisions, tunable here. The default drafts sit inside them because
# the defaults were set with them; a default draft read on its own body therefore proves the cloth
# realises the draft, not that the draft fits (fit rows are read on other bodies, see pipeline).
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
        ZoneRule("thigh", 3.0, 16.0, ("trousers_L",), "L"),
        ZoneRule("knee", 12.0, 34.0, ("trousers_L",), "L"),
    ],
}


@dataclass
class ZoneFit:
    zone: str
    body_cm: float
    garment_cm: float
    ease_cm: float | None
    window_cm: tuple[float, float]
    label: str  # fits | tight | loose | not covered (length: fits | short | long)
    clearance_cm: float | None = None  # smallest cloth to skin distance within the zone band
    note: str = ""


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


def _section(g: Garment, z: float, parts: tuple[str, ...] | None, vertices: np.ndarray | None = None) -> np.ndarray:
    mesh = g.mesh
    ok = np.ones(len(mesh.faces), bool)
    if parts is not None:
        keep = [i for i, n in enumerate(mesh.part_names) if n in parts]
        ok = np.isin(mesh.face_part, keep)
    return plane_section(mesh.vertices if vertices is None else vertices, mesh.faces, ok, np.array([0.0, 0.0, z]), Z_AXIS)


def _largest_gap_deg(xy: np.ndarray) -> float:
    c = xy.mean(0)
    ang = np.sort(np.degrees(np.arctan2(xy[:, 1] - c[1], xy[:, 0] - c[0])))
    return float(np.diff(np.concatenate([ang, [ang[0] + 360.0]])).max())


def garment_girth(g: Garment, z: float, parts: tuple[str, ...] | None, vertices: np.ndarray | None = None) -> float | None:
    """Hull girth of the cloth at height z; None where the garment does not cover that height."""
    pts = _section(g, z, parts, vertices)
    if len(pts) < 3:
        return None
    xy = pts[:, :2]
    return hull_perimeter(xy) if _largest_gap_deg(xy) <= MAX_GAP_DEG else None


TIGHT_SHORTFALL = 1.0  # cm the cloth was forced beyond the drafted girth to stay off the skin


def label_for(ease: float, rule: ZoneRule, shortfall: float = 0.0, clearance: float | None = None) -> str:
    if shortfall > TIGHT_SHORTFALL or ease < rule.min_ease or (clearance is not None and clearance < CLEARANCE_FLOOR):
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


def zone_clearance(g: Garment, body: Body, z: float, parts: tuple[str, ...] | None) -> tuple[float | None, float]:
    """(smallest signed cloth to skin distance within the zone band, cm the zone's girth grew when the cloth was moved off the skin)."""
    mesh = g.mesh
    fz = mesh.vertices[mesh.faces][:, :, 2].mean(1)
    ok = np.abs(fz - z) <= ZONE_BAND
    if parts is not None:
        ok &= np.isin(mesh.face_part, [i for i, n in enumerate(mesh.part_names) if n in parts])
    if not ok.any():
        return None, 0.0
    faces = mesh.faces[ok]
    surface = g.surface or BodySurface(body)
    clear = garment_clearance(surface, mesh.vertices, faces, per_face=2)
    before = garment_girth(g, z, parts, g.unpushed) if g.unpushed is not None else None
    after = garment_girth(g, z, parts)
    return clear, 0.0 if before is None or after is None else max(0.0, after - before)


def fit_report(g: Garment, body: Body) -> list[ZoneFit]:
    out: list[ZoneFit] = []
    for rule in RULES[g.draft.kind]:
        z = zone_level(body, rule.zone)
        b = _limb_girth(body, z, rule.leg) if rule.leg else girth_at(body, z, (TORSO, LEG, FOOT))
        gc = garment_girth(g, z, rule.parts)
        if gc is None:
            out.append(ZoneFit(rule.zone, round(b, 1), None, None, (rule.min_ease, rule.max_ease), NOT_COVERED, None, "the garment does not cover this height"))
            continue
        e = gc - b
        clear, forced = zone_clearance(g, body, z, rule.parts)
        short = max(zone_shortfall(g, z, gc, rule.parts, rule.leg), forced)
        note = "hip estimated, not measured" if rule.zone == "hip" and g.draft.sources.get("hip") == "estimated" else ""
        out.append(
            ZoneFit(
                rule.zone,
                round(b, 1),
                round(gc, 1),
                round(e, 1),
                (rule.min_ease, rule.max_ease),
                label_for(e, rule, short, clear),
                None if clear is None else round(clear, 2),
                note,
            )
        )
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
        return kaftan_length(own), lm.hps - float(g.mesh.vertices[sel, 2].min())
    return own["trouser_length"], float(g.mesh.vertices[:, 2].max()) - zmin


def as_dicts(zs: list[ZoneFit]) -> list[dict]:
    return [asdict(z) for z in zs]
