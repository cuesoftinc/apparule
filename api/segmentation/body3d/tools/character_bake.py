"""Stage 3 of the character fit: project the three reference photos onto the fitted head and write the head's texture set.

    python -m body3d.tools.character_bake CHARACTER PRESET HEIGHT_CM LMS.npz FIT_DIR REF_DIR OUT_DIR [SIZE]

Visibility comes from a z-buffer of the fitted head in each photo's camera; colour from the photos (linear light, lighting flattened, speculars
tamed); the photos are blended band by band
(Laplacian pyramid) so seams vanish; the body's own procedural skin fills what no photo sees and is matched to the photo's tone, so head and body meet without a step.
Image maths runs on the Apple GPU through torch (device logged); the z-buffer and the UV bake are numpy.
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from types import SimpleNamespace

import cv2
import numpy as np
import torch
import torch.nn.functional as tf
from PIL import Image

from ..body import build_geometry
from ..character import Character, head_frame, load_neck, sculpt
from ..headuv import ASPECT, bake_head, head_corner_uv
from ..params import PRESETS
from ..textures import linear_to_srgb, make_skin_maps, srgb_to_linear
from .character_fit import CHIN, EYE_CORNERS, MIDLINE
from .gpuraster import rasterise as gpu_rasterise
from .raster import Camera

DEVICE = torch.device("mps" if torch.backends.mps.is_available() else "cpu")
if DEVICE.type != "mps":
    raise SystemExit("character_bake needs the GPU (torch mps)")


def load_lms(path: Path) -> dict[str, np.ndarray]:
    lms = dict(np.load(path))
    for key in list(lms):
        if key.endswith("_seg"):
            w, h = lms[key.replace("_seg", "_size")] if key.replace("_seg", "_size") in lms else (lms[key].shape[1], lms[key].shape[0])
            lms[key] = lms[key].reshape(int(h), int(w))
    return lms


def fit_affine(pts3: np.ndarray, pts2: np.ndarray, iterations: int = 4) -> np.ndarray:
    """Least-squares 2x4 affine camera with trimming of the worst points."""
    h = np.concatenate([pts3, np.ones((len(pts3), 1))], axis=1)
    keep = np.ones(len(h), dtype=bool)
    p = np.zeros((2, 4))
    for _ in range(iterations):
        sol, *_ = np.linalg.lstsq(h[keep], pts2[keep], rcond=None)
        p = sol.T
        err = np.linalg.norm(h @ p.T - pts2, axis=1)
        keep = err < max(2.5 * np.median(err[keep]), 3.0)
    return p


def fit_pose(pts3: np.ndarray, pts2: np.ndarray, size: tuple[int, int]) -> Camera:
    """A weak-perspective camera with a true rotation (so depth is not sheared) from the head's landmarks: solvePnP at a long focal length."""
    w, h = size
    f = 12.0 * max(w, h)
    k = np.array([[f, 0, w / 2], [0, f, h / 2], [0, 0, 1.0]])
    use = np.ones(len(pts3), dtype=bool)
    rvec = tvec = None
    for _ in range(3):
        ok, rvec, tvec = cv2.solvePnP(pts3[use].astype(np.float64), pts2[use].astype(np.float64), k, None, flags=cv2.SOLVEPNP_ITERATIVE)
        proj, _ = cv2.projectPoints(pts3.astype(np.float64), rvec, tvec, k, None)
        err = np.linalg.norm(proj[:, 0] - pts2, axis=1)
        use = err < max(2.5 * np.median(err[use]), 3.0)
    r, _ = cv2.Rodrigues(rvec)
    z0 = float(tvec[2, 0])
    scale = f / z0
    p = np.zeros((2, 4))
    p[:, :3] = scale * r[:2]
    p[:, 3] = scale * tvec[:2, 0] + np.array([w / 2, h / 2])
    d = np.concatenate([-r[2], [-z0]])
    return Camera(p, d, size)


