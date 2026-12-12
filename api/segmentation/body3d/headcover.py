"""What a body wears on its head: grown hair (14 styles) or a hijab or head wrap, built from the head's own geometry.

The Measure body's glb (export.py) and the fitted Try On body (api/tryon) both take their hair from here, so the two look the same.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .body import BodyGeometry
from .garments import Garment, knit_tile
from .hair import Strands, head_frame
from .hair import generate as generate_strands
from .hair import resolve as resolve_style
from .hair_shells import ALPHA_CUTOFF, build_shells, hair_texture
from .headwear import build_headwear
from .params import CLOTHING_COLOURS, HAIR_COLOURS, WRAP_COLOURS, WRAPS

BALD = "bald"

HAIR_MATERIAL = {
    "metallic": 0.0,
    "roughness": 0.6,
    "extensions": {"KHR_materials_specular": {"specularFactor": 0.35}, "KHR_materials_sheen": {"sheenColorFactor": [0.05, 0.04, 0.035], "sheenRoughnessFactor": 0.5}},
}
LINING_EXTENSIONS = {"KHR_materials_specular": {"specularFactor": 0.0}}
WRAP_EXTENSIONS = {"KHR_materials_sheen": {"sheenColorFactor": [0.22, 0.21, 0.2], "sheenRoughnessFactor": 0.6}}


@dataclass
class Hair:
    strands: Strands
    shells: dict[str, np.ndarray]  # positions, normals, uv, colours (8-bit RGBA), indices
    lining: dict[str, np.ndarray]
    atlas: np.ndarray  # (H, W, 4) uint8 strand texture in the hair colour
    colour: tuple[int, int, int]  # sRGB of the hair colour
    alpha_cutoff: float = ALPHA_CUTOFF


@dataclass
class Wrap:
    piece: Garment
    fabric: tuple[np.ndarray, np.ndarray, np.ndarray]  # albedo, normal, occlusion-roughness-metallic tiles


def check(hair: str | None, hair_colour: str) -> None:
    """Raises ValueError for a style or colour the body builds nothing for."""
    from .params import hair_styles

    if hair is not None and hair not in hair_styles():
        raise ValueError(f"unknown hair style {hair!r}")
    colours = WRAP_COLOURS if hair in WRAPS else tuple(HAIR_COLOURS)
    if hair not in (None, BALD) and hair_colour not in colours:
        raise ValueError(f"unknown {'wrap fabric' if hair in WRAPS else 'hair colour'} {hair_colour!r}")


def build_hair(geom: BodyGeometry, style_name: str, hair_colour: str) -> Hair:
    style = resolve_style(style_name)
    strands = generate_strands(geom, style)
    shells, lining = build_shells(strands, style, head_frame(geom))
    return Hair(strands, shells, lining, hair_texture(style.kind, HAIR_COLOURS[hair_colour]), HAIR_COLOURS[hair_colour])


def build_wrap(geom: BodyGeometry, kind: str, fabric_colour: str) -> Wrap:
    return Wrap(build_headwear(geom, kind), knit_tile(colour_srgb=CLOTHING_COLOURS[fabric_colour], seed=11))


def build_head_cover(geom: BodyGeometry, hair: str | None, hair_colour: str) -> Hair | Wrap | None:
    """The hair or head wrap for a style id; None for a bald head or none chosen."""
    check(hair, hair_colour)
    if not hair or hair == BALD:
        return None
    return build_wrap(geom, hair, hair_colour) if hair in WRAPS else build_hair(geom, hair, hair_colour)


def hijab_under_cloth(geom: BodyGeometry) -> np.ndarray:
    """Faces of the ears: they sit under a hijab, which is cut round a smooth head, so they are left out of the body mesh."""
    frame = head_frame(geom)
    centroid = geom.vertices[geom.faces].mean(axis=1)
    return (np.abs(centroid[:, 1] - frame.eye_y) < 0.05) & (np.abs(centroid[:, 0]) > 0.06 * frame.scale) & (centroid[:, 2] < frame.centre[2] + 0.03)
