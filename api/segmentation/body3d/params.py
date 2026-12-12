"""Body parameters: Anny's phenotype values plus the look (skin tone, hair, eyes)."""

from __future__ import annotations

from dataclasses import asdict, dataclass, field, replace
from typing import Any

from .skin_model import MELANIN, tone_srgb

# Skin tones as 8-bit sRGB base colours for the albedo, light to deep, computed from melanin density (skin_model.py). Each
# entry is the colour of well-lit, unblemished skin on the forearm. The deep tones are the range seen across Nigerian and
# wider West African skin; the light tones cover the same scale up to very fair skin.
SKIN_TONES: dict[str, tuple[int, int, int]] = {name: tone_srgb(name) for name in MELANIN}

HAIR_COLOURS: dict[str, tuple[int, int, int]] = {
    "black": (20, 16, 14),
    "dark_brown": (46, 30, 22),
    "brown": (78, 52, 34),
    "auburn": (104, 48, 28),
    "burgundy": (74, 22, 34),
    "blonde": (176, 136, 82),
    "grey": (150, 148, 146),
    "white": (222, 220, 214),
}

# Plain cotton jersey dyes (sRGB), chosen on BodyParams.clothing.
CLOTHING_COLOURS: dict[str, tuple[int, int, int]] = {
    "grey": (128, 130, 134),
    "ivory": (214, 206, 192),
    "black": (34, 33, 35),
    "charcoal": (74, 76, 80),
    "navy": (38, 50, 82),
    "sage": (132, 148, 124),
    "terracotta": (176, 98, 76),
    "dusty_rose": (196, 146, 144),
}

# Head wrap and hijab fabrics: the clothing dyes that suit cloth worn on the head.
WRAP_COLOURS: tuple[str, ...] = ("ivory", "black", "navy", "sage", "terracotta", "dusty_rose")

# Headwear is cloth, not hair: BodyParams.hair names one of these and hair_colour then names a fabric from WRAP_COLOURS.
WRAPS: tuple[str, ...] = ("hijab", "head_wrap")

EYE_COLOURS = ("brown", "brownlight", "green", "bluegreen", "blue", "grey")


def hair_styles() -> tuple[str, ...]:
    """Every hair style id, the wraps included."""
    from .hair import ids

    return (*ids(), *WRAPS)


def hair_rgb(hair_colour: str) -> tuple[int, int, int]:
    """The strand colour: a wrap's fabric names no hair, so the brows and any hair under it stay black."""
    return HAIR_COLOURS.get(hair_colour, HAIR_COLOURS["black"])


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
    cupsize: float = 0.5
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
    clothing: str = "grey"
    face: dict[str, float] = field(default_factory=dict)
    expression: dict[str, float] = field(default_factory=dict)
    extras: dict[str, Any] = field(default_factory=dict)

    def phenotype(self) -> dict[str, float]:
        total = (self.african + self.asian + self.caucasian) or 1.0
        return {
            "gender": self.gender,
            "age": self.age,
            "muscle": self.muscle,
            "weight": self.weight,
            "cupsize": self.cupsize,
            "height": self.height,
            "proportions": self.proportions,
            "african": self.african / total,
            "asian": self.asian / total,
            "caucasian": self.caucasian / total,
        }

    def validate(self) -> None:
        for key in ("gender", "age", "height", "weight", "cupsize", "muscle", "proportions"):
            value = getattr(self, key)
            high = 3.0 if key == "weight" else 1.0  # Anny's weight axis runs past 1 for heavier builds
            if not 0.0 <= value <= high:
                raise ValueError(f"{key} must be within [0, {high:g}], got {value}")
        for key in ("african", "asian", "caucasian"):
            if getattr(self, key) < 0:
                raise ValueError(f"{key} must not be negative")
        if self.skin_tone not in SKIN_TONES:
            raise ValueError(f"unknown skin tone {self.skin_tone!r}; choose from {sorted(SKIN_TONES)}")
        for label, values, low in (("face", self.face, -1.0), ("expression", self.expression, 0.0)):
            for key, value in values.items():
                if not low <= value <= 1.0:
                    raise ValueError(f"{label} value {key} must be within [{low}, 1], got {value}")
        if self.clothing not in CLOTHING_COLOURS:
            raise ValueError(f"unknown clothing colour {self.clothing!r}; choose from {sorted(CLOTHING_COLOURS)}")
        if self.eye_colour not in EYE_COLOURS:
            raise ValueError(f"unknown eye colour {self.eye_colour!r}; choose from {sorted(EYE_COLOURS)}")
        if self.hair is not None and self.hair not in hair_styles():
            raise ValueError(f"unknown hair style {self.hair!r}; choose from {sorted(hair_styles())}")
        colours = WRAP_COLOURS if self.hair in WRAPS else tuple(HAIR_COLOURS)
        if self.hair_colour not in colours:
            raise ValueError(f"unknown {'wrap fabric' if self.hair in WRAPS else 'hair colour'} {self.hair_colour!r}; choose from {sorted(colours)}")

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


