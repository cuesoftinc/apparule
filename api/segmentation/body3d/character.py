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
from functools import cache, lru_cache
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.spatial import cKDTree

from .body import EYE_RANGE, BodyGeometry
from .refine import refine_head
from .textures import lift_dark_occlusion

CHARACTERS_DIR = Path(__file__).parent / "characters"
IDS = ("F1", "M1")
LID_DROP_UP = -0.0009  # metres: the upper lids come down and the lower lids up, so the eyes are a little less wide open
LID_RISE_LOW = -0.0006
IRIS_CLEAR = 0.0066  # metres: the waterline sits just under the iris's edge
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
    chin_y_local: float = 0.0
    neck: dict | None = None  # the photo's neck and ear placement in the head frame (see tools/character_neck.py)


def load_neck(path: Path) -> dict | None:
    if not path.exists():
        return None
    return {k: np.array(v) for k, v in np.load(path).items()}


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
        albedo=photo_albedo(root),
        orm=lift_dark_occlusion(np.asarray(Image.open(root / "head_orm.jpg").convert("RGB"))),
        normal=np.asarray(Image.open(root / "head_normal.jpg").convert("RGB")),
        hair=hair,
        chin_y_local=float(fit["chin_y_local"]),
        neck=load_neck(root / "neck.npz"),
    )