def camera_from_affine(p: np.ndarray, size: tuple[int, int], toward_hint: np.ndarray) -> Camera:
    d = np.cross(p[0, :3], p[1, :3])
    d /= np.linalg.norm(d)
    if d @ toward_hint < 0:
        d = -d
    return Camera(p, np.concatenate([d, [0.0]]), size)


def side_camera(lms: dict[str, np.ndarray], pred: np.ndarray, size: tuple[int, int]) -> Camera:
    """The side photo: yaw 90 degrees, scale and offsets from the eye-to-chin span and the silhouette."""
    skin = lms["side_seg"] == 3
    front, side = lms["front_lm"], lms["side_lm"]
    eye_f, eye_s = front[list(EYE_CORNERS), 1].mean(), side[list(EYE_CORNERS), 1].mean()
    span_f, span_s = front[CHIN, 1] - eye_f, side[CHIN, 1] - eye_s
    eye3 = pred[list(EYE_CORNERS)].mean(axis=0)
    scale = span_s / (eye3[1] - pred[CHIN][1])
    cam = Camera.orthographic(90.0, np.zeros(3), scale, size, image_centre=(0.0, 0.0))
    mid = np.array(MIDLINE)
    rows = np.round(eye_s + (front[mid, 1] - eye_f) / span_f * span_s).astype(int)
    sil = np.array([np.nonzero(skin[r])[0].min() for r in rows], dtype=np.float64)
    xy, _ = cam.project(pred[mid])
    p = cam.P.copy()
    p[0, 3] += float(np.median(sil - xy[:, 0]))
    p[1, 3] += float(eye_s - cam.project(eye3[None])[0][0, 1])
    return Camera(p, cam.dvec, size)


