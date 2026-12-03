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

from .assets import anny_data_dir
from .body import BodyGeometry, split_uv_vertices, vertex_normals
from .noise import Noise3D, smoothstep
from .params import SKIN_TONES, BodyParams
from .uvbake import bake_attributes, dilate, triangle_id_map


def srgb_to_linear(c: np.ndarray) -> np.ndarray:
    c = np.asarray(c, dtype=np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(c: np.ndarray) -> np.ndarray:
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)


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


def make_skin_maps(geom: BodyGeometry, size: int = 2048, rings: dict | None = None) -> SkinMaps:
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

    base_srgb = np.array(SKIN_TONES[params.skin_tone], dtype=np.float32) / 255.0
    base = srgb_to_linear(base_srgb)
    luminance = float(base @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32))
    deep = float(np.clip(1.0 - luminance / 0.45, 0.0, 1.0))

    # Weights for warm and dark regions.
    cheek_l = _gauss(pos, np.array([0.036 * face_scale, eye_c[1] - 0.034 * face_scale, nose[2] - 0.03]), 0.026 * face_scale)
    cheek_r = _gauss(pos, np.array([-0.036 * face_scale, eye_c[1] - 0.034 * face_scale, nose[2] - 0.03]), 0.026 * face_scale)
    nose_w = _gauss(pos, nose + np.array([0.0, 0.0, -0.006]), 0.016 * face_scale)
    forehead = _gauss(pos, np.array([0.0, eye_c[1] + 0.055 * face_scale, nose[2] - 0.008]), 0.035 * face_scale)
    chin = _gauss(pos, np.array([0.0, eye_c[1] - 0.105 * face_scale, nose[2] - 0.01]), 0.03 * face_scale)
    elbows = sum(_gauss(pos, heads[f"lowerarm01.{s}"], 0.045) for s in ("L", "R"))
    knees = sum(_gauss(pos, heads[f"lowerleg01.{s}"], 0.05) for s in ("L", "R"))
    hands = (seg["hand.L"] | seg["hand.R"]).astype(np.float32)
    feet = (seg["foot.L"] | seg["foot.R"]).astype(np.float32)
    hands = ndimage.gaussian_filter(hands, 3.0)
    feet = ndimage.gaussian_filter(feet, 3.0)
    head_region = seg["head"].astype(np.float32)
    head_region = ndimage.gaussian_filter(head_region, 2.0)

    mott = noise.fbm(pos, 5.0, 4)
    mott2 = noise.fbm(pos + 3.3, 18.0, 3)
    hue = noise.fbm(pos + 9.1, 3.0, 2)

    warm = np.array([1.16, 0.80, 0.78], dtype=np.float32) if deep < 0.5 else np.array([1.08, 0.86, 0.84], dtype=np.float32)
    color = np.broadcast_to(base, pos.shape).copy()
    color *= (1.0 + 0.17 * (mott - 0.5))[..., None]
    color *= (1.0 + 0.05 * (mott2 - 0.5))[..., None]
    color *= (1.0 + (hue - 0.5)[..., None] * np.array([0.05, 0.0, -0.05], dtype=np.float32))
    redness = np.clip(0.55 * (cheek_l + cheek_r) + 0.55 * nose_w + 0.25 * forehead + 0.3 * chin + 0.7 * ears + 0.3 * (hands + feet), 0.0, 1.0)
    color = color * (1.0 + redness[..., None] * (warm - 1.0) * (0.55 + 0.25 * (1.0 - deep)))
    darken = np.clip(elbows + knees, 0, 1) * (0.18 + 0.10 * deep)
    color *= (1.0 - darken)[..., None]
    # Lighter palms and soles: the underside of hands and feet faces inward and down.
    underside = np.clip(-nrm[..., 1] * 1.4 - 0.2, 0.0, 1.0) * feet
    palm_tone = srgb_to_linear(np.array([0.78, 0.55, 0.45], dtype=np.float32) if deep > 0.3 else np.array([0.93, 0.72, 0.62], dtype=np.float32))
    color = color * (1 - 0.55 * underside[..., None]) + palm_tone * (0.55 * underside[..., None])
    # Lips, eyelids, nails, mouth interior.
    lip_tone = base * np.array([0.95, 0.52, 0.55], dtype=np.float32) if deep > 0.3 else base * np.array([0.95, 0.60, 0.62], dtype=np.float32)
    lip_tone = lip_tone + 0.012
    lipw = np.clip(lips * 1.25, 0, 1)
    color = color * (1 - lipw[..., None]) + lip_tone * lipw[..., None]
    lidw = np.clip(eyelids * 0.9, 0, 1)
    color *= (1.0 - 0.14 * lidw)[..., None] * np.array([1.0, 0.97, 0.98], dtype=np.float32)
    nail_tone = srgb_to_linear(np.array([0.86, 0.62, 0.58], dtype=np.float32)) * (0.75 + 0.25 * (1 - deep))
    color = color * (1 - 0.6 * nails[..., None]) + nail_tone * (0.6 * nails[..., None])
    mouth = np.clip(inside_mouth, 0, 1) + seg["mouth_cavity"].astype(np.float32)
    mouth = np.clip(ndimage.gaussian_filter(mouth, 1.5), 0, 1)
    color = color * (1 - mouth[..., None]) + srgb_to_linear(np.array([0.50, 0.17, 0.17], dtype=np.float32))[None, None, :] * mouth[..., None]
    cavity_eye = ndimage.gaussian_filter((seg["eye_cavity.L"] | seg["eye_cavity.R"]).astype(np.float32), 1.5)
    color = color * (1 - cavity_eye[..., None]) + srgb_to_linear(np.array([0.45, 0.2, 0.18], dtype=np.float32)) * cavity_eye[..., None]

    # Freckles on fair skin (and a few on medium tones).
    if params.freckles > 0:
        fr = noise.sample(pos + 5.5, 320.0)
        spots = smoothstep(0.72, 0.8, fr) * np.clip(noise.fbm(pos + 1.0, 14.0, 2) * 1.6 - 0.4, 0, 1)
        zone = np.clip(0.9 * (cheek_l + cheek_r) + 0.9 * nose_w + 0.3 * forehead, 0, 1)
        shoulders = np.clip(noise.fbm(pos + 2.0, 6.0, 2) * 1.5 - 0.35, 0, 1) * smoothstep(0.78, 0.9, pos[..., 1] / max(1e-6, geom.vertices[:, 1].max()))
        spot_w = spots * np.clip(zone + 0.5 * shoulders, 0, 1) * params.freckles
        color *= (1.0 - 0.38 * spot_w)[..., None] * np.array([1.0, 0.96, 0.9], dtype=np.float32)

    # Cavity (ambient occlusion) in the ORM map; a hint also darkens the albedo in deep creases.
    occl = np.clip(1.0 - 0.9 * np.clip(cavity * 220.0, 0.0, 1.0), 0.35, 1.0)
    color *= (0.94 + 0.06 * occl)[..., None]

    # Pores and fine relief as a height field (metres), sampled at world positions.
    pores_n = noise.fbm(pos, 520.0, 2, 0.5)
    pores = smoothstep(0.58, 0.72, pores_n)
    fine = noise.fbm(pos + 4.4, 1300.0, 2, 0.5) - 0.5
    lines = noise.fbm(pos * np.array([1.0, 3.0, 1.0], dtype=np.float32) + 8.8, 110.0, 2) - 0.5
    face_boost = np.clip(head_region, 0, 1)
    height = (-0.00005 * pores - 0.000012 * fine + 0.00003 * lines) * (0.7 + 0.5 * face_boost)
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
    rough -= 0.24 * nails
    rough += 0.08 * pores + 0.05 * (mott2 - 0.5)
    rough += 0.04 * (hands + feet)
    rough = np.clip(rough, 0.28, 0.88)
    orm = np.stack([occl, rough, np.zeros_like(rough)], axis=-1)

    fabric = np.zeros(pos.shape[:2], dtype=np.float32)
    if params.base_layer and rings and "hip" in rings and "chest" in rings:
        fabric = _base_layer_mask(pos, geom, rings, params)
        fabric = ndimage.gaussian_filter(fabric, 1.2)
        weave = noise.sample(pos, 900.0) - 0.5
        cloth = srgb_to_linear(np.array([0.60, 0.58, 0.57], dtype=np.float32)) * (1.0 + 0.10 * weave)[..., None] * (0.97 + 0.03 * occl)[..., None]
        color = color * (1 - fabric[..., None]) + cloth * fabric[..., None]
        rough = rough * (1 - fabric) + 0.86 * fabric
        occl = occl * (1 - fabric) + (1.0 - 0.25 * (1.0 - occl)) * fabric
        orm = np.stack([occl, rough, np.zeros_like(rough)], axis=-1)
        normal_img = _flatten_normal_in_fabric(normal_img, fabric)

    albedo = (linear_to_srgb(color) * 255.0 + 0.5).astype(np.uint8)
    orm_img = (np.clip(orm, 0, 1) * 255.0 + 0.5).astype(np.uint8)
    return SkinMaps(albedo=albedo, orm=orm_img, normal=normal_img, coverage=covered)


