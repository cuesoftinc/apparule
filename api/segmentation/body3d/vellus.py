"""Vellus fuzz and body hair as strands for the Cycles renders: the fine pale hair that catches rim light on real skin.

Roots are scattered over the body surface by area; every strand leans along the surface in the direction the hair grows
(down the trunk, towards the hands and feet on the limbs), tilted out of the surface. Two sets: `fuzz` (1.5 to 3.5 mm,
almost everywhere, thinner on the palms and absent on the lips) and `body` (longer, darker hair on a man's legs, forearms,
chest and abdomen, a little on a woman's shins and forearms).
"""

from __future__ import annotations

import numpy as np
from PIL import Image

from .assets import anny_data_dir
from .body import BodyGeometry, vertex_normals
from .params import BodyParams

FUZZ_COUNT = 260000
BODY_COUNT = 70000
FUZZ_RADIUS = 0.000011
BODY_RADIUS = 0.00002


def _mask(name: str, size: int = 1024) -> np.ndarray:
    path = anny_data_dir() / "mpfb2" / "textures" / name
    return np.asarray(Image.open(path).convert("L").resize((size, size), Image.BILINEAR), dtype=np.float32) / 255.0


def _sample_uv(mask: np.ndarray, uv: np.ndarray) -> np.ndarray:
    h, w = mask.shape
    x = np.clip((uv[:, 0] * w).astype(int), 0, w - 1)
    y = np.clip(((1.0 - uv[:, 1]) * h).astype(int), 0, h - 1)
    return mask[y, x]


def _segment_distance(p: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    ab = b - a
    t = np.clip(np.einsum("ij,j->i", p - a, ab) / max(float(ab @ ab), 1e-12), 0.0, 1.0)
    return np.linalg.norm(p - (a + t[:, None] * ab), axis=1)


def _unit(a: np.ndarray) -> np.ndarray:
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)


