"""A person's body as a photographic .glb: fitted to their measurements on Anny, of their own sex, in the hair and skin they chose."""

import hashlib
import json
import tempfile
import threading
from collections import OrderedDict
from dataclasses import dataclass, replace
from pathlib import Path

import numpy as np

MESH_VERSION = 5  # 4: heavy builds keep their girths (the fit tapes the body at the stated height, the export extrapolates weight past 1); 5: no dark speckles on the head
CACHE_SIZE = 32
SEXES = ("women", "men", "neutral")
GENDER_OF = {"women": 0.95, "men": 0.05, "neutral": 0.5}
FITTED = ("weight", "muscle", "proportions", "cupsize")
RANGES = {"weight": (0.0, 3.0), "muscle": (0.0, 1.0), "proportions": (0.0, 1.0), "cupsize": (0.0, 1.0)}
TORSO = ("bust", "chest")
GIRTHS = ("bust", "waist", "hip")  # bust stands for the chest on a men's template
MAX_EVALS = 40  # least-squares function evaluations, finite differences excluded; each solves one body to the stature and tapes it
# A unit of muscle, proportions or cup size away from the average body costs this many cm of girth error: three girths and four
# parameters leave a direction the girths do not pin, and it stays at the average. Weight carries no prior, so a heavy build is reached.
PRIOR = {"weight": 0.0, "muscle": 1.0, "proportions": 1.0, "cupsize": 1.0}
TEXTURE_SIZE = 1024


class NotEnoughMeasures(ValueError):
    pass


def clean(measures: dict[str, float]) -> dict[str, float]:
    """The girths the fit reads, rounded to the tape's millimetre; anything else is not part of the body's identity."""
    out: dict[str, float] = {}
    for name, value in measures.items():
        key = "bust" if name == "chest" else name
        if key in GIRTHS and isinstance(value, int | float) and 20.0 <= float(value) <= 250.0:
            out[key] = round(float(value), 1)
    if "waist" not in out or len(out) < 2:
        raise NotEnoughMeasures("a body needs the waist and one other girth")
    return out


def parse_sex(value) -> str:
    """The body's sex; a missing one is the neutral body, never a guess from which girths came."""
    if value is None:
        return "neutral"
    if value not in SEXES:
        raise ValueError(f"sex must be one of {SEXES}")
    return value


@dataclass(frozen=True)
class Look:
    """What the body wears: a hair style id (a wrap's too), its colour (a fabric for a wrap) and the skin tone."""

    hair: str
    hair_colour: str
    skin_tone: str
    hair_picked: bool = False  # the customer chose these; an unchosen one is the baseline character's own
    colour_picked: bool = False
    tone_picked: bool = False


def default_look(sex: str) -> Look:
    return Look({"women": "bob", "men": "low_cut"}.get(sex, "crop"), "black", "medium")


def parse_look(doc: dict, sex: str) -> Look:
    """The look in a request body; a field left out takes the sex's default, an unknown value is refused."""
    from body3d.params import HAIR_COLOURS, SKIN_TONES, WRAP_COLOURS, WRAPS, hair_styles

    base = default_look(sex)
    hair = doc.get("hair", base.hair)
    if hair not in hair_styles():
        raise ValueError("unknown hair style")
    colours = WRAP_COLOURS if hair in WRAPS else tuple(HAIR_COLOURS)
    colour = doc.get("hair_colour", base.hair_colour if hair not in WRAPS else "ivory")
    if colour not in colours:
        colour = "ivory" if hair in WRAPS else "black"  # a colour that does not suit the style falls back to its own default
    tone = doc.get("skin_tone", base.skin_tone)
    if tone not in SKIN_TONES:
        raise ValueError("unknown skin tone")
    return Look(hair, colour, tone, "hair" in doc, "hair_colour" in doc, "skin_tone" in doc)


