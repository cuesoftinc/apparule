"""Texture a draped garment from its own post photo: pose landmarks align the photo to the mesh, the mesh is projected from the front
(and the back when a back view is among the pictures), and the faces are split by facing so each gets one clean projection."""

from __future__ import annotations

import io
from dataclasses import dataclass

import numpy as np
from PIL import Image

# MediaPipe pose landmark indexes: shoulders, hips, knees, ankles; person's left is the lower even/odd as in the model (left = odd numbers).
LM = {"shoulder_l": 11, "shoulder_r": 12, "hip_l": 23, "hip_r": 24, "knee_l": 25, "knee_r": 26, "ankle_l": 27, "ankle_r": 28}
MIN_VIS = 0.5
TEX_H = 1024


@dataclass
class View:
    """A photo, the person's pixel landmarks in it ({name: (px, py, visibility)}) and whether it shows the front or the back."""

    image: Image.Image
    landmarks: dict[str, tuple[float, float, float]]
    facing: str  # "front" | "back"


def pose_view(image: Image.Image, model_path: str) -> View | None:
    """Runs the MediaPipe pose landmarker; None when no person is found. Needs mediapipe (apparule-ml venv)."""
    import mediapipe as mp
    from mediapipe.tasks import python as mpt
    from mediapipe.tasks.python import vision

    opts = vision.PoseLandmarkerOptions(base_options=mpt.BaseOptions(model_asset_path=model_path), num_poses=1)
    with vision.PoseLandmarker.create_from_options(opts) as lm:
        res = lm.detect(mp.Image(image_format=mp.ImageFormat.SRGB, data=np.asarray(image.convert("RGB"))))
    if not res.pose_landmarks:
        return None
    pts = res.pose_landmarks[0]
    w, h = image.size
    marks = {k: (pts[i].x * w, pts[i].y * h, float(pts[i].visibility)) for k, i in LM.items()}
    return View(image.convert("RGB"), marks, facing_of(marks))


def facing_of(marks: dict[str, tuple[float, float, float]]) -> str:
    """Front when the person's left shoulder is on the photo's right (the face landmarks are not trusted: a back view still gets a face)."""
    return "front" if marks["shoulder_l"][0] >= marks["shoulder_r"][0] else "back"


def fit_view(landmarks: dict[str, tuple[float, float, float]], body: dict[str, np.ndarray], facing: str) -> tuple[float, float, float, float] | None:
    """Similarity (sx, cx, sy, cy) so that px = cx + sx * x and py = cy - sy * y put the body's joints on the photo's; None without enough landmarks.

    One uniform scale; the x origin comes from the photo's shoulder and hip mid-points. Front views have the person's left on the photo's right.
    """
    names = [n for n in LM if landmarks[n][2] >= MIN_VIS]
    if len(names) < 3 or not any(n.startswith(("hip", "knee", "ankle")) for n in names) or not any(n.startswith("shoulder") for n in names):
        return None
    ys = np.array([body[n][1] for n in names])
    py = np.array([landmarks[n][1] for n in names])
    a = np.stack([-ys, np.ones_like(ys)], 1)
    (s, cy), *_ = np.linalg.lstsq(a, py, rcond=None)
    if s <= 0:
        return None
    sign = 1.0 if facing == "front" else -1.0
    mids = [(n, body[n][0]) for n in names]
    cx = float(np.mean([landmarks[n][0] - sign * s * x for n, x in mids]))
    return sign * float(s), cx, float(s), float(cy)


def project(v: np.ndarray, fit: tuple[float, float, float, float]) -> np.ndarray:
    sx, cx, sy, cy = fit
    return np.stack([cx + sx * v[:, 0], cy - sy * v[:, 1]], 1)


