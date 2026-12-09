"""A person's body as a .glb, fitted to their saved measurements on the Anny model (api/common asks for it by measurement set)."""

import hashlib
import json
import threading
from collections import OrderedDict

import numpy as np

from anny_fit.export import glb_bytes, triangles

MESH_VERSION = 1
CACHE_SIZE = 32
FITTED = ("weight", "muscle", "proportions", "cupsize")
RANGES = {"weight": (0.0, 3.0), "muscle": (0.0, 1.0), "proportions": (0.0, 1.0), "cupsize": (0.0, 1.0)}
TORSO = ("bust", "chest")
GIRTHS = ("bust", "waist", "hip")  # bust stands for the chest on a men's template
MAX_EVALS = 30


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


def sex_of(measures: dict[str, float]) -> str:
    return "women" if "bust" in measures else "men"


def mesh_key(sex: str, height_cm: float, girths: dict[str, float]) -> str:
    """One key for one measurement set (and the fit's version): what the .glb is cached under."""
    doc = json.dumps({"v": MESH_VERSION, "sex": sex, "height": round(float(height_cm), 1), "girths": sorted(girths.items())}, separators=(",", ":"))
    return hashlib.sha256(doc.encode()).hexdigest()[:32]


class BodyMesher:
    """Fits an Anny body to a measurement set and exports it; the model loads on first use and results are kept per measurement set."""

    def __init__(self, builder=None) -> None:
        self._builder = builder
        self._lock = threading.Lock()
        self._cache: OrderedDict[str, bytes] = OrderedDict()

    @property
    def builder(self):
        if self._builder is None:
            from anny_fit.body import BodyBuilder

            self._builder = BodyBuilder()
        return self._builder

    def glb(self, sex: str, height_cm: float, girths: dict[str, float]) -> tuple[str, bytes]:
        key = mesh_key(sex, height_cm, girths)
        with self._lock:
            if key in self._cache:
                self._cache.move_to_end(key)
                return key, self._cache[key]
            data = self._build(sex, height_cm, girths)
            self._cache[key] = data
            while len(self._cache) > CACHE_SIZE:
                self._cache.popitem(last=False)
            return key, data

    def _quick_girths(self, shape: dict[str, float], scale_to_cm: float) -> dict[str, float]:
        """Bust, waist and hip of the rest body scaled to the stature, read with the tailor tape's own sections."""
        bodies = self.builder.bodies
        body = bodies.build(shape)
        tape = bodies.tape(body)
        scale = scale_to_cm / (tape.stature * 100)
        lo, hi = tape.band(0.705, 0.745)
        around = [tape.trunk_girth(z) for z in np.arange(lo, hi + 1e-9, 0.005)]
        bust = max((g for g in around if g), default=None)
        hip = tape.trunk_girth(tape.hip_height(*tape.band(0.46, 0.58)))
        waist = bodies.waist_ring(body.vertices)[1]
        return {k: v * 100 * scale for k, v in (("bust", bust), ("waist", waist), ("hip", hip)) if v}

    def fit_shape(self, sex: str, height_cm: float, girths: dict[str, float]) -> dict[str, float]:
        from scipy.optimize import minimize

        builder = self.builder
        base = {
            "gender": 0.95 if sex == "women" else 0.05,
            "age": 0.5,
            "muscle": 0.5,
            "weight": 0.6,
            "proportions": 0.5,
            "cupsize": 0.5,
            "firmness": 0.5,
            "african": 1 / 3,
            "asian": 1 / 3,
        }
        free = [k for k in FITTED if sex == "women" or k != "cupsize"]

        def shape_of(x) -> dict[str, float]:
            return builder.phenotype(sex, {**base, **dict(zip(free, (float(v) for v in x), strict=True))})

        def loss(x) -> float:
            got = self._quick_girths(shape_of(x), height_cm)
            return float(sum((got.get(k, v) - v) ** 2 for k, v in girths.items()))

        start = [base[k] for k in free]
        best = minimize(loss, start, method="Powell", bounds=[RANGES[k] for k in free], options={"maxfev": MAX_EVALS, "xtol": 1e-2, "ftol": 1e-2})
        return shape_of(best.x)

    def _build(self, sex: str, height_cm: float, girths: dict[str, float]) -> bytes:
        from anny_fit.tape import build_shape

        model = self.builder.model
        shape = self.fit_shape(sex, height_cm, girths)
        body = build_shape(model, shape, height_cm / 100.0)
        return glb_bytes(body.down_vertices, triangles(model.faces))