def photo_albedo(root: Path) -> np.ndarray:
    """The head's photo albedo with its dark speckles lifted (textures.lift_dark_speckles): the bake's detail boost turns single stubble
    hairs and pores into near-black texels, which every body wearing the head would show. The hair the cards grow from is left alone."""
    from scipy import ndimage

    from .textures import lift_dark_speckles

    albedo = np.asarray(Image.open(root / "head_albedo.jpg").convert("RGB"))
    keep = None
    if (root / "hair_coverage.png").exists():
        cover = Image.open(root / "hair_coverage.png").convert("L").resize((albedo.shape[1], albedo.shape[0]), Image.BILINEAR)
        keep = ndimage.binary_dilation(np.asarray(cover) > 8, iterations=albedo.shape[1] // 512)  # and a few texels round its edge
    return lift_dark_speckles(albedo, keep)


def head_frame(geom: BodyGeometry) -> tuple[np.ndarray, float]:
    """Origin (between the eyes) and unit length (eyes to crown) of a body's head."""
    origin = geom.vertices[np.unique(geom.faces[geom.part == 1])].mean(axis=0)
    return origin, float(geom.vertices[:, 1].max() - origin[1])


def sculpt(geom: BodyGeometry, ch: Character, hold_to: np.ndarray | None = None) -> BodyGeometry:
    """Refine the body's head and move it onto the character's face. Eye, brow and lash proxies follow through `full_vertices_native`.

    `hold_to` (the body's own vertices) keeps the body from the neck's base down where it is: the neck's placement and smoothing reach down the shoulders,
    and a garment draped on the body would find the skin 2 to 3 cm out of it. The hold fades out up the neck, so the head still meets it."""
    refined = refine_head(geom)
    if len(refined.vertices) != len(ch.target_local):
        raise ValueError("the character was fitted to a different head topology")
    origin, unit = head_frame(refined)
    orig = refined.vertices.copy()
    target = origin + unit * ch.target_local.astype(np.float64)
    refined.vertices = refined.vertices + ch.blend[:, None].astype(np.float64) * (target - refined.vertices)
    refine_features(refined)
    if ch.neck is not None:
        place_neck_and_ears(refined, ch, origin, unit)
    smooth_neck_surface(refined, origin[1] + ch.chin_y_local * unit)
    if hold_to is not None:
        hold_body(refined, hold_to, geom.bone_heads["neck01"][1], origin[1] + ch.chin_y_local * unit)
    # the eye, brow and lash proxies follow the skin through everything above (fit, lids, pose, neck): nearest-vertex displacement
    disp = refined.vertices - orig
    moving = np.nonzero(np.linalg.norm(disp, axis=1) > 1e-7)[0]
    tree = cKDTree(orig[moving])
    full = refined.full_vertices_native / 10.0
    dist, idx = tree.query(full, k=4)
    w = 1.0 / np.maximum(dist, 1e-4) ** 2
    w /= w.sum(axis=1, keepdims=True)
    near = dist[:, 0] < 0.02
    field = np.einsum("ij,ijk->ik", w, disp[moving][idx]) * near[:, None]
    # each eyeball moves rigidly with the eyelids around it, so it keeps its seat in the socket
    skin_ids = np.unique(refined.faces[refined.part == 0])
    skin_pts = orig[skin_ids]
    for side in (1.0, -1.0):
        ids = np.arange(EYE_RANGE[0], EYE_RANGE[1] + 1)
        eye = refined.full_vertices_native[ids] / 10.0
        sel = ids[eye[:, 0] * side > 0]
        centre = (refined.full_vertices_native[sel] / 10.0).mean(axis=0)
        close = np.linalg.norm(skin_pts - centre, axis=1) < 0.022
        shift = np.median(disp[skin_ids[close]], axis=0) if close.any() else np.zeros(3)
        field[sel] = shift + np.array([0.0, 0.0, -EYE_SETBACK])
    refined.full_vertices_native = refined.full_vertices_native + field * 10.0
    clear_iris(refined)
    refined.character = ch.id
    return refined


def hold_body(geom: BodyGeometry, body: np.ndarray, neck_base: float, chin: float) -> None:
    """Put the body's vertices (the first of the refined mesh's) back to `body` at and below the neck's base, fading to the sculpted ones at the chin."""
    n = len(body)
    free = _smooth((body[:, 1] - neck_base) / max(chin - 0.01 - neck_base, 1e-3))
    geom.vertices[:n] = body + free[:, None] * (geom.vertices[:n] - body)


def refine_features(geom: BodyGeometry) -> None:
    """Settle the lids a little (the fit leaves the eyes a touch wide) and relax the ears' coarse triangles."""
    v = geom.vertices
    skin = np.zeros(len(v), dtype=bool)
    skin[np.unique(geom.faces[geom.part == 0])] = True
    eye_ids = np.unique(geom.faces[geom.part == 1])
    under_eye = np.zeros(len(v))
    for side in (1.0, -1.0):
        pts = v[eye_ids]
        pts = pts[pts[:, 0] * side > 0]
        c = pts.mean(axis=0)
        near = skin & (np.linalg.norm((v - c) * np.array([1.0, 1.0, 0.5]), axis=1) < 0.017)
        up = near & (v[:, 1] > c[1] + 0.0015)
        low = near & (v[:, 1] < c[1] - 0.0015)
        v[up, 1] -= LID_DROP_UP
        v[low, 1] += LID_RISE_LOW
        d_eye = np.linalg.norm((v - c) * np.array([1.0, 1.0, 0.6]), axis=1)
        under_eye = np.maximum(under_eye, skin * np.exp(-((d_eye / 0.022) ** 4)) * (v[:, 1] < c[1] + 0.002))
    avg0 = _mesh_average(geom)
    for _ in range(10):  # the finer face mesh would otherwise carry the landmark fit's noise into the skin under the eyes
        v += (0.5 * under_eye)[:, None] * (avg0 @ v - v)
        v += (-0.53 * under_eye)[:, None] * (avg0 @ v - v)
    origin, _ = head_frame(geom)
    ear = skin & (np.abs(v[:, 0]) > 0.066) & (np.abs(v[:, 1] - (origin[1] - 0.02)) < 0.045) & (v[:, 2] < origin[2] + 0.02)
    avg = _mesh_average(geom)
    w = ear.astype(float)
    for _ in range(8):
        v += (0.5 * w)[:, None] * (avg @ v - v)
        v += (-0.53 * w)[:, None] * (avg @ v - v)


def clear_iris(geom: BodyGeometry) -> None:
    """No lid in front of the iris: skin that has ended up over the lower part of an eyeball is moved down to just under the iris edge (the waterline)."""
    v = geom.vertices
    skin = np.zeros(len(v), dtype=bool)
    skin[np.unique(geom.faces[geom.part == 0])] = True
    ids = np.arange(EYE_RANGE[0], EYE_RANGE[1] + 1)
    eye_all = geom.full_vertices_native[ids] / 10.0
    for side in (1.0, -1.0):
        eye = eye_all[eye_all[:, 0] * side > 0]
        cx, cy = eye[:, 0].mean(), eye[:, 1].mean()
        front = eye[:, 2].max()
        dx, dy = v[:, 0] - cx, v[:, 1] - cy
        d = np.hypot(dx, dy)
        lobe = skin & (dy < 0.0004) & (d < IRIS_CLEAR) & (v[:, 2] > front - 0.0035) & (np.abs(dx) < 0.02)
        if lobe.any():
            scale = IRIS_CLEAR / np.maximum(d[lobe], 1e-5)
            v[lobe, 0] = cx + dx[lobe] * scale
            v[lobe, 1] = cy + dy[lobe] * scale
            v[lobe, 1] = np.minimum(v[lobe, 1], cy - 0.0004)


def _mesh_average(geom: BodyGeometry):
    import scipy.sparse as sp

    f = geom.faces[geom.part != 1]
    n = len(geom.vertices)
    e = np.unique(np.sort(np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]), axis=1), axis=0)
    adj = sp.coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(n, n))
    adj = (adj + adj.T).tocsr()
    return sp.diags(1.0 / np.maximum(np.asarray(adj.sum(axis=1)).ravel(), 1)) @ adj