def mesh_key(sex: str, height_cm: float, girths: dict[str, float], look: Look) -> str:
    """One key for one measurement set, sex and look (and the fit's version): what the .glb is cached under."""
    doc = json.dumps(
        {
            "v": MESH_VERSION,
            "sex": sex,
            "height": round(float(height_cm), 1),
            "girths": sorted(girths.items()),
            "look": [look.hair, look.hair_colour, look.skin_tone, look.hair_picked, look.colour_picked, look.tone_picked],
        },
        separators=(",", ":"),
    )
    return hashlib.sha256(doc.encode()).hexdigest()[:32]


class BodyMesher:
    """Fits an Anny body to a measurement set and exports it; the model loads on first use and results are kept per measurement set."""

    def __init__(self, builder=None) -> None:
        self._builder = builder
        self._lock = threading.Lock()
        self._cache: OrderedDict[str, bytes] = OrderedDict()
        self._shapes: OrderedDict[str, dict[str, float]] = OrderedDict()

    @property
    def builder(self):
        if self._builder is None:
            from anny_fit.body import BodyBuilder

            self._builder = BodyBuilder()
        return self._builder

    def glb(self, sex: str, height_cm: float, girths: dict[str, float], look: Look | None = None) -> tuple[str, bytes]:
        look = look or default_look(sex)
        key = mesh_key(sex, height_cm, girths, look)
        with self._lock:
            if key in self._cache:
                self._cache.move_to_end(key)
                return key, self._cache[key]
            data = self._build(sex, height_cm, girths, look)
            self._cache[key] = data
            while len(self._cache) > CACHE_SIZE:
                self._cache.popitem(last=False)
            return key, data

    def girths_at(self, shape: dict[str, float], height_cm: float) -> dict[str, float]:
        """Bust, waist and hip of the body the .glb carries: Anny's rest body (body3d exports rest_vertices) with its height parameter solved
        to `height_cm` as body3d.body.solve_height_param solves it. A taller body is longer, not wider, so scaling a mid-height body to the
        stature reads girths the exported body does not have."""
        bodies = self.builder.bodies
        return tape_girths(bodies, rest_body(bodies, solve_rest_height(bodies, shape, height_cm)), height_cm)

    def fit_shape(self, sex: str, height_cm: float, girths: dict[str, float]) -> dict[str, float]:
        """The body's phenotype for the measurement set; a new look on the same set reuses it."""
        key = mesh_key(sex, height_cm, girths, Look("", "", ""))
        if key not in self._shapes:
            self._shapes[key] = self._fit_shape(sex, height_cm, girths)
            while len(self._shapes) > CACHE_SIZE:
                self._shapes.popitem(last=False)
        return self._shapes[key]

    def _fit_shape(self, sex: str, height_cm: float, girths: dict[str, float]) -> dict[str, float]:
        from scipy.optimize import least_squares

        builder = self.builder
        base = {
            "gender": GENDER_OF[sex],
            "age": 0.5,
            "muscle": 0.5,
            "weight": 0.6,
            "proportions": 0.5,
            "cupsize": 0.5,
            "firmness": 0.5,
            "african": 1 / 3,
            "asian": 1 / 3,
        }
        free = [k for k in FITTED if sex != "men" or k != "cupsize"]

        def shape_of(x) -> dict[str, float]:
            return builder.phenotype(sex, {**base, **dict(zip(free, (float(v) for v in x), strict=True))})

        start = np.array([base[k] for k in free])
        prior = np.array([PRIOR[k] for k in free])
        names = sorted(girths)

        def residuals(x) -> np.ndarray:
            got = self.girths_at(shape_of(x), height_cm)
            return np.concatenate([[got.get(k, girths[k]) - girths[k] for k in names], prior * (x - start)])

        bounds = ([RANGES[k][0] for k in free], [RANGES[k][1] for k in free])
        best = least_squares(residuals, start, bounds=bounds, diff_step=0.02, max_nfev=MAX_EVALS)
        return shape_of(best.x)

    def params(self, sex: str, height_cm: float, girths: dict[str, float], look: Look | None = None):
        """The BodyParams the .glb is built from: the fitted phenotype on the sex's baseline character, in the look."""
        from body3d.params import PRESETS, WRAPS

        look = look or default_look(sex)
        shape = self.fit_shape(sex, height_cm, girths)
        character = PRESETS["m1" if sex == "men" else "f1"]  # R154: F1's head for women and the neutral body, M1's for men
        wrap = look.hair in WRAPS  # a head wrap or hijab covers the character's own hair
        styled = look.hair_picked and not wrap  # a chosen style is grown by the hair system on the character's head; none chosen keeps the character's own hair
        params = replace(
            character,
            name="customer",
            gender=shape["gender"],
            age=shape["age"],
            weight=shape["weight"],
            cupsize=shape["cupsize"],
            muscle=shape["muscle"],
            proportions=shape["proportions"],
            african=shape["african"],
            asian=shape["asian"],
            caucasian=shape["caucasian"],
            hair=look.hair if (wrap or styled) else None,
            hair_colour=look.hair_colour if (wrap or look.colour_picked or styled) else character.hair_colour,
            skin_tone=look.skin_tone if look.tone_picked else character.skin_tone,
        )
        params.validate()
        return params

    def _build(self, sex: str, height_cm: float, girths: dict[str, float], look: Look) -> bytes:
        from body3d.export import build_glb

        params = self.params(sex, height_cm, girths, look)
        with tempfile.TemporaryDirectory(prefix="body-") as tmp:
            path = Path(tmp) / "body.glb"
            build_glb(params, path, height_cm=height_cm, texture_size=TEXTURE_SIZE)
            return path.read_bytes()


