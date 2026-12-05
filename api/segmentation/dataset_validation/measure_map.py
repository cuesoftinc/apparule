"""Which dataset columns hold each Apparule template measure, and where the landmark definitions differ.

`direct`: the dataset's landmark and path are the mesh tape's (docs/capture-qc.md, benchmark/body_truth.py).
`proxy`: the same body part, but the level, the path or the posture differs; a bias is expected and stated.
`unmatched`: no column measures it; never forced.
Derived columns are sums of the dataset's columns with a coefficient each (heights subtract to lengths).
"""

from dataclasses import dataclass

from benchmark.fields import ALL_NAMES, TEMPLATES

DIRECT, PROXY, UNMATCHED = "direct", "proxy", "unmatched"


@dataclass(frozen=True)
class Match:
    columns: tuple[tuple[str, float], ...]  # (ANSUR II column, coefficient); the sum is in mm
    tier: str
    note: str  # where the dataset's definition differs from the mesh tape's
    mendeley: str | None = None  # the Mendeley column carrying the same label (definition unverifiable), or None


def _c(*cols: tuple[str, float]) -> tuple[tuple[str, float], ...]:
    return cols


MAP: dict[str, Match] = {
    "shoulder": Match(
        _c(("biacromialbreadth", 1)),
        DIRECT,
        "acromion to acromion, beam caliper, seated; the mesh takes the straight distance between its two acromion points",
        "ShoulderWidth",
    ),
    "bust": Match(
        _c(("chestcircumference", 1)),
        DIRECT,
        "horizontal girth at the fullest part of the chest, at chest point anterior, quiet breath out; the same tape as the mesh bust girth",
    ),
    "chest": Match(
        _c(("chestcircumference", 1)),
        DIRECT,
        "horizontal girth at the fullest part of the chest (men's landmark is also chest point anterior since ANSUR II); the same tape as the mesh chest girth",
    ),
    "under_bust": Match((), UNMATCHED, "ANSUR II has no under-bust girth"),
    "bust_span": Match((), UNMATCHED, "ANSUR II has no apex-to-apex distance"),
    "waist": Match(
        _c(("waistcircumference", 1)),
        PROXY,
        "taped at the navel (omphalion),"
        " not at the natural waist (the narrowest girth between the fold and the hip), so it reads high where the navel lies below the narrowest part",
        "Waist",
    ),
    "hip": Match(
        _c(("buttockcircumference", 1)),
        DIRECT,
        "horizontal girth at the maximum protrusion of the buttock, the mesh's own hip definition",
        "Hips",
    ),
    "shoulder_to_bust_point": Match(
        _c(("cervicaleheight", 1), ("chestheight", -1)),
        PROXY,
        "the vertical drop from cervicale (base of the neck,"
        " back) to chest point anterior; the mesh measures the surface arc down the front from the neck base, which is longer by the bust's protrusion",
    ),
    "shoulder_to_under_bust": Match((), UNMATCHED, "ANSUR II has no under-bust landmark"),
    "shoulder_to_waist": Match(
        _c(("waistbacklength", 1)),
        PROXY,
        "the surface length down the back from cervicale to the omphalion level; the mesh measures down the front to the natural waist, and the front adds the bust or belly",
        "ShoulderToWaist",
    ),
    "half_length": Match(
        _c(("cervicaleheight", 1), ("buttockheight", -1)),
        PROXY,
        "the vertical drop from cervicale to the level of the fullest buttock, the mesh's hip level; the mesh measures the front surface arc, longer by the bust and belly",
    ),
    "waist_to_knee": Match(
        _c(("waistheightomphalion", 1), ("lateralfemoralepicondyleheight", -1)),
        PROXY,
        "the vertical drop from the navel to the knee joint axis (the standing lateral femoral epicondyle); the "
        "mesh follows the side outline from the natural waist to the knee joint",
        "WaistToKnee",
    ),
    "gown_length": Match((), UNMATCHED, "the mesh's path runs over the bust apex then plumb to the ankle; no ANSUR II dimension follows it"),
    "skirt_length": Match(
        _c(("waistheightomphalion", 1), ("lateralmalleolusheight", -1)),
        PROXY,
        "navel height minus lateral malleolus height, plumb as the mesh's skirt line; the mesh starts at the natural waist and ends at the ankle joint",
    ),
    "trouser_length": Match(
        _c(("waistheightomphalion", 1), ("lateralmalleolusheight", -1)),
        PROXY,
        "navel height minus lateral malleolus height, a vertical drop; the mesh follows the side outline over the hip,"
        " longer by about a centimetre or two, from the natural waist to the ankle joint",
        "LegLength",
    ),
    "thigh": Match(
        _c(("thighcircumference", 1)),
        DIRECT,
        "girth at the gluteal furrow, square to the thigh, standing with the legs apart; the mesh takes 5 cm below the crotch, square to the thigh",
    ),
    "knee": Match((), UNMATCHED, "ANSUR II has no knee girth (only heights and lengths at the knee)"),
    "sleeve_length": Match(
        _c(("sleeveoutseam", 1)),
        DIRECT,
        "acromion to stylion straight along the arm, arms straight, palms forward; the mesh sums acromion to elbow joint and elbow to wrist joint, a few millimetres longer",
        "ArmLength",
    ),
    "sleeve_width": Match(
        _c(("bicepscircumferenceflexed", 1)),
        PROXY,
        "girth of the upper arm with the elbow bent and the fist clenched hard (a flexed muscle); the mesh tapes the relaxed arm halfway to the elbow, so the dataset reads high",
    ),
    "top_length": Match(
        _c(("cervicaleheight", 1), ("crotchheight", -1)),
        PROXY,
        "the vertical drop from cervicale to the crotch; the mesh measures the surface arc down the front from the neck base, longer by the chest and belly",
    ),
    "shin": Match(
        _c(("lateralfemoralepicondyleheight", 1), ("lateralmalleolusheight", -1)),
        PROXY,
        "the vertical distance from the knee joint axis to the lateral malleolus; the mesh measures the straight distance between its knee and ankle joint centres",
    ),
    "trouser_inseam": Match(
        _c(("crotchheight", 1), ("lateralmalleolusheight", -1)),
        PROXY,
        "crotch height minus lateral malleolus height; the mesh follows the inner outline from the crotch to the ankle joint",
    ),
    "biceps": Match(
        _c(("bicepscircumferenceflexed", 1)),
        PROXY,
        "girth of the upper arm flexed as hard as the person can; the mesh tapes the relaxed arm halfway to the elbow, so the dataset reads high",
    ),
    "neck": Match(
        _c(("neckcircumference", 1)),
        PROXY,
        "girth at the Adam's apple (infrathyroid), square to the neck; the mesh takes the narrowest girth between the neck base and the skull base",
    ),
}
assert set(MAP) == set(ALL_NAMES), set(MAP) ^ set(ALL_NAMES)

# Mendeley columns (inches; trailing spaces in the file's headers are stripped on load).
MENDELEY_COLUMNS = ("ShoulderWidth", "Waist", "Hips", "ArmLength", "ShoulderToWaist", "WaistToKnee", "LegLength")


def ansur_columns() -> tuple[str, ...]:
    """Every ANSUR II column the map needs, in a stable order."""
    seen: dict[str, None] = {}
    for m in MAP.values():
        for col, _ in m.columns:
            seen[col] = None
    return tuple(seen)


def measures(sex: str, tier: str | None = None) -> tuple[str, ...]:
    """The template's measures the map matches (all tiers but unmatched), or only those of one tier."""
    return tuple(n for n in TEMPLATES[sex] if (MAP[n].tier == tier if tier else MAP[n].tier != UNMATCHED))


def unmatched(sex: str) -> tuple[str, ...]:
    return tuple(n for n in TEMPLATES[sex] if MAP[n].tier == UNMATCHED)