def smooth_neck_surface(geom: BodyGeometry, chin: float, rounds: int = 60) -> None:
    """Relax the neck surface (Taubin: shrink then inflate) so the refined mesh leaves no ribs or strings down the neck where the new triangles meet the old."""
    y = geom.vertices[:, 1]
    w = _smooth((y - (chin - 0.2)) / 0.04) * (1.0 - _smooth((y - (chin - 0.012)) / 0.02))
    if not w.any():
        return
    avg = _mesh_average(geom)
    v = geom.vertices
    for _ in range(rounds):
        v += (0.5 * w)[:, None] * (avg @ v - v)
        v += (-0.53 * w)[:, None] * (avg @ v - v)


def _smooth(a: np.ndarray) -> np.ndarray:
    t = np.clip(a, 0, 1)
    return t * t * (3 - 2 * t)


def place_neck_and_ears(geom: BodyGeometry, ch: Character, origin: np.ndarray, unit: float) -> None:
    """Move the ears and the neck to where the side photo has them (edges and half width of the neck at each height, rear edge of the ears; head frame)."""
    nk = ch.neck
    v = geom.vertices
    chin = origin[1] + ch.chin_y_local * unit
    pitch = float(nk.get("pose_pitch_deg", 0.0))
    if abs(pitch) > 1e-3:
        pivot = origin + np.array([0.0, -1.5, -0.75]) * unit
        phi = np.radians(pitch) * _smooth((v[:, 1] - (chin - 0.16)) / 0.14)
        dy, dz0 = v[:, 1] - pivot[1], v[:, 2] - pivot[2]
        v[:, 1] = pivot[1] + dy * np.cos(phi) - dz0 * np.sin(phi)
        v[:, 2] = pivot[2] + dy * np.sin(phi) + dz0 * np.cos(phi)
    ear = nk["ear_dz_local"] * unit
    if abs(ear) > 1e-5:
        centre = origin + nk["ear_centre_local"] * unit
        for side in (1.0, -1.0):
            c = centre * np.array([side, 1.0, 1.0])
            d = np.linalg.norm(v - c, axis=1)
            v[:, 2] += ear * np.exp(-((d / 0.055) ** 2))
    if "jaw_ys_local" in nk and len(nk["jaw_ys_local"]) > 2:
        jy = origin[1] + nk["jaw_ys_local"] * unit
        skin_pre = np.zeros(len(v), dtype=bool)
        skin_pre[np.unique(geom.faces[geom.part == 0])] = True
        face = skin_pre & (v[:, 2] > origin[2] - 0.03)
        cur_j = np.array([np.abs(v[face & (np.abs(v[:, 1] - y) < 0.004), 0]).max() if (face & (np.abs(v[:, 1] - y) < 0.004)).any() else np.nan for y in jy])
        okj = ~np.isnan(cur_j)
        if okj.sum() >= 3:
            order_j = np.argsort(jy[okj])
            y = v[:, 1]
            cur = np.interp(y, jy[okj][order_j], cur_j[okj][order_j])
            tgt = np.interp(y, jy[okj][order_j], (nk["jaw_hw_local"] * unit)[okj][order_j])
            win = _smooth((y - (chin - 0.004)) / 0.012) * (1.0 - _smooth((y - (chin + 0.03)) / 0.015))
            lat = np.exp(-((np.abs(v[:, 0]) / (1.4 * cur + 1e-6)) ** 4))
            ratio = np.clip(tgt / np.maximum(cur, 1e-4), 0.88, 1.12)
            v[:, 0] += win * lat * (v[:, 0] * ratio - v[:, 0])
    ys = origin[1] + nk["ys_local"] * unit
    skin_v = np.zeros(len(v), dtype=bool)
    skin_v[np.unique(geom.faces[geom.part == 0])] = True
    cur = np.full((len(ys), 3), np.nan)
    for i, y in enumerate(ys):
        sel = (np.abs(v[:, 1] - y) < 0.005) & (np.abs(v[:, 0]) < 0.1) & skin_v
        if sel.sum() > 6:
            cur[i] = (v[sel, 2].max(), v[sel, 2].min(), np.abs(v[sel, 0]).max())
    ok = ~np.isnan(cur[:, 0])
    if ok.sum() < 3:
        return
    tgt = np.stack([origin[2] + nk["zf_local"] * unit, origin[2] + nk["zb_local"] * unit, nk["hw_local"] * unit], axis=1)
    y = v[:, 1]
    yk = ys[ok][np.argsort(ys[ok])]
    zf, zb, hw = (np.interp(y, yk, cur[ok][np.argsort(ys[ok]), c]) for c in range(3))
    zf_t, zb_t, hw_t = (np.interp(y, yk, tgt[ok][np.argsort(ys[ok]), c]) for c in range(3))
    band = _smooth((y - (chin - 0.15)) / 0.05) * (1.0 - _smooth((y - (chin - 0.02)) / 0.04))
    lateral = np.exp(-((np.abs(v[:, 0]) / (1.5 * hw + 1e-6)) ** 4))
    b = band * lateral
    scale_z = np.clip((zf_t - zb_t) / np.maximum(zf - zb, 1e-4), 0.7, 1.3)
    new_z = zb_t + (v[:, 2] - zb) * scale_z
    new_x = v[:, 0] * np.clip(hw_t / np.maximum(hw, 1e-4), 0.85, 1.15)
    disp = np.stack([b * (new_x - v[:, 0]), np.zeros(len(v)), b * (new_z - v[:, 2])], axis=1)
    # smooth the displacement over the mesh so the neck bends as one surface: no crease, ridge or ring
    import scipy.sparse as sp

    f = geom.faces[geom.part != 1]
    e = np.unique(np.sort(np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]), axis=1), axis=0)
    adj = sp.coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(len(v), len(v)))
    adj = (adj + adj.T).tocsr()
    inv = sp.diags(1.0 / np.maximum(np.asarray(adj.sum(axis=1)).ravel(), 1))
    for _ in range(30):
        disp = 0.5 * disp + 0.5 * (inv @ (adj @ disp))
    v += disp


