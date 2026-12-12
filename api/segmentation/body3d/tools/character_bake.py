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
from ..character import Character, head_frame, sculpt
from ..headuv import ASPECT, bake_head, head_corner_uv
from ..params import PRESETS
from ..textures import linear_to_srgb, make_skin_maps, srgb_to_linear
from .character_fit import CHIN, EYE_CORNERS, MIDLINE
from .raster import Camera, rasterise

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


def inpaint(c: np.ndarray, valid: np.ndarray) -> np.ndarray:
    """Fill texels without data with the nearest valid colour so band filters do not pull in black."""
    from scipy import ndimage

    _, (iy, ix) = ndimage.distance_transform_edt(~valid, return_indices=True)
    return c[iy, ix]


def project_views(
    maps, geom, cams: list[tuple[str, Camera, np.ndarray, np.ndarray, bool, np.ndarray]], t0: float, near_ear: np.ndarray
) -> tuple[list[torch.Tensor], list[torch.Tensor], list[torch.Tensor]]:
    """Colour, weight and hair label (on the GPU) from every view for every texel."""
    height, width = maps.albedo.shape[:2]
    pos = maps.position.reshape(-1, 3).astype(np.float64)
    nrm = maps.surface_normal.reshape(-1, 3).astype(np.float64)
    covered = maps.coverage.reshape(-1)
    keep = np.nonzero(geom.part != 2)[0]
    faces = geom.faces[keep]
    colours, weights, hairs = [], [], []
    for name, cam, lin, skin, mirror, hair in cams:
        h, w = lin.shape[:2]
        tid, bary, depth = rasterise(cam, geom.vertices, faces)
        p = pos.copy()
        n = nrm.copy()
        if mirror:
            p[:, 0] *= -1
            n[:, 0] *= -1
        xy, z = cam.project(p)
        facing = n @ cam.dvec[:3]
        xi = np.clip(np.round(xy[:, 0]).astype(int), 0, w - 1)
        yi = np.clip(np.round(xy[:, 1]).astype(int), 0, h - 1)
        inside = (xy[:, 0] > 2) & (xy[:, 0] < w - 3) & (xy[:, 1] > 2) & (xy[:, 1] < h - 3)
        # nearest nonempty depth in a 5x5 window guards against holes between triangles
        dmax = cv2.dilate(np.where(np.isfinite(depth), depth, -1e9).astype(np.float32), np.ones((5, 5), np.uint8))
        visible = inside & (z >= dmax[yi, xi] - 0.004) & (facing > 0.28) & covered
        skin_ok = skin[yi, xi] > 0
        # the reference ears sit further back than the stock head's, so skin pixels near the ear would paint a second ear: not used there
        ear_keep = 1.0 - near_ear * (1.0 - hair[yi, xi].astype(np.float64))
        wt = np.where(visible & skin_ok, np.clip(facing, 0, 1) ** 2, 0.0) * ear_keep
        # feather towards the edge of the usable skin in the photo
        dist = cv2.distanceTransform(skin.astype(np.uint8), cv2.DIST_L2, 3)
        wt *= np.clip((dist[yi, xi] - 7.0) / 14.0, 0, 1)
        grid = torch.tensor(np.stack([xy[:, 0] / (w - 1) * 2 - 1, xy[:, 1] / (h - 1) * 2 - 1], axis=1).reshape(1, height, width, 2), dtype=torch.float32, device=DEVICE)
        img = torch.tensor(lin.transpose(2, 0, 1)[None], device=DEVICE)
        col = tf.grid_sample(img, grid, mode="bilinear", padding_mode="border", align_corners=True)[0]
        colours.append(col)
        hmask = torch.tensor(hair[None, None].astype(np.float32), device=DEVICE)
        hairs.append(tf.grid_sample(hmask, grid, mode="bilinear", padding_mode="border", align_corners=True)[0])
        weights.append(torch.tensor(wt.reshape(1, height, width), dtype=torch.float32, device=DEVICE))
        print(f"  view {name}: {float((wt > 0).mean() * 100):.1f}% of texels, {time.time() - t0:.0f}s", flush=True)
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
    from scipy.spatial import cKDTree

    from ..textures import _load_mask

    ear_mask = _load_mask("mpfb_ears.jpg", 2048)
    ear_px = cv2.remap(ear_mask, grid_x, grid_y, cv2.INTER_LINEAR) > 0.5
    ear_pts = maps.position[ear_px & maps.coverage]
    near_ear = np.zeros(maps.position.shape[:2], dtype=np.float32)
    if len(ear_pts):
        dist, _ = cKDTree(ear_pts[:: max(1, len(ear_pts) // 20000)]).query(maps.position.reshape(-1, 3))
        ramp_e = np.clip((0.05 - dist) / 0.02, 0, 1)
        near_ear = (ramp_e * ramp_e * (3 - 2 * ramp_e)).reshape(near_ear.shape).astype(np.float32)
    colours, weights, hairs = project_views(maps, geom, cams, t0, near_ear.reshape(-1))
    view_names = [c[0] for c in cams]
    # photos fade out down the neck so the head's texture meets the body's own skin without a step
    chin_y = origin[1] + float(fit["chin_y_local"]) * unit
    ramp = np.clip((maps.position[..., 1] - (chin_y - 0.035)) / 0.03, 0, 1)
    ramp = torch.tensor((ramp * ramp * (3 - 2 * ramp))[None], dtype=torch.float32, device=DEVICE)
    weights = [w * ramp for w in weights]
    # photo colour per view -> blended albedo (linear)
    stacked = []
    for c, w in zip(colours, weights, strict=True):
        arr = c.permute(1, 2, 0).cpu().numpy()
        ok = (w[0] > 0).cpu().numpy()
        stacked.append(torch.tensor(inpaint(arr, ok).transpose(2, 0, 1), device=DEVICE))
    sharp = [w**3 * (2.0 if n.startswith("front") else 1.0) for n, w in zip(view_names, weights, strict=True)]
    photo_lin = pyramid_blend(stacked, sharp)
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
    Image.fromarray(hair_cov).resize((1024, 512), Image.BILINEAR).save(out_dir / "hair_coverage.png")
    albedo = np.clip(linear_to_srgb(final.permute(1, 2, 0).cpu().numpy()) * 255 + 0.5, 0, 255).astype(np.uint8)
    # texels outside the head's UV islands take the nearest covered texel, so filtering never pulls in a wrong colour
    from ..uvbake import dilate

    covered = maps.coverage
    # hair and fade texels are matte: shiny dark skin would read as a grey veil
    cov = (hair_cov.astype(np.float32) / 255.0)[..., None]
    orm = maps.orm.astype(np.float32)
    orm[..., 1:2] += (255.0 - orm[..., 1:2]) * cov * 0.9
    maps.orm = orm.astype(np.uint8)
    albedo = dilate(albedo, covered)
    maps.orm = dilate(maps.orm, covered)
    maps.normal = dilate(maps.normal, covered)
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
    print(bake(a[0], a[1], float(a[2]), Path(a[3]), Path(a[4]), Path(a[5]), Path(a[6]), size))


if __name__ == "__main__":
    main()