def garment_pixels(view: View, fit: tuple[float, float, float, float], v: np.ndarray, body: dict[str, np.ndarray]) -> np.ndarray:
    """Boolean mask (photo size) of the pixels that look like the garment: colours the cloth's own centre (hips to bust) lands on, in four clusters."""
    w, h = view.image.size
    px = project(v, fit)
    hip = (body["hip_l"][1] + body["hip_r"][1]) / 2
    top = (body["shoulder_l"][1] + body["shoulder_r"][1]) / 2 - 0.12 * (body["shoulder_l"][1] - hip)
    centre = (v[:, 1] > hip - 0.1 * abs(top - hip)) & (v[:, 1] < top) & (np.abs(v[:, 0]) < 14)
    pts = px[centre]
    ok = (pts[:, 0] >= 0) & (pts[:, 0] < w) & (pts[:, 1] >= 0) & (pts[:, 1] < h)
    img = np.asarray(view.image, float)
    if ok.sum() < 20:
        return np.ones((h, w), bool)
    sample = img[pts[ok, 1].astype(int), pts[ok, 0].astype(int)]
    centres = sample[np.random.default_rng(0).choice(len(sample), 4, replace=False)]
    for _ in range(12):
        lab = np.argmin(((sample[:, None] - centres[None]) ** 2).sum(2), 1)
        centres = np.stack([sample[lab == k].mean(0) if (lab == k).any() else centres[k] for k in range(4)])
    d = np.sqrt(((sample[:, None] - centres[None]) ** 2).sum(2))
    lab = d.argmin(1)
    radius = np.array([np.percentile(d[lab == k, k], 92) + 6 if (lab == k).any() else 0.0 for k in range(4)])
    keep = np.array([(lab == k).sum() > 0.04 * len(lab) for k in range(4)])
    dist = np.sqrt(((img[:, :, None, :] - centres[None, None]) ** 2).sum(3))
    mask = ((dist <= radius[None, None] * 1.0) & keep[None, None]).any(2)
    from scipy import ndimage

    foot = np.zeros((h, w), bool)
    ij = np.clip(px.astype(int), [0, 0], [w - 1, h - 1])
    foot[ij[:, 1], ij[:, 0]] = True
    foot = ndimage.binary_closing(ndimage.binary_dilation(foot, iterations=3), iterations=max(3, w // 60))
    foot = ndimage.binary_fill_holes(foot)
    foot = ndimage.binary_dilation(foot, iterations=max(2, w // 40))
    mask = ndimage.binary_opening(mask & foot, iterations=2)
    lab_img, n = ndimage.label(mask)
    if n > 1:
        sizes = ndimage.sum(mask, lab_img, range(1, n + 1))
        mask = lab_img == (1 + int(np.argmax(sizes)))
    return ndimage.binary_fill_holes(mask)


def clean_view(view: View, fit: tuple[float, float, float, float], v: np.ndarray, body: dict[str, np.ndarray]) -> tuple[View, tuple[int, int, int]]:
    """The photo with every pixel that is not garment (background, skin, hair) replaced by the nearest garment pixel, and the garment's mean colour."""
    from scipy import ndimage

    w, h = view.image.size
    k = min(1.0, 1024 / h)
    small = View(view.image.resize((max(1, round(w * k)), max(1, round(h * k))), Image.LANCZOS), view.landmarks, view.facing)
    sfit = (fit[0] * k, fit[1] * k, fit[2] * k, fit[3] * k)
    mask = ndimage.binary_erosion(garment_pixels(small, sfit, v, body), iterations=2)
    if mask.mean() < 0.02:
        return view, (200, 200, 200)
    _, (iy, ix) = ndimage.distance_transform_edt(~mask, return_indices=True)
    img = np.asarray(small.image)
    mean = tuple(int(c) for c in np.median(img[mask], 0))
    return View(Image.fromarray(img[iy, ix]).resize((w, h), Image.BILINEAR), view.landmarks, view.facing), mean


def split_by_facing(v: np.ndarray, f: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Duplicates the vertices of every face so no vertex serves both sides: returns (vertices, faces, face_is_front)."""
    n = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    front = n[:, 2] >= 0
    # Cloth faces wind either way; orient by the body-outward direction: a face is front when its normal points to +z away from the body axis.
    ctr = v[f].mean(1)
    out = np.einsum("nc,nc->n", n[:, [0, 2]], ctr[:, [0, 2]] - np.array([0.0, np.median(v[:, 2])]))
    if np.mean(out > 0) < 0.5:  # winding inward: flip
        front = ~front
    return v[f].reshape(-1, 3), np.arange(len(f) * 3).reshape(-1, 3), front


def atlas(front: View | None, back: View | None, swatch: tuple[int, int, int] = (200, 200, 200)) -> tuple[Image.Image, dict[str, tuple[float, float]]]:
    """Both photos at one height side by side: returns the picture and, per side, (u offset, u width) in [0, 1]."""
    parts = {k: v for k, v in (("front", front), ("back", back)) if v is not None}
    ims = {k: v.image.resize((max(1, round(v.image.width * TEX_H / v.image.height)), TEX_H), Image.LANCZOS) for k, v in parts.items()}
    width = sum(i.width for i in ims.values()) + 16
    sheet = Image.new("RGB", (width, TEX_H), swatch)
    spans, x = {}, 0
    for k, i in ims.items():
        sheet.paste(i, (x, 0))
        spans[k] = (x / width, i.width / width)
        x += i.width
    spans["swatch"] = ((x + 8) / width, 0.0)  # a flat patch of the garment's own colour for a side no photo shows
    return sheet, spans


def texture_mesh(v: np.ndarray, f: np.ndarray, body: dict[str, np.ndarray], views: list[View]) -> tuple[np.ndarray, np.ndarray, np.ndarray, bytes] | None:
    """(vertices, faces, uv, jpeg) with the photos projected onto the garment, or None when no photo can be aligned.

    The front faces take the front-view photo, the back faces the back-view photo; with only one photo the other side is that photo mirrored.
    """
    cand = [(vw, fit_view(vw.landmarks, body, vw.facing)) for vw in views]
    cand = [(vw, ft) for vw, ft in cand if ft is not None]
    if not cand:
        return None
    pick = lambda side: next(((vw, ft) for vw, ft in cand if vw.facing == side), None)  # noqa: E731
    cleaned = [clean_view(vw, ft, v, body) for vw, ft in cand]
    swatch = cleaned[0][1]
    cand = [(c[0], ft) for c, (_, ft) in zip(cleaned, cand, strict=True)]
    fr, bk = pick("front"), pick("back")
    base = fr or bk
    v2, f2, is_front = split_by_facing(v, f)
    sheet, spans = atlas(fr[0] if fr else None, bk[0] if bk else None, swatch)
    uv = np.zeros((len(v2), 2))
    for side, mask in (("front", is_front), ("back", ~is_front)):
        src = (fr if side == "front" else bk) or None
        mirrored = False
        if src is None and base[0].facing == "back":  # only a back photo: the front is the garment's plain colour
            sel = np.zeros(len(v2), bool)
            sel[f2[mask].reshape(-1)] = True
            uv[sel] = (spans["swatch"][0], 0.5)
            continue
        if src is None:  # only a front photo: the back is that photo mirrored in x
            src, mirrored = base, True
        vw, ft = src
        key = vw.facing
        px = project(v2, ft)
        if mirrored:
            px[:, 0] = 2 * ft[1] - px[:, 0]
        w, h = vw.image.size
        u = np.clip(px[:, 0] / w, 0.0, 1.0)
        t = np.clip(px[:, 1] / h, 0.0, 1.0)
        off, width = spans[key]
        sel = np.zeros(len(v2), bool)
        sel[f2[mask].reshape(-1)] = True
        uv[sel, 0] = off + u[sel] * width
        uv[sel, 1] = t[sel]
    buf = io.BytesIO()
    sheet.save(buf, format="JPEG", quality=90)
    return v2, f2, uv, buf.getvalue()