def rest_body(bodies, shape: dict[str, float]):
    """Anny's rest body for a shape (Z up, metres), the vertices body3d exports, with its joints at the rest bone heads."""
    import torch

    from benchmark.synth.anny_body import JOINT_BONES, Body

    with torch.no_grad():
        out = bodies.model(pose_parameters=None, phenotype_kwargs=bodies._shape(shape))
    heads = out["rest_bone_heads"][0].numpy().astype(float)
    joints = {name: heads[bodies.labels.index(bone)] for name, bone in JOINT_BONES.items()}
    return Body(dict(shape), out["rest_vertices"][0].numpy().astype(float), joints)


def solve_rest_height(bodies, shape: dict[str, float], stature_cm: float, tol_cm: float = 0.05) -> dict[str, float]:
    """The shape with its `height` parameter bisected so the rest body is `stature_cm` tall (body3d's convention, not the posed body's)."""
    lo, hi = 0.0, 1.0
    p = dict(shape)
    for _ in range(24):
        p["height"] = (lo + hi) / 2
        v = rest_body(bodies, p).vertices[:, 2]
        h = (v.max() - v.min()) * 100
        if abs(h - stature_cm) <= tol_cm:
            break
        lo, hi = (p["height"], hi) if h < stature_cm else (lo, p["height"])
    return p


def tape_girths(bodies, body, stature_cm: float) -> dict[str, float]:
    """Bust, waist and hip (cm) of an Anny rest body (Z up, metres) read with the tailor tape's own sections, the estimate's convention:
    the fullest trunk girth at 70.5-74.5% of stature, the model's natural waist ring and the fullest seat girth. Scaled to `stature_cm`."""
    tape = bodies.tape(body)
    scale = stature_cm / (tape.stature * 100)
    lo, hi = tape.band(0.705, 0.745)
    around = [tape.trunk_girth(z) for z in np.arange(lo, hi + 1e-9, 0.005)]
    bust = max((g for g in around if g), default=None)
    hip = tape.trunk_girth(tape.hip_height(*tape.band(0.46, 0.58)))
    waist = bodies.waist_ring(body.vertices)[1]
    return {k: v * 100 * scale for k, v in (("bust", bust), ("waist", waist), ("hip", hip)) if v}
