"""The shopper's hair (or head wrap) on the fitted Try On body.

The hair is the 3D body's own (api/segmentation, package `body3d`: `headcover` builds the 14 styles, the hijab and the head wrap from the head's geometry), so the
fitted body wears what the Measure body wears. Here the Anny body of the fit is put into the geometry body3d reads, and the result is written into the fit's glb.
"""

from __future__ import annotations

import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image

from .export import _Builder

NAME = re.compile(r"^[a-z_]{1,24}$")


def _body3d():
    """The `body3d` package: beside this one in the image (`/app/body3d`), else api/segmentation or $TRYON_BODY3D."""
    try:
        import body3d  # noqa: F401
    except ImportError:
        sys.path.insert(0, os.environ.get("TRYON_BODY3D") or str(Path(__file__).resolve().parents[2] / "segmentation"))


def read_look(raw: object) -> tuple[str, str] | None:
    """(hair style id, hair or wrap colour) of a request's look, or None when it names none; a malformed one is an error."""
    if not raw:
        return None
    if not isinstance(raw, dict) or not all(isinstance(raw.get(k), str) and NAME.match(raw[k]) for k in ("hair", "hair_colour")):
        raise ValueError("look needs a hair style and a hair colour")
    return raw["hair"], raw["hair_colour"]


def read_skin(raw: object) -> list[float] | None:
    """The look's skin tone as a linear colour (glTF baseColorFactor) from the Measure body's palette, body3d.params.SKIN_TONES.

    None when the look names no tone; an unknown tone is an error."""
    if not isinstance(raw, dict) or raw.get("skin_tone") is None:
        return None
    _body3d()
    from body3d.params import SKIN_TONES

    from .post3d import srgb_to_linear

    tone = raw["skin_tone"]
    if not isinstance(tone, str) or tone not in SKIN_TONES:
        raise ValueError("look names an unknown skin tone")
    return srgb_to_linear([c / 255.0 for c in SKIN_TONES[tone]])


def geometry(body_v: np.ndarray, body_f: np.ndarray, neck_cm: np.ndarray | None):
    """The Anny body of the fit (cm, y up, +z front) as the BodyGeometry body3d grows hair on; the floor goes to y = 0 as `post3d.write_glb` puts it."""
    _body3d()
    from body3d.body import BodyGeometry, face_parts
    from body3d.params import BodyParams

    v = (body_v - np.array([0.0, body_v[:, 1].min(), 0.0])) / 100.0
    part = face_parts(body_f)
    if neck_cm is None:
        eyes = v[np.unique(body_f[part == 1])]
        neck = np.array([0.0, float(eyes[:, 1].mean() - 0.17), 0.0])  # no bone given: the neck joint sits about 17 cm under the eye line
    else:
        neck = np.asarray(neck_cm, float) / 100.0
    empty = np.zeros((0, 3))
    return BodyGeometry(
        params=BodyParams(),
        vertices=v,
        faces=body_f,
        face_uv_index=np.zeros((0, 3), np.int64),
        uv=np.zeros((0, 2)),
        base_index=np.zeros(0, np.int64),
        part=part,
        full_vertices_native=empty,
        bone_heads={"neck01": neck},
        height_cm=float(v[:, 1].max() * 100.0),
        anthropometry={},
        floor_shift=0.0,
    )


@dataclass
class Worn:
    cover: object  # body3d.headcover.Hair or Wrap
    body_faces: np.ndarray  # the body's faces, less the ears a hijab covers


def wear(body_v: np.ndarray, body_f: np.ndarray, neck_cm: np.ndarray | None, look: tuple[str, str] | None) -> Worn | None:
    """The hair of `look` grown on this body; None for no look or a bald head."""
    if look is None:
        return None
    _body3d()
    from body3d.headcover import build_head_cover, hijab_under_cloth

    geom = geometry(body_v, body_f, neck_cm)
    cover = build_head_cover(geom, *look)
    if cover is None:
        return None
    faces = body_f[~hijab_under_cloth(geom)] if look[0] == "hijab" else body_f
    return Worn(cover, faces)


def _material(b: _Builder, name: str, texture: int | None, factor: list[float] | None, roughness: float, *, extensions: dict, mask: float | None, double_sided: bool) -> int:
    from pygltflib import Material, PbrMetallicRoughness, TextureInfo

    pbr = PbrMetallicRoughness(metallicFactor=0.0, roughnessFactor=roughness)
    if texture is not None:
        pbr.baseColorTexture = TextureInfo(index=texture)
    if factor is not None:
        pbr.baseColorFactor = factor
    material = Material(name=name, pbrMetallicRoughness=pbr, doubleSided=double_sided, extensions=extensions)
    if mask is not None:
        material.alphaMode, material.alphaCutoff = "MASK", mask
    b.g.materials.append(material)
    for ext in extensions:
        if ext not in b.g.extensionsUsed:
            b.g.extensionsUsed.append(ext)
    return len(b.g.materials) - 1


def add_cover(b: _Builder, cover) -> None:
    """The hair shells and their lining, or the head wrap, as meshes named `hair`, `hair_lining` and `headwear` (the names the viewers tune)."""
    _body3d()
    from body3d.headcover import HAIR_MATERIAL, LINING_EXTENSIONS, WRAP_EXTENSIONS, Hair

    from .post3d import srgb_to_linear

    if isinstance(cover, Hair):
        tex = b.image(Image.fromarray(cover.atlas, "RGBA"), "PNG")
        hair = _material(b, "hair", tex, None, HAIR_MATERIAL["roughness"], extensions=HAIR_MATERIAL["extensions"], mask=cover.alpha_cutoff, double_sided=False)
        linear = srgb_to_linear([c / 255.0 for c in cover.colour])
        lining = _material(b, "hair_lining", None, [*linear, 1.0], 1.0, extensions=LINING_EXTENSIONS, mask=cover.alpha_cutoff, double_sided=False)
        for name, part, material in (("hair", cover.shells, hair), ("hair_lining", cover.lining, lining)):
            b.mesh(name, part["positions"], part["normals"], part["uv"], part["indices"], material, colours=part["colours"])
        return
    from pygltflib import NormalMaterialTexture, OcclusionTextureInfo, TextureInfo

    albedo, normal, orm = (b.image(Image.fromarray(a), "PNG") for a in cover.fabric)
    material = _material(b, "headwear", albedo, None, 1.0, extensions=WRAP_EXTENSIONS, mask=None, double_sided=True)
    m = b.g.materials[material]
    m.pbrMetallicRoughness.metallicRoughnessTexture = TextureInfo(index=orm)
    m.normalTexture, m.occlusionTexture = NormalMaterialTexture(index=normal, scale=0.8), OcclusionTextureInfo(index=orm, strength=1.0)
    piece = cover.piece
    uv = piece.uv.copy()
    uv[:, 1] = 1.0 - uv[:, 1]
    hem = piece.hem if piece.hem is not None else np.ones(len(piece.positions))
    colours = (np.concatenate([np.repeat(hem[:, None], 3, axis=1), np.ones((len(hem), 1))], axis=1) * 255.0).round().astype(np.uint8)
    b.mesh("headwear", piece.positions, piece.normals, uv, piece.faces, material, colours=colours)