def _flatten_normal_in_fabric(normal_img: np.ndarray, fabric: np.ndarray) -> np.ndarray:
    flat = np.array([128, 128, 255], dtype=np.float32)
    out = normal_img.astype(np.float32) * (1 - fabric[..., None]) + flat * fabric[..., None]
    return out.astype(np.uint8)


def _base_layer_mask(pos: np.ndarray, geom: BodyGeometry, rings: dict, params: BodyParams) -> np.ndarray:
    """Briefs for everyone and a bandeau top for female bodies, painted by world position so the line follows the real surface."""
    height = float(geom.vertices[:, 1].max())
    hip, chest = rings["hip"], rings["chest"]
    from .rings import _crotch_height

    crotch_y = _crotch_height(geom.vertices, geom.faces[geom.part != 1], height)
    y, x = pos[..., 1], pos[..., 0]
    torso_half = max(abs(chest.loop[:, 0].max()), abs(chest.loop[:, 0].min())) + 0.012
    hip_half = max(abs(hip.loop[:, 0].max()), abs(hip.loop[:, 0].min()))
    edge = 0.0035
    female = params.gender >= 0.5
    leg_drop = 0.045 if female else 0.095
    top = crotch_y + (0.075 if female else 0.09) * height
    z = pos[..., 2]
    centre_z = float(geom.bone_heads["pelvis.L"][2])
    front = smoothstep(-0.01, 0.03, z - centre_z)
    top = top - 0.03 * front * np.exp(-((x / 0.09) ** 2))
    bottom = crotch_y - leg_drop + 0.055 * np.exp(-((x / 0.05) ** 2)) + 0.012 * (1 - np.exp(-((x / 0.05) ** 2))) * 0
    briefs = smoothstep(bottom - edge, bottom + edge, y) * (1 - smoothstep(top - edge, top + edge, y))
    briefs *= 1 - smoothstep(hip_half + 0.06 - 0.02, hip_half + 0.06, np.abs(x)) * (y > crotch_y + 0.0)
    mask = briefs
    if female:
        c_y = float(chest.loop[:, 1].mean())
        lo, hi = c_y - 0.058 * height, c_y + 0.040 * height
        band = smoothstep(lo - edge, lo + edge, y) * (1 - smoothstep(hi - edge, hi + edge, y))
        lo_curve = lo + 0.014 * front * np.exp(-((x / 0.07) ** 2))
        band = smoothstep(lo_curve - edge, lo_curve + edge, y) * (1 - smoothstep(hi - edge, hi + edge, y))
        band *= 1 - smoothstep(torso_half - 0.01, torso_half + 0.004, np.abs(x))
        mask = np.maximum(mask, band)
    return np.clip(mask, 0.0, 1.0).astype(np.float32)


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