CHARACTER_TONE = "deep"  # the skin tone the heads' photos show


@cache
def tone_gain(tone: str) -> np.ndarray:
    """Per channel, in linear light, the step the body's skin takes from the character's tone to `tone`; the head's photo skin takes the same step."""
    from dataclasses import replace

    from .body import build_geometry
    from .params import PRESETS
    from .textures import make_skin_maps, srgb_to_linear

    def mean(name: str) -> np.ndarray:
        geom = build_geometry(replace(PRESETS["f1"], skin_tone=name, character=None), 172.0)
        lin = srgb_to_linear(make_skin_maps(geom, 512).albedo.astype(np.float32) / 255.0)
        return np.median(lin[lin.sum(axis=2) > 0.02], axis=0)

    return (mean(tone) / mean(CHARACTER_TONE)).astype(np.float32)


def retone(ch: Character, tone: str) -> Character:
    """The character with its head's photo skin shifted to `tone`: colour and value move, the pores and lines stay (a per-channel gain in linear light)."""
    from dataclasses import replace

    from .textures import linear_to_srgb, srgb_to_linear

    if tone == CHARACTER_TONE:
        return ch
    lin = srgb_to_linear(ch.albedo.astype(np.float32) / 255.0) * tone_gain(tone)
    return replace(ch, albedo=(np.clip(linear_to_srgb(np.clip(lin, 0.0, 1.0)), 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8))


def meet_at_neck(ch: Character, body_albedo: np.ndarray) -> Character:
    """The head's skin scaled, per channel in linear light, so the median of its neck strip is the median of the body's own skin: no step where the two meet."""
    from dataclasses import replace

    from .textures import linear_to_srgb, srgb_to_linear

    lin = srgb_to_linear(ch.albedo.astype(np.float32) / 255.0)
    h, w = lin.shape[:2]
    neck = lin[int(0.70 * h) : int(0.84 * h), int(0.30 * w) : int(0.70 * w)].reshape(-1, 3)
    body = srgb_to_linear(body_albedo.astype(np.float32) / 255.0).reshape(-1, 3)
    gain = np.median(body[body.sum(axis=1) > 0.06], axis=0) / np.maximum(np.median(neck, axis=0), 1e-4)
    out = np.clip(linear_to_srgb(np.clip(lin * np.clip(gain, 0.5, 2.0), 0.0, 1.0)), 0.0, 1.0)
    return replace(ch, albedo=(out * 255.0 + 0.5).astype(np.uint8))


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
    out = out * (1.0 - soft) + skin_mean * 0.85 * soft
    return (linear_to_srgb(out) * 255.0 + 0.5).astype(np.uint8)
