"""Procedural photoreal skin: albedo, occlusion-roughness-metal and tangent-space normal maps.

Everything is built from the body's own geometry (a position map baked into UV space), so the
tone variation (redder cheeks, nose, ears, knees and elbows, darker joints, lighter palms and
soles), the pores and the oil shine follow the real surface and have the same physical size
on every part of the body. Region masks for the lips, ears, eyelids and nails come from the
CC0 MPFB2 textures that ship with Anny.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np
import yaml
from PIL import Image
from scipy import ndimage

from . import hair as hair_mod
from .assets import anny_data_dir
from .body import BodyGeometry, split_uv_vertices, vertex_normals
from .noise import Noise3D, smoothstep, worley
from .params import BodyParams, hair_rgb
from .skin_model import MELANIN, albedo_linear
from .uvbake import bake_attributes, dilate, triangle_id_map


def srgb_to_linear(c: np.ndarray) -> np.ndarray:
    c = np.asarray(c, dtype=np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(c: np.ndarray) -> np.ndarray:
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)


LUMA = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
SPECKLE_FLOOR = 0.6  # no skin texel is darker, in linear luminance, than this share of the skin round it
SPECKLE_WINDOW = 0.005  # the "round it": a median window this share of the texture's width (20 texels of a 4096 head atlas)


def speckle_ratio(albedo: np.ndarray, window: float = SPECKLE_WINDOW) -> np.ndarray:
    """Per texel of an sRGB uint8 image, its linear luminance over the median luminance of the texels round it."""
    lum = srgb_to_linear(albedo.astype(np.float32) / 255.0) @ LUMA
    return lum / np.maximum(_local_median(lum, window), 1e-5)


def _local_median(lum: np.ndarray, window: float) -> np.ndarray:
    h, w = lum.shape
    step = max(1, int(round(w * window / 5)))  # the median runs on a smaller image, five texels across the window, then is upsampled
    small = np.asarray(Image.fromarray(lum).resize((max(1, w // step), max(1, h // step)), Image.BOX))
    med = ndimage.median_filter(small, size=5, mode="nearest")
    return np.asarray(Image.fromarray(med).resize((w, h), Image.BILINEAR))


def lift_dark_occlusion(orm: np.ndarray, floor: float = 0.85, window: float = SPECKLE_WINDOW) -> np.ndarray:
    """An occlusion-roughness-metal uint8 image with no occlusion texel under `floor` times the occlusion round it: a crease or an ear's
    concha is wider than the window and keeps its shade, a dot baked from one noisy vertex does not."""
    occ = orm[..., 0].astype(np.float32) / 255.0
    out = orm.copy()
    out[..., 0] = (np.maximum(occ, floor * _local_median(occ, window)) * 255.0 + 0.5).astype(np.uint8)
    return out


def lift_dark_speckles(albedo: np.ndarray, keep: np.ndarray | None = None, floor: float = SPECKLE_FLOOR, window: float = SPECKLE_WINDOW) -> np.ndarray:
    """An sRGB uint8 skin albedo with every texel lifted to at least `floor` times the median luminance round it, its hue kept.

    A photo-projected head (characters/*/head_albedo) carries isolated near-black texels where single stubble hairs, pores and sensor noise were
    sharpened by the bake's detail boost; at the viewers' size they read as dark speckles on the nose, upper lip, jaw and beside the ears. A
    shadow wider than the window (brows, stubble as a whole, nostrils, creases) moves the median with it and stays. `keep` (bool, same size)
    marks texels left alone, such as hair."""
    lin = srgb_to_linear(albedo.astype(np.float32) / 255.0)
    lum = lin @ LUMA
    gain = np.maximum(floor * _local_median(lum, window) / np.maximum(lum, 1e-5), 1.0)
    if keep is not None:
        gain = np.where(keep, 1.0, gain)
    out = linear_to_srgb(np.clip(lin * gain[..., None], 0.0, 1.0))
    return (out * 255.0 + 0.5).astype(np.uint8)


@dataclass
class SkinMaps:
    albedo: np.ndarray  # (S, S, 3) uint8 sRGB
    orm: np.ndarray  # (S, S, 3) uint8: R occlusion, G roughness, B metallic
    normal: np.ndarray  # (S, S, 3) uint8 tangent-space
    coverage: np.ndarray  # (S, S) bool


def _load_mask(name: str, size: int) -> np.ndarray:
    path = anny_data_dir() / "mpfb2" / "textures" / name
    image = Image.open(path).convert("L").resize((size, size), Image.BILINEAR)
    return np.asarray(image, dtype=np.float32) / 255.0


def _load_segmentation(size: int) -> dict[str, np.ndarray]:
    seg_dir = anny_data_dir() / "segmentation"
    colors = yaml.safe_load((seg_dir / "body_parts_segmentation.yaml").read_text())["colors"]
    image = Image.open(seg_dir / "body_parts_segmentation.png").convert("RGB").resize((size, size), Image.NEAREST)
    arr = np.asarray(image)
    return {name: np.all(arr == np.array(rgb, dtype=np.uint8), axis=-1) for name, rgb in colors.items() if name != "body"}


def _gauss(points: np.ndarray, centre: np.ndarray, sigma: float) -> np.ndarray:
    d2 = np.sum((points - centre) ** 2, axis=-1)
    return np.exp(-d2 / (2 * sigma * sigma)).astype(np.float32)


def _landmarks(geom: BodyGeometry) -> dict[str, np.ndarray]:
    v = geom.vertices
    eye_ids = np.unique(geom.faces[geom.part == 1])
    eye_centre = v[eye_ids].mean(axis=0)
    head_mask = (np.abs(v[:, 0]) < 0.02) & (v[:, 1] > eye_centre[1] - 0.07) & (v[:, 1] < eye_centre[1] - 0.005) & (v[:, 2] > eye_centre[2])
    nose_candidates = np.nonzero(head_mask)[0]
    nose = v[nose_candidates[np.argmax(v[nose_candidates, 2])]]
    return {"eye_centre": eye_centre, "nose": nose}


def make_skin_maps(geom: BodyGeometry, size: int = 2048, ao: np.ndarray | None = None) -> SkinMaps:
    params: BodyParams = geom.params
    body_faces = geom.part == 0
    normals_full = vertex_normals(geom.vertices, geom.faces[body_faces])
    cavity_v = _cavity(geom.vertices, geom.faces[body_faces], normals_full)
    sp = split_uv_vertices(
        geom.vertices,
        geom.faces[body_faces],
        geom.face_uv_index[body_faces],
        geom.uv,
        {"normal": normals_full, "cavity": cavity_v[:, None]},
    )
    ids = triangle_id_map(sp["uv"], sp["faces"], size)
    attrs = np.concatenate([sp["positions"], sp["normal"], sp["cavity"]], axis=1)
    baked, covered = bake_attributes(sp["uv"], sp["faces"], attrs, size, ids)
    baked = dilate(baked, covered)
    pos = baked[..., 0:3]
    nrm = baked[..., 3:6]
    nrm /= np.maximum(np.linalg.norm(nrm, axis=-1, keepdims=True), 1e-9)
    cavity = baked[..., 6]

    rng_seed = 1000 + 17 * params.skin_variation
    noise = Noise3D(rng_seed)
    seg = _load_segmentation(size)
    lips = _load_mask("mpfb_lips.jpg", size)
    ears = _load_mask("mpfb_ears.jpg", size)
    eyelids = _load_mask("mpfb_eyelids.jpg", size)
    nails = np.clip(_load_mask("mpfb_fingernails.jpg", size) + _load_mask("mpfb_toenails.jpg", size), 0, 1)
    nails = ndimage.gaussian_filter(nails, 1.0)
    inside_mouth = _load_mask("mpfb_inside-mouth.jpg", size)

    marks = _landmarks(geom)
    heads = geom.bone_heads
    eye_c, nose = marks["eye_centre"], marks["nose"]
    face_scale = max(0.8, (geom.vertices[:, 1].max() - eye_c[1]) / 0.12)

    m0 = MELANIN[params.skin_tone]
    deep = float(np.clip(m0 / 2.4, 0.0, 1.0))
    hair_linear = srgb_to_linear(np.array(hair_rgb(params.hair_colour), dtype=np.float32) / 255.0)

    # Where things sit: weights in [0, 1] from landmarks, bones and the Anny segmentation.
    cheek_l = _gauss(pos, np.array([0.036 * face_scale, eye_c[1] - 0.034 * face_scale, nose[2] - 0.03]), 0.026 * face_scale)
    cheek_r = _gauss(pos, np.array([-0.036 * face_scale, eye_c[1] - 0.034 * face_scale, nose[2] - 0.03]), 0.026 * face_scale)
    nose_w = _gauss(pos, nose + np.array([0.0, 0.0, -0.006]), 0.016 * face_scale)
    forehead = _gauss(pos, np.array([0.0, eye_c[1] + 0.055 * face_scale, nose[2] - 0.008]), 0.035 * face_scale)
    chin = _gauss(pos, np.array([0.0, eye_c[1] - 0.105 * face_scale, nose[2] - 0.01]), 0.03 * face_scale)
    under_eye = sum(_gauss(pos, np.array([s * 0.032 * face_scale, eye_c[1] - 0.020 * face_scale, nose[2] - 0.045]), 0.013 * face_scale) for s in (1.0, -1.0))
    elbows = sum(_gauss(pos, heads[f"lowerarm01.{s}"], 0.045) for s in ("L", "R"))
    knees = sum(_gauss(pos, heads[f"lowerleg01.{s}"], 0.05) for s in ("L", "R"))
    knuckles = sum(_gauss(pos, heads[f"finger{f}-2.{s}"], 0.0085) for f in range(1, 6) for s in ("L", "R"))
    knuckles += sum(_gauss(pos, heads[f"toe{f}-2.{s}"], 0.0075) for f in range(2, 6) for s in ("L", "R"))
    hands = (seg["hand.L"] | seg["hand.R"]).astype(np.float32)
    feet = (seg["foot.L"] | seg["foot.R"]).astype(np.float32)
    hands = ndimage.gaussian_filter(hands, 3.0)
    feet = ndimage.gaussian_filter(feet, 3.0)
    head_region = seg["head"].astype(np.float32)
    head_region = ndimage.gaussian_filter(head_region, 2.0)

    # the neck is calm skin: the creases and the fine horizontal lines that suit a joint would read as folds under the jaw
    n_lo, n_hi = heads["neck01"][1] - 0.02, heads["head"][1] - 0.04
    neck_zone = np.clip((pos[..., 1] - n_lo) / 0.02, 0, 1) * np.clip((n_hi - pos[..., 1]) / 0.02, 0, 1)
    mott = noise.fbm(pos, 5.0, 4)
    mott2 = noise.fbm(pos + 3.3, 18.0, 3)
    hue = noise.fbm(pos + 9.1, 3.0, 2)
    lipw = np.clip(lips * 1.25, 0, 1)
    lidw = np.clip(eyelids * 0.9, 0, 1)
    crease = ndimage.gaussian_filter(np.clip(cavity * 220.0, 0.0, 1.0), 2.5)  # mesh curvature is noisy: smoothed, it shades joints without smudging
    underside = np.clip(-nrm[..., 1] * 1.4 - 0.2, 0.0, 1.0) * (feet + 0.8 * hands)

    # Melanin: the chosen tone with blotchy tonal variation, darker joints, creases and under-eyes, lighter palms, soles, lips and nails.
    melanin = np.full(pos.shape[:2], m0, dtype=np.float32)
    melanin *= 1.0 + (0.26 - 0.10 * deep) * (mott - 0.5) + 0.06 * (mott2 - 0.5)
    melanin *= 1.0 + 0.30 * np.clip(elbows + knees, 0, 1) + 0.28 * np.clip(knuckles, 0, 1) + 0.10 * np.clip(under_eye, 0, 1)
    melanin *= 1.0 + 0.16 * crease * (1.0 - 0.9 * neck_zone)
    melanin *= 1.0 + 0.10 * (hands + feet) * (1.0 - underside)
    melanin *= 1.0 - 0.62 * underside
    melanin *= 1.0 - (0.45 - 0.57 * deep) * lipw
    melanin *= 1.0 + 0.10 * lidw
    melanin *= 1.0 - 0.65 * nails
    if params.freckles > 0:
        fr = noise.sample(pos + 5.5, 320.0)
        spots = smoothstep(0.72, 0.8, fr) * np.clip(noise.fbm(pos + 1.0, 14.0, 2) * 1.6 - 0.4, 0, 1)
        zone = np.clip(0.9 * (cheek_l + cheek_r) + 0.9 * nose_w + 0.3 * forehead, 0, 1)
        shoulders = np.clip(noise.fbm(pos + 2.0, 6.0, 2) * 1.5 - 0.35, 0, 1) * smoothstep(0.78, 0.9, pos[..., 1] / max(1e-6, geom.vertices[:, 1].max()))
        spot_w = spots * np.clip(zone + 0.5 * shoulders, 0, 1) * params.freckles
        melanin += 0.55 * spot_w
    # Blood near the surface: cheeks, nose, ears, chin, hands, knuckles, knees and elbows, lips and nail beds.
    blood = 0.34 * (cheek_l + cheek_r) + 0.38 * nose_w + 0.10 * forehead + 0.14 * chin + 0.55 * ears
    blood += 0.16 * (hands + feet) + 0.28 * np.clip(knuckles, 0, 1) + 0.14 * np.clip(elbows + knees, 0, 1)
    blood += 0.95 * lipw + 0.25 * lidw + 0.75 * nails + 0.45 * underside
    blood *= 1.0 + 0.45 * (hue - 0.5)
    color = albedo_linear(melanin, blood).astype(np.float32)
    mouth = np.clip(inside_mouth, 0, 1) + seg["mouth_cavity"].astype(np.float32)
    mouth = np.clip(ndimage.gaussian_filter(mouth, 1.5), 0, 1)
    color = color * (1 - mouth[..., None]) + srgb_to_linear(np.array([0.50, 0.17, 0.17], dtype=np.float32))[None, None, :] * mouth[..., None]
    cavity_eye = ndimage.gaussian_filter((seg["eye_cavity.L"] | seg["eye_cavity.R"]).astype(np.float32), 1.5)
    color = color * (1 - 0.3 * cavity_eye[..., None])  # the eye socket is the skin round it, a little darker
    # Short hair shows through as a darker scalp.
    scalp = hair_mod.scalp_weight(hair_mod.head_frame(geom), pos, soft=0.018) * hair_mod.scalp_show(params.hair)
    color = color * (1 - scalp[..., None]) + (0.55 * hair_linear + 0.01) * scalp[..., None]

    # Cavity (ambient occlusion) in the ORM map; a hint also darkens the albedo in deep creases.
    # from the smoothed crease, as the albedo's: raw per-vertex cavity is noisy on a sculpted, refined head and baked into dark occlusion dots
    # (ear rims, nostrils, jaw) that the character heads carry
    occl = np.clip(1.0 - 0.9 * crease * (1.0 - 0.8 * neck_zone), 0.35, 1.0)
    if ao is not None:
        occl = np.clip(occl * 0.35 + ao * 0.65, 0.2, 1.0)
    color *= (0.96 + 0.04 * occl)[..., None]

    # Pores and fine relief as a height field (metres), sampled at world positions.
    f1, cell_rnd = worley(pos, 0.0013, seed=rng_seed)
    density = np.clip(0.30 + 0.55 * np.clip(head_region, 0, 1) + 0.5 * (cheek_l + cheek_r + nose_w + 0.6 * forehead + 0.5 * chin) - 0.15 * (hands + feet), 0.15, 1.0)
    pit = (1.0 - smoothstep(0.10, 0.34, f1)) * (cell_rnd < density) * (0.55 + 0.45 * cell_rnd)
    pores = pit.astype(np.float32)
    fine = noise.fbm(pos + 4.4, 1300.0, 2, 0.5) - 0.5
    lines = noise.fbm(pos * np.array([1.0, 3.0, 1.0], dtype=np.float32) + 8.8, 110.0, 2) - 0.5
    face_boost = np.clip(head_region, 0, 1)
    height = (-0.00007 * pores - 0.000012 * fine + 0.00003 * lines * (1.0 - 0.85 * neck_zone)) * (0.7 + 0.5 * face_boost)
    height = ndimage.gaussian_filter(height, 0.6)
    gy, gx = np.gradient(height)
    step_x = np.linalg.norm(np.roll(pos, -1, axis=1) - pos, axis=-1)
    step_y = np.linalg.norm(np.roll(pos, -1, axis=0) - pos, axis=-1)
    step_x = np.clip(np.where(step_x > 0.01, np.median(step_x), step_x), 1e-5, None)
    step_y = np.clip(np.where(step_y > 0.01, np.median(step_y), step_y), 1e-5, None)
    nx = -gx / step_x
    ny = gy / step_y  # glTF normal maps use +Y up in the image, i.e. towards smaller row indices
    nz = np.ones_like(nx)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    normal = np.stack([nx * inv, ny * inv, nz * inv], axis=-1)
    normal_img = ((normal * 0.5 + 0.5) * 255.0).astype(np.uint8)

    # Roughness: sebum makes the T-zone and nose shinier; lips and nails are smoother; pores are rougher.
    rough = np.full(pos.shape[:2], 0.64 - 0.05 * deep, dtype=np.float32)
    rough -= 0.08 * (nose_w + 0.7 * forehead + 0.5 * chin)
    rough -= 0.10 * lipw
    rough -= 0.12 * nails
    rough += 0.08 * pores + 0.05 * (mott2 - 0.5)
    rough += 0.04 * (hands + feet)
    rough = np.clip(rough, 0.28, 0.88)
    orm = np.stack([occl, rough, np.zeros_like(rough)], axis=-1)

    albedo = (linear_to_srgb(color) * 255.0 + 0.5).astype(np.uint8)
    orm_img = (np.clip(orm, 0, 1) * 255.0 + 0.5).astype(np.uint8)
    return SkinMaps(albedo=albedo, orm=orm_img, normal=normal_img, coverage=covered)


def _cavity(vertices: np.ndarray, faces: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """Positive in creases: how far the neighbour average sits behind the vertex along its normal."""
    n = len(vertices)
    acc = np.zeros_like(vertices)
    count = np.zeros(n)
    for a, b in ((0, 1), (1, 2), (2, 0)):
        np.add.at(acc, faces[:, a], vertices[faces[:, b]])
        np.add.at(count, faces[:, a], 1)
        np.add.at(acc, faces[:, b], vertices[faces[:, a]])
        np.add.at(count, faces[:, b], 1)
    mean = acc / np.maximum(count, 1)[:, None]
    return np.sum((mean - vertices) * normals, axis=1)
