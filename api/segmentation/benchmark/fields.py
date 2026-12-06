"""The vault measures (docs/flows/vault.md §2): women 18, men 14, 24 distinct names."""

WOMEN = (
    "shoulder",
    "bust",
    "under_bust",
    "bust_span",
    "waist",
    "hip",
    "shoulder_to_bust_point",
    "shoulder_to_under_bust",
    "shoulder_to_waist",
    "half_length",
    "waist_to_knee",
    "gown_length",
    "skirt_length",
    "trouser_length",
    "thigh",
    "knee",
    "sleeve_length",
    "sleeve_width",
)
MEN = (
    "shoulder",
    "chest",
    "waist",
    "top_length",
    "thigh",
    "hip",
    "knee",
    "shin",
    "waist_to_knee",
    "trouser_length",
    "trouser_inseam",
    "biceps",
    "sleeve_length",
    "neck",
)
TEMPLATES = {"women": WOMEN, "men": MEN}
CIRCUMFERENCES = frozenset({"bust", "chest", "under_bust", "waist", "hip", "neck", "thigh", "knee", "biceps", "sleeve_width"})
ALL_NAMES = tuple(dict.fromkeys(WOMEN + MEN))

# Dated default C21 (3 Dec 2026): mean absolute error per measure, in cm.
TARGET_CM = {"circumference": 2.0, "length": 1.5}


def kind(name: str) -> str:
    return "circumference" if name in CIRCUMFERENCES else "length"


def target_cm(name: str) -> float:
    return TARGET_CM[kind(name)]


# docs/flows/vault.md §2: the advisory range (cm) a tailor's tape reads on an adult.
ADVISORY_CM = {
    "shoulder": (30, 60),
    "bust": (60, 160),
    "chest": (70, 160),
    "under_bust": (55, 140),
    "bust_span": (12, 30),
    "waist": (50, 150),
    "shoulder_to_bust_point": (18, 40),
    "shoulder_to_under_bust": (25, 50),
    "shoulder_to_waist": (30, 60),
    "half_length": (30, 70),
    "waist_to_knee": (40, 75),
    "gown_length": (90, 170),
    "skirt_length": (40, 120),
    "trouser_length": (80, 120),
    "thigh": (40, 90),
    "knee": (25, 60),
    "sleeve_length": (15, 70),
    "sleeve_width": (20, 50),
    "top_length": (55, 100),
    "hip": (70, 160),
    "shin": (20, 50),
    "trouser_inseam": (60, 95),
    "biceps": (20, 50),
    "neck": (25, 55),
}


SLACK = 0.25  # a broken tape reads far outside the range; a heavy or tall body only a little


def out_of_range(cm: dict[str, float], slack: float = SLACK) -> dict[str, float]:
    """The fields whose value lies more than `slack` (a fraction) outside the vault's advisory range."""
    return {n: v for n, v in cm.items() if not ADVISORY_CM[n][0] * (1 - slack) <= v <= ADVISORY_CM[n][1] * (1 + slack)}