def build_vellus(geom: BodyGeometry, params: BodyParams, seed: int = 11) -> dict[str, np.ndarray]:
    rng = np.random.default_rng(seed)
    keep = geom.part == 0
    faces = geom.faces[keep]
    face_uv = geom.face_uv_index[keep]
    v = geom.vertices
    normals = vertex_normals(v, faces)
    tri = v[faces]
    area = 0.5 * np.linalg.norm(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), axis=1)
    male = params.gender < 0.5
    total = FUZZ_COUNT + BODY_COUNT
    pick = rng.choice(len(faces), size=total, p=area / area.sum())
    r1, r2 = rng.random(total), rng.random(total)
    flip = r1 + r2 > 1.0
    r1, r2 = np.where(flip, 1 - r1, r1), np.where(flip, 1 - r2, r2)
    w = np.stack([1 - r1 - r2, r1, r2], axis=1)
    p = np.einsum("ij,ijk->ik", w, tri[pick])
    n = _unit(np.einsum("ij,ijk->ik", w, normals[faces[pick]]))
    uv = np.einsum("ij,ijk->ik", w, geom.uv[face_uv[pick]])

    lips = _sample_uv(_mask("mpfb_lips.jpg"), uv) > 0.25
    mouth = _sample_uv(_mask("mpfb_inside-mouth.jpg"), uv) > 0.2
    nails = (_sample_uv(_mask("mpfb_fingernails.jpg"), uv) + _sample_uv(_mask("mpfb_toenails.jpg"), uv)) > 0.3
    eyelids = _sample_uv(_mask("mpfb_eyelids.jpg"), uv) > 0.5

    heads = geom.bone_heads
    height = float(v[:, 1].max())
    crotch_y = 0.47 * height
    palm = np.zeros(total, dtype=bool)
    for side in ("L", "R"):
        wrist = heads[f"wrist.{side}"]
        near_hand = np.linalg.norm(p - wrist, axis=1) < 0.11
        sign = 1.0 if side == "L" else -1.0
        palm |= near_hand & ((n[:, 2] > 0.15) | (n[:, 0] * -sign > 0.35) | (n[:, 1] < -0.5))
    sole = (p[:, 1] < 0.05) & (n[:, 1] < -0.3)

    # Growth direction: down the trunk, outwards along the limbs; always tangent to the surface.
    grow = np.tile(np.array([0.0, -1.0, 0.0]), (total, 1))
    arm_fore = np.zeros(total, dtype=bool)
    arm_upper = np.zeros(total, dtype=bool)
    for side in ("L", "R"):
        up_a, el, wr = heads[f"upperarm01.{side}"], heads[f"lowerarm01.{side}"], heads[f"wrist.{side}"]
        d_fore = _segment_distance(p, el, wr)
        d_upper = _segment_distance(p, up_a, el)
        f = d_fore < 0.06
        u = (d_upper < 0.07) & ~f
        grow[f] = _unit(wr - el)
        grow[u] = _unit(el - up_a)
        arm_fore |= f
        arm_upper |= u
    leg = p[:, 1] < crotch_y
    grow[leg] = np.array([0.0, -1.0, 0.0])
    tangent = grow - n * np.einsum("ij,ij->i", grow, n)[:, None]
    tangent = _unit(tangent + 0.25 * rng.normal(size=tangent.shape))
    tangent = _unit(tangent - n * np.einsum("ij,ij->i", tangent, n)[:, None])

    # Which strands are body hair, and how long.
    body_zone = np.zeros(total)
    shin = leg & (p[:, 1] < crotch_y * 0.97)
    chest = (p[:, 1] > 0.62 * height) & (p[:, 1] < 0.80 * height) & (np.abs(p[:, 0]) < 0.13) & (n[:, 2] > 0.25)
    abdomen = (p[:, 1] > crotch_y + 0.02) & (p[:, 1] < 0.62 * height) & (np.abs(p[:, 0]) < 0.05) & (n[:, 2] > 0.4)
    if male:
        body_zone = np.where(leg, 0.95, body_zone)
        body_zone = np.where(arm_fore, 0.9, body_zone)
        body_zone = np.where(arm_upper, 0.30, body_zone)
        body_zone = np.where(chest, 0.7, body_zone)
        body_zone = np.where(abdomen, 0.55, body_zone)
    else:
        body_zone = np.where(shin, 0.22, body_zone)
        body_zone = np.where(arm_fore, 0.22, body_zone)
    noise = rng.random(total)
    is_body = (np.arange(total) >= FUZZ_COUNT) & (noise < body_zone * 1.4) & ~palm & ~sole
    # Re-seat strands in the body set that did not land in a hairy zone: they become fuzz.
    is_body[:FUZZ_COUNT] = False
    drop = lips | mouth | nails | eyelids | palm | sole | (~is_body & (np.arange(total) >= FUZZ_COUNT))
    face_zone = p[:, 1] > height - 0.24
    drop |= face_zone & (rng.random(total) < 0.35)  # a little less on the face

    length = np.where(is_body, rng.uniform(0.004, 0.011, total) * (1.0 if male else 0.6), rng.uniform(0.0013, 0.0036, total))
    out: dict[str, np.ndarray] = {}
    for name, sel in (("fuzz", ~drop & ~is_body), ("body", ~drop & is_body)):
        idx = np.nonzero(sel)[0]
        root, nrm, tan, ln = p[idx], n[idx], tangent[idx], length[idx]
        lift = 0.45 + 0.35 * rng.random(len(idx))
        direction = _unit(tan * (1.0 - lift[:, None]) + nrm * lift[:, None])
        curl = _unit(tan + 0.5 * rng.normal(size=tan.shape))
        a = root + nrm * 0.0002
        b = a + direction * ln[:, None] * 0.55
        c = b + (direction * 0.6 + tan * 0.4 + 0.12 * (curl - tan)) * ln[:, None] * 0.55
        pts = np.stack([a, b, c], axis=1).astype(np.float32)
        out[f"{name}_points"] = pts
        out[f"{name}_radius"] = np.tile(np.array([1.0, 0.8, 0.45], dtype=np.float32) * (BODY_RADIUS if name == "body" else FUZZ_RADIUS), (len(idx), 1))
    return out
