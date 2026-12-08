"""Which dataset columns hold each Apparule template measure, and where the landmark definitions differ.

`direct`: the dataset's landmark and path are the mesh tape's (docs/capture-qc.md, benchmark/body_truth.py).
`proxy`: the same body part, but the level, the path or the posture differs; a bias is expected and stated.
`unmatched`: no column measures it; never forced.
Derived columns are sums of the dataset's columns with a coefficient each (heights subtract to lengths).
"""

from dataclasses import dataclass

from benchmark.fields import ALL_NAMES, TARGET_CM, TEMPLATES, kind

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
        "maximum horizontal girth at the level of chest point anterior (the fullest part of the chest), arms relaxed, at the top of a quiet breath;"
        " the mesh tapes the same level with the arms hanging and does not breathe",
    ),
    "chest": Match(
        _c(("chestcircumference", 1)),
        DIRECT,
        "maximum horizontal girth at the level of chest point anterior (men's landmark too since ANSUR II), arms relaxed, at the top of a quiet breath;"
        " the mesh tapes the same level with the arms hanging and does not breathe",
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
    "gown_length": Match(
        _c(("cervicaleheight", 1), ("lateralmalleolusheight", -1)),
        PROXY,
        "the vertical drop from cervicale to the lateral malleolus; the mesh's gown runs down the front over the bust apex then plumb to the ankle joint,"
        " longer by the bust's arc (the same proxy construction as `top_length` and `half_length`)",
    ),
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
        "girth at the gluteal furrow (the juncture of buttock and thigh), square to the thigh, legs apart; the mesh tapes 1 cm under the crotch, square to the"
        " thigh: on Anny meshes the buttock-thigh bend lies at the crotch (median 0.4 cm under it for women and 0.4 cm over it for men, 80 synthetic bodies)",
    ),
    "knee": Match(
        _c(("lowerthighcircumference", 1)),
        PROXY,
        "girth of the thigh at the suprapatella (the top of the kneecap), horizontal, standing; the mesh tapes the girth at the knee joint, square to the leg,"
        " a few centimetres lower where the leg is narrower (the level gap is measured on the fitted meshes in C)",
    ),
    "sleeve_length": Match(
        _c(("sleeveoutseam", 1)),
        DIRECT,
        "acromion to stylion, arms straight at the sides, palms forward, a tape that follows the shoulder and deltoid and spans the hollows (handbook 6.4.74);"
        " the mesh lays the same tape from its acromion point to the wrist joint (stylion's level, on the thumb side) in three planes about that line, averaged",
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

# Mesh measures that are not template measures but match an ANSUR column by definition: scored and fitted beside the template's.
EXTRA: dict[str, Match] = {
    "waist_navel": Match(
        _c(("waistcircumference", 1)),
        DIRECT,
        "the girth at the navel (omphalion) on both sides; the mesh's navel is its ring of finely meshed vertices on the front midline (`landmarks.NAVEL_VERTICES`)",
    ),
}

# Mendeley columns (inches; trailing spaces in the file's headers are stripped on load).
MENDELEY_COLUMNS = ("ShoulderWidth", "Waist", "Hips", "ArmLength", "ShoulderToWaist", "WaistToKnee", "LegLength")


def ansur_columns() -> tuple[str, ...]:
    """Every ANSUR II column the map needs, in a stable order."""
    seen: dict[str, None] = {}
    for m in (*MAP.values(), *EXTRA.values()):
        for col, _ in m.columns:
            seen[col] = None
    return tuple(seen)


def kind_of(name: str) -> str:
    """`circumference` or `length`, as benchmark.fields.kind for the template's measures and the extras."""
    return "circumference" if name in EXTRA or kind(name) == "circumference" else "length"


def target_of(name: str) -> float:
    return TARGET_CM[kind_of(name)]


def fit_names(sex: str, which: str) -> tuple[str, ...]:
    """The measures a fit is told. `all`: every matched template measure but the natural waist, plus the navel girth ANSUR's waist is taken at
    (the natural waist is then read off the fitted body); `direct`: the five direct measures only."""
    if which == "direct":
        return measures(sex, DIRECT)
    return tuple(n for n in measures(sex) if n != "waist") + tuple(EXTRA)


def scored_names(sex: str) -> tuple[str, ...]:
    """Every measure scored against ANSUR: the matched template measures and the extra mesh measures."""
    return measures(sex) + tuple(EXTRA)


def measures(sex: str, tier: str | None = None) -> tuple[str, ...]:
    """The template's measures the map matches (all tiers but unmatched), or only those of one tier."""
    return tuple(n for n in TEMPLATES[sex] if (MAP[n].tier == tier if tier else MAP[n].tier != UNMATCHED))


def unmatched(sex: str) -> tuple[str, ...]:
    return tuple(n for n in TEMPLATES[sex] if MAP[n].tier == UNMATCHED)