def delight(photo: np.ndarray, seg: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Linear photo with its large-scale shading flattened and specular peaks tamed, and the skin mask used for it."""
    lin = srgb_to_linear(photo.astype(np.float32) / 255.0)
    skin = (seg == 3).astype(np.uint8)  # face skin (ears included); the neck keeps the body's own skin, free of the chin's cast shadow
    skin = cv2.erode(skin, np.ones((9, 9), np.uint8))
    luma = lin @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    m = skin.astype(np.float32)
    num = cv2.GaussianBlur(luma * m, (0, 0), 38)
    den = cv2.GaussianBlur(m, (0, 0), 38)
    low = num / np.maximum(den, 1e-4)
    mean = float((luma * m).sum() / max(m.sum(), 1))
    flat = np.clip((mean / np.maximum(low, 1e-3)) ** 0.75, 0.7, 1.4)
    flat = np.where(den > 0.02, flat, 1.0)
    out = lin * flat[..., None]
    out = np.where(
        (seg == 1)[..., None], np.minimum(out, 0.035) * np.array([1.0, 0.7, 0.55], dtype=np.float32), out
    )  # hair: the gaps between curls show the grey backdrop, so hair texels are held dark
    luma2 = out @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    ratio = luma2 / np.maximum(low * flat, 1e-3)
    over = np.clip(ratio - 1.12, 0, None)
    out = out / (1.0 + 1.6 * over)[..., None]
    return out.astype(np.float32), skin


def gblur(x: torch.Tensor, sigma: float) -> torch.Tensor:
    """Separable Gaussian blur of (C, H, W)."""
    radius = max(1, int(3 * sigma))
    k = torch.arange(-radius, radius + 1, device=x.device, dtype=x.dtype)
    k = torch.exp(-(k**2) / (2 * sigma * sigma))
    k /= k.sum()
    c = x.shape[0]
    x = x[None]
    x = tf.conv2d(tf.pad(x, (radius, radius, 0, 0), mode="replicate"), k.view(1, 1, 1, -1).repeat(c, 1, 1, 1), groups=c)
    x = tf.conv2d(tf.pad(x, (0, 0, radius, radius), mode="replicate"), k.view(1, 1, -1, 1).repeat(c, 1, 1, 1), groups=c)
    return x[0]


def pyramid_blend(colours: list[torch.Tensor], weights: list[torch.Tensor], levels: int = 6) -> torch.Tensor:
    """Band-wise blend of (3, H, W) colours by (1, H, W) weights; texels no view covers keep zero weight."""
    total = sum(weights).clamp_min(1e-6)
    norm = [w / total for w in weights]
    out = torch.zeros_like(colours[0])
    sigma = 2.0
    for level in range(levels):
        band_sum = torch.zeros_like(out)
        nxt = []
        for c, w in zip(colours, norm, strict=True):
            blurred = gblur(c, sigma)
            band = c - blurred if level < levels - 1 else c
            band_sum += band * gblur(w, sigma * 0.6) if level < levels - 1 else band * gblur(w, sigma * 0.6)
            nxt.append(blurred)
        out += band_sum
        colours = nxt
        sigma *= 2.0
    return out


def chebyshev_edge_distance(mask: torch.Tensor, limit: int) -> torch.Tensor:
    """Distance (in pixels, capped at `limit`) of every pixel of a (H, W) 0/1 mask from its edge, by repeated erosion on the GPU."""
    m = mask[None, None].float()
    total = torch.zeros_like(m)
    for _ in range(limit):
        total += m
        m = -tf.max_pool2d(-m, 3, 1, 1)
    return total[0, 0]


def fill_from_nearest(image: torch.Tensor, covered: torch.Tensor, iterations: int = 160) -> torch.Tensor:
    """(C, H, W) image: texels outside `covered` take the average of their already-filled neighbours, ring by ring (the GPU form of a nearest-texel fill)."""
    have = covered[None, None].float()
    img = image[None] * have
    for _ in range(iterations):
        k = torch.ones(1, 1, 3, 3, device=image.device)
        n = tf.conv2d(have, k, padding=1)
        acc = tf.conv2d(img, k.expand(image.shape[0], 1, 3, 3).contiguous(), padding=1, groups=image.shape[0])
        new = (have == 0) & (n > 0)
        img = torch.where(new, acc / n.clamp_min(1), img)
        have = torch.where(new, torch.ones_like(have), have)
        if bool(have.min() > 0):
            break
    return img[0]


def project_views(
    maps, geom, cams: list[tuple[str, Camera, np.ndarray, np.ndarray, bool, np.ndarray]], t0: float, near_ear: np.ndarray, chin_y: float
) -> tuple[list[torch.Tensor], list[torch.Tensor], list[torch.Tensor]]:
    """Colour, weight and hair label from every view for every texel. Visibility (z-buffer), projection, feathering and sampling all run on the GPU."""
    height, width = maps.albedo.shape[:2]
    pos = torch.tensor(maps.position.reshape(-1, 3), dtype=torch.float32, device=DEVICE)
    nrm = torch.tensor(maps.surface_normal.reshape(-1, 3), dtype=torch.float32, device=DEVICE)
    covered = torch.tensor(maps.coverage.reshape(-1), device=DEVICE)
    near = torch.tensor(near_ear, dtype=torch.float32, device=DEVICE)
    keep = np.nonzero(geom.part != 2)[0]
    faces = geom.faces[keep]
    colours, weights, hairs = [], [], []
    for name, cam, lin, skin, mirror, hair in cams:
        h, w = lin.shape[:2]
        xy_m, z_m = cam.project(geom.vertices)
        _, _, depth = gpu_rasterise(xy_m, z_m, faces, (w, h), stage=f"visibility z-buffer ({name})")
        depth_t = torch.tensor(np.where(depth > -1e29, depth, -1e9), dtype=torch.float32, device=DEVICE)[None, None]
        dmax = tf.max_pool2d(depth_t, 5, 1, 2)[0, 0]
        p, n = pos.clone(), nrm.clone()
        if mirror:
            p[:, 0] *= -1
            n[:, 0] *= -1
        pm = torch.tensor(cam.P, dtype=torch.float32, device=DEVICE)
        dv = torch.tensor(cam.dvec, dtype=torch.float32, device=DEVICE)
        xyz1 = torch.cat([p, torch.ones(len(p), 1, device=DEVICE)], dim=1)
        xy = xyz1 @ pm.T
        z = xyz1 @ dv
        facing = n @ dv[:3]
        xi = xy[:, 0].round().long().clamp(0, w - 1)
        yi = xy[:, 1].round().long().clamp(0, h - 1)
        inside = (xy[:, 0] > 2) & (xy[:, 0] < w - 3) & (xy[:, 1] > 2) & (xy[:, 1] < h - 3)
        visible = inside & (z >= dmax[yi, xi] - 0.004) & (facing > 0.28) & covered
        skin_t = torch.tensor(skin, device=DEVICE)
        hair_t = torch.tensor(hair, dtype=torch.float32, device=DEVICE)
        ear_keep = 1.0 - near * (1.0 - hair_t[yi, xi])
        wt = torch.where(visible & (skin_t[yi, xi] > 0), facing.clamp(0, 1) ** 2, torch.zeros_like(facing)) * ear_keep
        dist = chebyshev_edge_distance(skin_t > 0, 22)
        wt = wt * ((dist[yi, xi] - 7.0) / 14.0).clamp(0, 1)
        # under and around the jaw only a view that looks straight at the skin may paint it: a grazing view smears the photo down the neck
        below = p[:, 1] < chin_y + 0.01
        wt = wt * torch.where(below, ((facing - 0.35) / 0.4).clamp(0, 1), torch.ones_like(facing))
        wt = wt * torch.where(below, 1.0 - hair_t[yi, xi], torch.ones_like(facing))  # no beard or hair colour onto the neck
        grid = torch.stack([xy[:, 0] / (w - 1) * 2 - 1, xy[:, 1] / (h - 1) * 2 - 1], dim=1).reshape(1, height, width, 2)
        img = torch.tensor(lin.transpose(2, 0, 1)[None], device=DEVICE)
        colours.append(tf.grid_sample(img, grid, mode="bilinear", padding_mode="border", align_corners=True)[0])
        hairs.append(tf.grid_sample(hair_t[None, None], grid, mode="bilinear", padding_mode="border", align_corners=True)[0])
        weights.append(wt.reshape(1, height, width))
        print(f"  view {name}: {float((wt > 0).float().mean() * 100):.1f}% of texels, {time.time() - t0:.0f}s", flush=True)
    return colours, weights, hairs


def build_cameras(
    character: str, lms: dict[str, np.ndarray], pred: np.ndarray, valid: np.ndarray, ref_dir: Path
) -> list[tuple[str, Camera, np.ndarray, np.ndarray, bool, np.ndarray]]:
    """One camera per photo view (and its mirror image) fitted to the head's landmarks: (name, camera, linear photo, usable-pixel mask, mirrored)."""
    cams = []
    names = {"front": "front", "three_quarter": "three-quarter", "side": "side"}
    for key in ("front", "three_quarter", "side"):
        photo = np.asarray(Image.open(ref_dir / f"{character} {names[key]}.png").convert("RGB"))
        h, w = photo.shape[:2]
        lin, skin = delight(photo, lms[f"{key}_seg"])
        hair = (lms[f"{key}_seg"] == 1).astype(np.uint8)
        usable = np.clip(skin + cv2.erode(hair, np.ones((7, 7), np.uint8)), 0, 1).astype(np.uint8)
        if key == "side":
            cam = side_camera(lms, pred, (w, h))
        else:
            cam = fit_pose(pred[valid], lms[f"{key}_lm"][valid, :2], (w, h))
            xy, _ = cam.project(pred[valid])
            err = np.linalg.norm(xy - lms[f"{key}_lm"][valid, :2], axis=1)
            print(f"  camera {key}: median reprojection {np.median(err):.1f}px, yaw {np.degrees(np.arctan2(cam.dvec[0], cam.dvec[2])):.1f} deg", flush=True)
        cams.append((key, cam, lin, usable, False, hair))
        if key != "front":
            cams.append((key + "_mirror", cam, lin, usable, True, hair))
    return cams


def bake(character: str, preset: str, height_cm: float, lms_path: Path, fit_dir: Path, ref_dir: Path, out_dir: Path, size: int = 4096) -> dict:
    t0 = time.time()
    out_dir.mkdir(parents=True, exist_ok=True)
    lms = load_lms(lms_path)
    fit = np.load(fit_dir / "fit.npz")
    dbg = np.load(fit_dir / "fit_debug.npz")
    blank = np.zeros((2, 2, 3), np.uint8)
    ch = Character(character, fit["target_local"], fit["blend"], np.ones(3, np.float32), {}, blank, blank, blank)
    ch.chin_y_local = float(fit["chin_y_local"])
    ch.neck = load_neck(fit_dir / "neck.npz")
    geom = sculpt(build_geometry(PRESETS[preset], height_cm), ch)
    origin, unit = head_frame(geom)
    face_ids, corner_uv = head_corner_uv(geom, origin, unit)
    width, height = size, size // ASPECT
    atlas = bake_head(geom, face_ids, corner_uv, width, height)
    body_maps = make_skin_maps(geom, 2048)
    grid_x = (atlas["body_uv"][..., 0] * 2048 - 0.5).astype(np.float32)
    grid_y = ((1.0 - atlas["body_uv"][..., 1]) * 2048 - 0.5).astype(np.float32)
    resampled = {k: cv2.remap(getattr(body_maps, k), grid_x, grid_y, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE) for k in ("albedo", "orm", "normal")}
    maps = SimpleNamespace(**resampled, position=atlas["position"], surface_normal=atlas["normal"], coverage=atlas["covered"])
    print(f"head atlas {width}x{height}, device {DEVICE}, {time.time() - t0:.0f}s", flush=True)
    ids, wts, valid = dbg["ids"], dbg["wts"], dbg["valid"]
    pred = np.einsum("ij,ijk->ik", wts, geom.vertices[ids])
    cams = build_cameras(character, lms, pred, valid, ref_dir)
    from ..textures import _load_mask

    ear_mask = _load_mask("mpfb_ears.jpg", 2048)
    ear_px = cv2.remap(ear_mask, grid_x, grid_y, cv2.INTER_LINEAR) > 0.5
    ear_pts = maps.position[ear_px & maps.coverage]
    near_ear = np.zeros(maps.position.shape[:2], dtype=np.float32)
    if len(ear_pts):
        ep = torch.tensor(ear_pts[:: max(1, len(ear_pts) // 3000)], dtype=torch.float32, device=DEVICE)
        allp = torch.tensor(maps.position.reshape(-1, 3), dtype=torch.float32, device=DEVICE)
        dist = torch.cat([torch.cdist(allp[a : a + 100000], ep).min(dim=1).values for a in range(0, len(allp), 100000)])
        r = ((0.05 - dist) / 0.02).clamp(0, 1)
        near_ear = (r * r * (3 - 2 * r)).reshape(near_ear.shape).cpu().numpy()
    chin_y = origin[1] + float(fit["chin_y_local"]) * unit
    colours, weights, hairs = project_views(maps, geom, cams, t0, near_ear.reshape(-1), chin_y)
    view_names = [c[0] for c in cams]
    # photos fade out down the neck so the head's texture meets the body's own skin without a step
    chin_y = origin[1] + float(fit["chin_y_local"]) * unit
    ramp = np.clip((maps.position[..., 1] - (chin_y - 0.035)) / 0.04, 0, 1)
    ramp = torch.tensor((ramp * ramp * (3 - 2 * ramp))[None], dtype=torch.float32, device=DEVICE)
    weights = [w * ramp for w in weights]
    # photo colour per view -> blended albedo (linear)
    stacked = [fill_from_nearest(c, w[0] > 0, 48) for c, w in zip(colours, weights, strict=True)]
    sharp = [w**3 * (2.0 if n.startswith("front") else 1.0) for n, w in zip(view_names, weights, strict=True)]
    photo_lin = pyramid_blend(stacked, sharp)
    # the photos are upsampled about 2.5 times: put the pore-scale detail back
    import os

    photo_lin = photo_lin + float(os.environ.get("DETAIL", "1.1")) * (photo_lin - gblur(photo_lin, 2.5))
    wtot = sum(weights).clamp(0, 1)
    # tone match: the body's procedural skin takes the photo's mean on the face
    proc = torch.tensor(srgb_to_linear(maps.albedo.astype(np.float32) / 255.0).transpose(2, 0, 1), device=DEVICE)
    luma = (photo_lin * torch.tensor([0.2126, 0.7152, 0.0722], device=DEVICE).view(3, 1, 1)).sum(0, keepdim=True)
    core = ((wtot > 0.5) & (luma > 0.045)).float()
    gain = ((photo_lin * core).sum(dim=(1, 2)) / core.sum()) / ((proc * core).sum(dim=(1, 2)) / core.sum())
    import os

    tone = torch.tensor([float(x) for x in os.environ.get("TONE", "1,1,1").split(",")], device=DEVICE)  # measured render-to-photo correction of the whole skin
    print("skin gain", [round(float(g), 3) for g in gain], "tone", [round(float(t), 3) for t in tone], flush=True)
    proc = proc * gain.view(3, 1, 1)
    # mask: where photos see, with a soft edge; low-frequency colour offset eased across it so no step shows
    m = torch.clamp(gblur(torch.clamp(wtot * 2.2, 0, 1), 6.0), 0, 1)
    inner = gblur((wtot > 0.6).float(), 40.0)
    skin_lum = (photo_lin * torch.tensor([0.2126, 0.7152, 0.0722], device=DEVICE).view(3, 1, 1)).sum(0, keepdim=True) > 0.045
    ms = m * skin_lum.float()  # dark hair texels take no colour offset: it would turn them grey
    diff = proc - photo_lin
    low = gblur(diff * ms, 50.0) / gblur(ms, 50.0).clamp_min(1e-3)
    photo_adj = photo_lin + low * (1.0 - inner) * skin_lum.float()
    final = (m * photo_adj + (1 - m) * proc * 1.0) * tone.view(3, 1, 1)
    hair_cov = sum(h * w for h, w in zip(hairs, weights, strict=True)) / sum(weights).clamp_min(1e-6)
    hair_cov = np.clip(hair_cov[0].cpu().numpy() * 255, 0, 255).astype(np.uint8)
    # no hair cards grow below the nape line (the hair stage's lowest elevation): the photo's hair there is the hair behind the ear, not cards, so it stays skin
    nape_y = origin[1] - 0.025 * unit / 0.11 - 0.012
    pos_y = cv2.resize(np.ascontiguousarray(maps.position[..., 1]), (hair_cov.shape[1], hair_cov.shape[0]), interpolation=cv2.INTER_NEAREST)
    print("nape cut", round(float(nape_y), 4), "texels below", int(((pos_y < nape_y) & (hair_cov > 0)).sum()), flush=True)
    hair_cov = np.where(pos_y < nape_y, 0, hair_cov).astype(np.uint8)
    # the body's procedural scalp tint reaches below where the hair cards end: behind the head, away from the hair, it takes the skin's own tone
    width_px = final.shape[2]
    u_px = torch.arange(width_px, device=DEVICE, dtype=torch.float32) / width_px
    back = ((u_px < 0.14) | (u_px > 0.86)).float().view(1, 1, -1)
    hair_t = torch.tensor(hair_cov.astype(np.float32) / 255.0, device=DEVICE)[None, None]
    near_hair = tf.max_pool2d(hair_t, kernel_size=7, stride=1, padding=3)
    away = gblur(1.0 - (near_hair[0] > 0.02).float(), 2.0)
    lum_w = torch.tensor([0.2126, 0.7152, 0.0722], device=DEVICE).view(3, 1, 1)
    f_lum = (final * lum_w).sum(0, keepdim=True)
    pool = (away > 0.9) & (back > 0)
    if pool.any():
        ref_lum = torch.quantile(f_lum[pool], 0.6)
        ref = (final * ((f_lum >= ref_lum) & pool).float()).sum(dim=(1, 2)) / ((f_lum >= ref_lum) & pool).float().sum().clamp_min(1)
        dark = ((ref_lum - f_lum) / (0.08 * ref_lum)).clamp(0, 1)
        k = away * back * dark
        final = final * (1 - k) + ref.view(3, 1, 1) * k
    Image.fromarray(hair_cov).resize((1024, 512), Image.BILINEAR).save(out_dir / "hair_coverage.png")
    albedo = np.clip(linear_to_srgb(final.permute(1, 2, 0).cpu().numpy()) * 255 + 0.5, 0, 255).astype(np.uint8)
    # texels outside the head's UV islands take the nearest covered texel, so filtering never pulls in a wrong colour
    covered = maps.coverage
    # hair and fade texels are matte: shiny dark skin would read as a grey veil
    cov = (hair_cov.astype(np.float32) / 255.0)[..., None]
    orm = maps.orm.astype(np.float32)
    orm[..., 1:2] += (255.0 - orm[..., 1:2]) * cov * 0.9
    maps.orm = orm.astype(np.uint8)
    # pores and fine lines of the photo become a relief on the normal map, where a photo sees the skin
    luma_t = (photo_lin * torch.tensor([0.2126, 0.7152, 0.0722], device=DEVICE).view(3, 1, 1)).sum(0, keepdim=True)
    base_l = gblur(luma_t, 2.0)
    detail = (luma_t - base_l) / gblur(luma_t, 12.0).clamp_min(0.02)
    gx = torch.gradient(detail[0], dim=1)[0]
    gy = torch.gradient(detail[0], dim=0)[0]
    nv = torch.tensor(maps.normal.astype(np.float32).transpose(2, 0, 1) / 255.0 * 2 - 1, device=DEVICE)
    gain_n = 6.0 * (m[0] * skin_lum[0].float())
    nv[0] = nv[0] - gx * gain_n
    nv[1] = nv[1] + gy * gain_n
    nv = nv / nv.norm(dim=0, keepdim=True).clamp_min(1e-6)
    maps.normal = ((nv * 0.5 + 0.5).clamp(0, 1) * 255).round().permute(1, 2, 0).cpu().numpy().astype(np.uint8)
    cov_t = torch.tensor(covered, device=DEVICE)

    def fill_u8(a: np.ndarray) -> np.ndarray:
        t = torch.tensor(a.astype(np.float32).transpose(2, 0, 1), device=DEVICE)
        return fill_from_nearest(t, cov_t, 200).permute(1, 2, 0).clamp(0, 255).round().cpu().numpy().astype(np.uint8)

    albedo = fill_u8(albedo)
    maps.orm = fill_u8(maps.orm)
    maps.normal = fill_u8(maps.normal)
    for name, arr, q in (("head_albedo", albedo, 95), ("head_orm", maps.orm, 92), ("head_normal", maps.normal, 95)):
        Image.fromarray(arr).save(out_dir / f"{name}.jpg", quality=q, subsampling=0)
    Image.fromarray(np.clip(m.permute(1, 2, 0).repeat(1, 1, 3).cpu().numpy() * 255, 0, 255).astype(np.uint8)).resize((1024, 512)).save(out_dir / "debug_mask.png")
    meta = {
        "atlas": [width, height],
        "skin_gain": [float(g * t) for g, t in zip(gain, tone, strict=True)],
        "bake_size": size,
        "views": [c[0] for c in cams],
        "device": str(DEVICE),
        "seconds": round(time.time() - t0),
    }
    (out_dir / "meta.json").write_text(json.dumps(meta, indent=1))
    return meta


def main() -> None:
    a = sys.argv[1:]
    size = int(a[7]) if len(a) > 7 else 4096
    try:
        print(bake(a[0], a[1], float(a[2]), Path(a[3]), Path(a[4]), Path(a[5]), Path(a[6]), size))
    except Exception:
        import traceback

        traceback.print_exc()
        sys.exit(1)


if __name__ == "__main__":
    main()
