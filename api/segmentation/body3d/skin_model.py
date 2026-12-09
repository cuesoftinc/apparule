"""Skin colour from melanin and blood.

Diffuse skin reflectance is the dermis (a pale, pink-orange base) seen through the epidermis, which absorbs light in
proportion to its melanin (more in blue and green than in red, so more melanin means darker and warmer), with a little
oxyhaemoglobin tint where the blood is near the surface (cheeks, nose, ears, lips, knuckles). The constants were fitted
to the eight tones the exporter has always offered: dermis colour fixed, melanin per tone and the two absorption ratios free.
"""

from __future__ import annotations

import numpy as np

DERMIS = np.array([0.88, 0.60, 0.48], dtype=np.float32)  # linear reflectance with no melanin and no extra blood
MELANIN_ABSORPTION = np.array([1.0, 1.232, 1.547], dtype=np.float32)  # per unit melanin, red : green : blue
BLOOD_ABSORPTION = np.array([0.12, 0.62, 0.40], dtype=np.float32)  # per unit extra blood, red : green : blue

# Melanin density by named tone: very fair to the deepest tones seen across Nigeria and the wider diaspora.
MELANIN: dict[str, float] = {
    "very_light": 0.062,
    "light": 0.315,
    "light_medium": 0.598,
    "medium": 0.971,
    "medium_deep": 1.367,
    "deep": 1.854,
    "very_deep": 2.364,
    "ebony": 2.903,
}


def albedo_linear(melanin: np.ndarray | float, blood: np.ndarray | float = 0.0) -> np.ndarray:
    """Linear RGB diffuse albedo for melanin (and extra blood) maps of any shape; returns shape (..., 3)."""
    m = np.asarray(melanin, dtype=np.float32)[..., None]
    b = np.asarray(blood, dtype=np.float32)[..., None]
    visible_blood = b * np.exp(-0.3 * m)  # a thick melanin layer hides the blood beneath it
    return DERMIS * np.exp(-m * MELANIN_ABSORPTION) * np.exp(-visible_blood * BLOOD_ABSORPTION)


def _to_srgb8(linear: np.ndarray) -> tuple[int, int, int]:
    c = np.clip(linear, 0.0, 1.0)
    s = np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)
    r, g, b = (int(round(float(x) * 255.0)) for x in s)
    return r, g, b


def tone_srgb(name: str) -> tuple[int, int, int]:
    return _to_srgb8(albedo_linear(MELANIN[name]))
