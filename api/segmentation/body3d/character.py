"""The two baseline characters (R154, R155): a sculpted, photo-textured head fitted from reference photos, placed on any measurement-driven body.

A character is a folder under `characters/` made by `tools/character_fit.py` and `tools/character_bake.py`:
    fit.npz        the head's refined vertices as positions in the head frame (origin between the eyes, unit = eyes to crown) and the weight that blends
    them over the body's own head
    head_*.jpg/png the head's albedo (photo projected), occlusion-roughness-metal and normal maps over one square window of the body's UV chart
    meta.json      the UV window, the skin gain that matches the body's skin to the photo's, eye and hair settings
Only the head belongs to the character: the body's shape still comes from the measurements, and the head is scaled by the body's own head frame.
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.spatial import cKDTree

from .body import EYE_RANGE, BodyGeometry
from .refine import refine_head

CHARACTERS_DIR = Path(__file__).parent / "characters"
IDS = ("F1", "M1")
EYE_SETBACK = 0.0012  # metres: the eyeballs sit this much deeper than the eyelids' average, so the lids cover the top of the iris like a relaxed eye


@dataclass
class Character:
    id: str
    target_local: np.ndarray
    blend: np.ndarray
    skin_gain: np.ndarray
    meta: dict
    albedo: np.ndarray
    orm: np.ndarray
    normal: np.ndarray
    hair: dict | None = None


@lru_cache(maxsize=4)
def load(character_id: str, directory: str | None = None) -> Character:
    if character_id not in IDS:
        raise ValueError(f"unknown character {character_id!r}; choose from {list(IDS)}")
    root = Path(directory) if directory else CHARACTERS_DIR / character_id
    meta = json.loads((root / "meta.json").read_text())
    fit = np.load(root / "fit.npz")
    hair = None
    if (root / "hair_hull.npz").exists():
        hull = np.load(root / "hair_hull.npz")
        hair = {
            **meta["hair"],
            "centre_local": hull["centre_local"],
            "hull": hull["hull"].astype(np.float64),
            "skull": hull["skull"].astype(np.float64),
            "coverage": np.asarray(Image.open(root / "hair_coverage.png").convert("L")),
        }
    return Character(
        id=character_id,
        target_local=fit["target_local"],
        blend=fit["blend"],
        skin_gain=np.array(meta["skin_gain"], dtype=np.float32),
        meta=meta,
        albedo=np.asarray(Image.open(root / "head_albedo.jpg").convert("RGB")),
        orm=np.asarray(Image.open(root / "head_orm.jpg").convert("RGB")),
        normal=np.asarray(Image.open(root / "head_normal.jpg").convert("RGB")),
        hair=hair,
    )


def head_frame(geom: BodyGeometry) -> tuple[np.ndarray, float]:
    """Origin (between the eyes) and unit length (eyes to crown) of a body's head."""
    origin = geom.vertices[np.unique(geom.faces[geom.part == 1])].mean(axis=0)
    return origin, float(geom.vertices[:, 1].max() - origin[1])


def sculpt(geom: BodyGeometry, ch: Character) -> BodyGeometry:
    """Refine the body's head and move it onto the character's face. Eye, brow and lash proxies follow through `full_vertices_native`."""
    refined = refine_head(geom)
    if len(refined.vertices) != len(ch.target_local):
        raise ValueError("the character was fitted to a different head topology")
    origin, unit = head_frame(refined)
    target = origin + unit * ch.target_local.astype(np.float64)
    disp = ch.blend[:, None].astype(np.float64) * (target - refined.vertices)
    moving = np.nonzero(ch.blend > 1e-3)[0]
    tree = cKDTree(refined.vertices[moving])
    full = refined.full_vertices_native / 10.0
    dist, idx = tree.query(full, k=4)
    w = 1.0 / np.maximum(dist, 1e-4) ** 2
    w /= w.sum(axis=1, keepdims=True)
    near = dist[:, 0] < 0.02
    field = np.einsum("ij,ijk->ik", w, disp[moving][idx]) * near[:, None]
    # each eyeball moves rigidly with the eyelids around it, so it keeps its seat in the socket
    skin_ids = np.unique(refined.faces[refined.part == 0])
    skin_pts = refined.vertices[skin_ids]
    for side in (1.0, -1.0):
        idx = np.arange(EYE_RANGE[0], EYE_RANGE[1] + 1)
        eye = refined.full_vertices_native[idx] / 10.0
        sel = idx[eye[:, 0] * side > 0]
        centre = (refined.full_vertices_native[sel] / 10.0).mean(axis=0)
        near = np.linalg.norm(skin_pts - centre, axis=1) < 0.022
        shift = np.median(disp[skin_ids[near]], axis=0) if near.any() else np.zeros(3)
        field[sel] = shift + np.array([0.0, 0.0, -EYE_SETBACK])
    refined.vertices = refined.vertices + disp
    refined.full_vertices_native = refined.full_vertices_native + field * 10.0
    refined.character = ch.id
    return refined


def match_skin(albedo: np.ndarray, ch: Character) -> np.ndarray:
    """The body's procedural albedo (uint8 sRGB) scaled in linear light by the gain that makes it the photo's skin tone, so head and body meet without a step."""
    from scipy import ndimage

    from .textures import _load_segmentation, linear_to_srgb, srgb_to_linear

    size = albedo.shape[0]
    seg = _load_segmentation(size)
    inside = np.zeros((size, size), dtype=bool)
    for label in ("mouth_cavity", "eye_cavity.L", "eye_cavity.R", "tongue", "eye_back.L", "eye_back.R", "eye_front.L", "eye_front.R"):
        inside |= seg[label]
    keep = ndimage.gaussian_filter(inside.astype(np.float32), 1.5)[..., None]
    lin = srgb_to_linear(albedo.astype(np.float32) / 255.0)
    out = lin * (1.0 - keep) * ch.skin_gain + lin * keep * ch.skin_gain**0.6  # mouth cavities follow the skin's tone, more gently
    # the sockets round the eyes take the surrounding skin's own tone, darker, so no pink rim shows at the lids
    eyes = np.zeros((size, size), dtype=bool)
    for label in ("eye_cavity.L", "eye_cavity.R", "eye_back.L", "eye_back.R", "eye_front.L", "eye_front.R"):
        eyes |= seg[label]
    skin_mean = out[~inside & (lin.sum(axis=2) > 0.02)].mean(axis=0)
    soft = ndimage.gaussian_filter(eyes.astype(np.float32), 1.5)[..., None]
    out = out * (1.0 - soft) + skin_mean * 0.55 * soft
    return (linear_to_srgb(out) * 255.0 + 0.5).astype(np.uint8)