# Four review bodies: varied sex, height, build and skin tone.
PRESETS: dict[str, BodyParams] = {
    "amara": BodyParams(
        name="amara",
        clothing="grey",
        face={
            "nose-flaring-incr": 0.25,
            "nose-nostrils-width-incr": 0.3,
            "nose-width1-incr": 0.15,
            "nose-point-width-incr": 0.1,
            "mouth-upperlip-volume-incr": 0.2,
            "mouth-lowerlip-volume-incr": 0.3,
            "mouth-cupidsbow-incr": 0.3,
            "l-cheek-bones-incr": 0.3,
            "r-cheek-bones-incr": 0.3,
            "chin-width-incr": -0.2,
            "l-eye-scale-incr": 0.15,
            "r-eye-scale-incr": 0.15,
            "eyebrows-trans-up": 0.1,
            "head-fat-incr": -0.2,
        },
        expression={
            "mouthPressLeft": 0.22,
            "mouthPressRight": 0.22,
            "mouthSmileLeft": 0.12,
            "mouthSmileRight": 0.12,
            "browInnerUp": 0.22,
            "browOuterUpLeft": 0.08,
            "browOuterUpRight": 0.08,
        },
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
        clothing="grey",
        face={
            "chin-jaw-drop-incr": 0.1,
            "chin-prominent-incr": 0.25,
            "chin-width-incr": 0.2,
            "head-fat-incr": -0.4,
            "l-cheek-volume-incr": -0.3,
            "r-cheek-volume-incr": -0.3,
            "nose-width1-incr": 0.3,
            "nose-flaring-incr": 0.2,
            "nose-scale-vert-incr": 0.1,
            "mouth-lowerlip-volume-incr": 0.15,
            "mouth-scale-horiz-incr": 0.1,
            "eyebrows-trans-up": 0.1,
            "l-eye-height1-incr": -0.15,
            "r-eye-height1-incr": -0.15,
        },
        expression={
            "mouthPressLeft": 0.22,
            "mouthPressRight": 0.22,
            "mouthSmileLeft": 0.04,
            "mouthSmileRight": 0.04,
            "browInnerUp": 0.22,
            "browOuterUpLeft": 0.08,
            "browOuterUpRight": 0.08,
        },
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
        hair="low_cut",
        hair_colour="black",
        eyebrows="eyebrow002",
        eyelashes=None,
        eye_colour="brown",
    ),
    "mei": BodyParams(
        name="mei",
        clothing="grey",
        face={
            "l-eye-epicanthus-out": 0.5,
            "r-eye-epicanthus-out": 0.5,
            "l-eye-height1-incr": -0.1,
            "r-eye-height1-incr": -0.1,
            "l-eye-corner1-up": 0.15,
            "r-eye-corner1-up": 0.15,
            "nose-scale-vert-incr": -0.15,
            "nose-point-up": 0.1,
            "l-cheek-bones-incr": 0.3,
            "r-cheek-bones-incr": 0.3,
            "chin-prominent-incr": -0.2,
            "head-fat-incr": -0.1,
            "eyebrows-trans-up": 0.1,
        },
        expression={
            "mouthPressLeft": 0.22,
            "mouthPressRight": 0.22,
            "mouthSmileLeft": 0.12,
            "mouthSmileRight": 0.12,
            "browInnerUp": 0.22,
            "browOuterUpLeft": 0.08,
            "browOuterUpRight": 0.08,
        },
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
        clothing="grey",
        face={
            "nose-hump-incr": 0.3,
            "nose-scale-depth-incr": 0.2,
            "nose-point-up": -0.1,
            "eyebrows-trans-up": 0.2,
            "l-eye-bag-incr": 0.3,
            "r-eye-bag-incr": 0.3,
            "neck-double-incr": 0.2,
            "chin-cleft-incr": 0.25,
            "chin-prominent-incr": 0.2,
            "mouth-upperlip-volume-incr": -0.3,
            "mouth-lowerlip-volume-incr": -0.2,
            "head-fat-incr": 0.15,
        },
        expression={
            "mouthPressLeft": 0.22,
            "mouthPressRight": 0.22,
            "mouthSmileLeft": 0.05,
            "mouthSmileRight": 0.05,
            "browInnerUp": 0.22,
            "browOuterUpLeft": 0.08,
            "browOuterUpRight": 0.08,
        },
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

# The one chosen model (R108, R150): the Step 4 "Try Looks On" woman, short cropped black hair, deep brown skin, an oval face with high cheekbones and a slim, tall build.
PRESETS["chosen"] = replace(
    PRESETS["amara"],
    name="chosen",
    hair="low_cut",
    hair_colour="black",
    skin_tone="very_deep",
    height=0.68,
    weight=0.4,
    cupsize=0.42,
    proportions=0.6,
    face={
        "nose-flaring-incr": -0.05,
        "nose-nostrils-width-incr": -0.1,
        "nose-width1-incr": -0.3,
        "nose-point-width-incr": -0.2,
        "mouth-upperlip-volume-incr": 0.0,
        "mouth-lowerlip-volume-incr": 0.1,
        "mouth-cupidsbow-incr": 0.25,
        "mouth-scale-horiz-incr": -0.25,
        "l-cheek-bones-incr": 0.45,
        "r-cheek-bones-incr": 0.45,
        "chin-width-incr": -0.5,
        "chin-prominent-incr": 0.1,
        "l-eye-scale-incr": 0.2,
        "r-eye-scale-incr": 0.2,
        "eyebrows-trans-up": 0.1,
        "head-fat-incr": -0.6,
    },
    expression={
        "mouthPressLeft": 0.08,
        "mouthPressRight": 0.08,
        "mouthSmileLeft": 0.1,
        "mouthSmileRight": 0.1,
        "browInnerUp": 0.15,
        "browOuterUpLeft": 0.05,
        "browOuterUpRight": 0.05,
    },
)

# Her male counterpart (R150): chidi's build with her skin, hair, eye and brow styling and the same face family (oval, high cheekbones, narrow nose, soft lips).
PRESETS["chosen_man"] = replace(
    PRESETS["chidi"],
    name="chosen_man",
    hair="low_cut",
    hair_colour="black",
    eyebrows="eyebrow001",
    eye_colour="brown",
    skin_tone="very_deep",
    face={
        "chin-jaw-drop-incr": 0.05,
        "chin-prominent-incr": 0.15,
        "chin-width-incr": -0.05,
        "head-fat-incr": -0.4,
        "l-cheek-bones-incr": 0.3,
        "r-cheek-bones-incr": 0.3,
        "l-cheek-volume-incr": -0.25,
        "r-cheek-volume-incr": -0.25,
        "nose-width1-incr": 0.05,
        "nose-flaring-incr": 0.05,
        "mouth-lowerlip-volume-incr": 0.1,
        "mouth-upperlip-volume-incr": 0.0,
        "mouth-scale-horiz-incr": -0.05,
        "eyebrows-trans-up": 0.1,
        "l-eye-scale-incr": 0.2,
        "r-eye-scale-incr": 0.2,
        "l-eye-height1-incr": 0.2,
        "r-eye-height1-incr": 0.2,
    },
    expression={
        "mouthPressLeft": 0.08,
        "mouthPressRight": 0.08,
        "mouthSmileLeft": 0.08,
        "mouthSmileRight": 0.08,
        "browInnerUp": 0.15,
        "browOuterUpLeft": 0.05,
        "browOuterUpRight": 0.05,
    },
)
