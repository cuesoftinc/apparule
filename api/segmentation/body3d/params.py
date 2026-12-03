"""Body parameters: Anny's phenotype values plus the look (skin tone, hair, eyes)."""

from __future__ import annotations

from dataclasses import asdict, dataclass, field
from typing import Any

# Skin tones as 8-bit sRGB base colours for the albedo, light to deep (the exporter converts
# them to linear light). Each entry is the colour of well-lit, unblemished skin on the forearm. The deep tones are the range
# seen across Nigerian and wider West African skin; the light tones cover the same scale
# up to very fair skin.
SKIN_TONES: dict[str, tuple[int, int, int]] = {
    "very_light": (236, 196, 176),
    "light": (222, 172, 143),
    "light_medium": (205, 150, 114),
    "medium": (178, 122, 86),
    "medium_deep": (146, 96, 64),
    "deep": (108, 68, 46),
    "very_deep": (78, 49, 34),
    "ebony": (58, 36, 27),
}

HAIR_COLOURS: dict[str, tuple[int, int, int]] = {
    "black": (20, 16, 14),
    "dark_brown": (46, 30, 22),
    "brown": (78, 52, 34),
    "auburn": (104, 48, 28),
    "blonde": (176, 136, 82),
    "grey": (150, 148, 146),
}

EYE_COLOURS = ("brown", "brownlight", "green", "bluegreen", "blue", "grey")


@dataclass
class BodyParams:
    """One body. Phenotype fields are Anny's own, each in [0, 1].

    gender: 0 male, 1 female. age: 0.67 is a young adult, 1.0 is old.
    height, weight, muscle, proportions: 0.5 is average. african, asian and caucasian are
    shape weights (normalised to sum to 1) and shape the face and body morphology; they are
    independent of the skin tone, which is chosen separately.
    """

    name: str = "body"
    gender: float = 1.0
    age: float = 0.67
    height: float = 0.5
    weight: float = 0.5
    muscle: float = 0.5
    proportions: float = 0.5
    african: float = 1 / 3
    asian: float = 1 / 3
    caucasian: float = 1 / 3
    skin_tone: str = "medium"
    skin_variation: int = 1
    hair: str | None = "short02"
    hair_colour: str = "black"
    eyebrows: str | None = "eyebrow001"
    eyelashes: str | None = "eyelashes01"
    eye_colour: str = "brown"
    freckles: float = 0.0
    base_layer: bool = True
    extras: dict[str, Any] = field(default_factory=dict)

    def phenotype(self) -> dict[str, float]:
        total = (self.african + self.asian + self.caucasian) or 1.0
        return {
            "gender": self.gender,
            "age": self.age,
            "muscle": self.muscle,
            "weight": self.weight,
            "height": self.height,
            "proportions": self.proportions,
            "african": self.african / total,
            "asian": self.asian / total,
            "caucasian": self.caucasian / total,
        }

    def validate(self) -> None:
        for key in ("gender", "age", "height", "weight", "muscle", "proportions"):
            value = getattr(self, key)
            if not 0.0 <= value <= 1.0:
                raise ValueError(f"{key} must be within [0, 1], got {value}")
        for key in ("african", "asian", "caucasian"):
            if getattr(self, key) < 0:
                raise ValueError(f"{key} must not be negative")
        if self.skin_tone not in SKIN_TONES:
            raise ValueError(f"unknown skin tone {self.skin_tone!r}; choose from {sorted(SKIN_TONES)}")
        if self.eye_colour not in EYE_COLOURS:
            raise ValueError(f"unknown eye colour {self.eye_colour!r}; choose from {sorted(EYE_COLOURS)}")
        if self.hair_colour not in HAIR_COLOURS:
            raise ValueError(f"unknown hair colour {self.hair_colour!r}; choose from {sorted(HAIR_COLOURS)}")

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


# Four review bodies: varied sex, height, build and skin tone.
PRESETS: dict[str, BodyParams] = {
    "amara": BodyParams(
        name="amara",
        gender=1.0,
        age=0.67,
        height=0.62,
        weight=0.55,
        muscle=0.45,
        proportions=0.55,
        african=1.0,
        asian=0.0,
        caucasian=0.0,
        skin_tone="very_deep",
        hair="afro01",
        hair_colour="black",
        eyebrows="eyebrow001",
        eye_colour="brown",
    ),
    "chidi": BodyParams(
        name="chidi",
        gender=0.0,
        age=0.7,
        height=0.82,
        weight=0.42,
        muscle=0.72,
        proportions=0.5,
        african=1.0,
        asian=0.0,
        caucasian=0.0,
        skin_tone="deep",
        hair="short02",
        hair_colour="black",
        eyebrows="eyebrow002",
        eyelashes=None,
        eye_colour="brown",
    ),
    "mei": BodyParams(
        name="mei",
        gender=1.0,
        age=0.64,
        height=0.22,
        weight=0.32,
        muscle=0.4,
        proportions=0.6,
        african=0.0,
        asian=1.0,
        caucasian=0.0,
        skin_tone="light_medium",
        hair="bob01",
        hair_colour="black",
        eyebrows="eyebrow004",
        eye_colour="brown",
    ),
    "tom": BodyParams(
        name="tom",
        gender=0.0,
        age=0.78,
        height=0.45,
        weight=0.82,
        muscle=0.35,
        proportions=0.4,
        african=0.0,
        asian=0.0,
        caucasian=1.0,
        skin_tone="light",
        hair="short01",
        hair_colour="auburn",
        eyebrows="eyebrow003",
        eyelashes=None,
        eye_colour="blue",
        freckles=0.5,
    ),
}
