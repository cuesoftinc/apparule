"""Stage 2 of the character fit: move the refined Anny head onto the reference photos' landmarks and silhouette.

    python -m body3d.tools.character_fit fit CHARACTER PRESET HEIGHT_CM LMS.npz OUT_DIR

The CG head's own mediapipe landmarks (found on a flat render of it) are the correspondence: each is a point on the head surface that stands for the same facial feature as the
photo landmark of that index. The photos give the targets: the front photo fixes x and y, the front and three-quarter photos together fix depth, the side silhouette corrects the
profile. The result is a displacement of the head vertices, kept as positions in the head's own frame (origin between the eyes, one unit = the eye-to-
crown distance) so the same head
sits on a body of any size.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
import scipy.sparse as sp
import scipy.sparse.linalg as spla
from scipy.spatial import cKDTree

from ..body import build_geometry, vertex_normals
from ..character import head_frame
from ..params import PRESETS
from ..refine import refine_head
from .gpuraster import rasterise as gpu_rasterise
from .raster import Camera, rasterise

EYE_CORNERS = (33, 133, 362, 263)
SIDES = (234, 454, 127, 356, 162, 389, 21, 251, 93, 323, 132, 361)  # the face's lateral edge, where the photo's contour is least reliable
MIDLINE = (10, 151, 9, 8, 168, 6, 197, 195, 5, 4, 1, 2, 164, 0, 12, 13, 14, 15, 16, 17, 18, 200, 199, 175, 152)
CHIN = 152
EYELIDS = (
    33, 7, 163, 144, 145, 153, 154, 155, 133, 246, 161, 160, 159, 158, 157, 173,
    263, 249, 390, 373, 374, 380, 381, 382, 362, 466, 388, 387, 386, 385, 384, 398,
)  # fmt: skip
CG_VIEW = 3333.3  # pixels per metre of the CG detection render
CG_SIZE = 1000


def cg_camera(eye_centre: np.ndarray) -> Camera:
    return Camera.orthographic(0.0, np.array([0.0, eye_centre[1] - 0.02, eye_centre[2]]), CG_VIEW, (CG_SIZE, CG_SIZE))


def eye_centre_of(geom) -> np.ndarray:
    return head_frame(geom)[0]


def kabsch(src: np.ndarray, dst: np.ndarray, weights: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """Rotation and translation taking src onto dst (no scale)."""
    w = np.ones(len(src)) if weights is None else weights
    cs, cd = (src * w[:, None]).sum(0) / w.sum(), (dst * w[:, None]).sum(0) / w.sum()
    h = ((src - cs) * w[:, None]).T @ (dst - cd)
    u, _, vt = np.linalg.svd(h)
    d = np.sign(np.linalg.det(vt.T @ u.T))
    r = vt.T @ np.diag([1, 1, d]) @ u.T
    return r, cd - r @ cs


def surface_points(geom, lm_px: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """For each CG landmark pixel: (vertex ids (n,3), barycentric weights (n,3), valid (n,)) of the skin triangle under it."""
    origin = eye_centre_of(geom)
    cam = cg_camera(origin)
    keep = np.nonzero(geom.part != 2)[0]
    xy_m, z_m = cam.project(geom.vertices)
    tid, bary, _ = gpu_rasterise(xy_m, z_m, geom.faces[keep], (CG_SIZE, CG_SIZE), stage="CG landmark correspondence")
    ids = np.zeros((len(lm_px), 3), dtype=np.int64)
    wts = np.zeros((len(lm_px), 3))
    valid = np.zeros(len(lm_px), dtype=bool)
    hit = np.zeros(len(lm_px), dtype=bool)
    for i, (x, y) in enumerate(lm_px[:, :2]):
        xi, yi = int(round(x)), int(round(y))
        if not (0 <= xi < CG_SIZE and 0 <= yi < CG_SIZE):
            continue
        t = tid[yi, xi]
        if t < 0:
            continue
        face = keep[t]
        ids[i] = geom.faces[face]
        wts[i] = bary[yi, xi]
        valid[i] = geom.part[face] == 0
        hit[i] = True
    return ids, wts, valid, hit


def photo_targets(lms: dict[str, np.ndarray], src3d: np.ndarray, valid: np.ndarray) -> tuple[np.ndarray, dict[str, float]]:
    """3D target of every landmark index, in the CG head's frame, from the front photo (x, y, z) and the three-quarter photo (z)."""
    info: dict[str, float] = {}
    eye_cg = src3d[list(EYE_CORNERS)].mean(axis=0)
    chin_cg = src3d[CHIN]

    def to_world(lm: np.ndarray) -> np.ndarray:
        eye = lm[list(EYE_CORNERS), :2].mean(axis=0)
        r = (eye_cg[1] - chin_cg[1]) / (lm[CHIN, 1] - eye[1])
        out = np.empty_like(lm)
        out[:, 0] = (lm[:, 0] - eye[0]) * r + eye_cg[0]
        out[:, 1] = -(lm[:, 1] - eye[1]) * r + eye_cg[1]
        out[:, 2] = -(lm[:, 2] - lm[list(EYE_CORNERS), 2].mean()) * r + eye_cg[2]
        info["scale_m_per_px"] = float(r)
        return out

    front = to_world(lms["front_lm"])
    three = to_world(lms["three_quarter_lm"])
    rot, shift = kabsch(three, front)
    three_in_front = three @ rot.T + shift
    yaw = float(np.degrees(np.arctan2(rot[0, 2], rot[0, 0])))
    info["three_quarter_yaw_deg"] = yaw
    out = front.copy()
    out[:, 2] = 0.5 * (front[:, 2] + three_in_front[:, 2])
    if "side_seg" in lms:
        out = profile_correction(out, lms, src3d, info)
    return out, info


def profile_correction(targets: np.ndarray, lms: dict[str, np.ndarray], src3d: np.ndarray, info: dict[str, float]) -> np.ndarray:
    """Pull the midline's depth onto the side photo's silhouette (the face looks to the left of the picture) and spread the change over the cheeks."""
    seg = lms["side_seg"]
    skin = (seg == 2) | (seg == 3)
    front, side = lms["front_lm"], lms["side_lm"]
    eye_f = front[list(EYE_CORNERS), 1].mean()
    eye_s = side[list(EYE_CORNERS), 1].mean()
    span_f = front[CHIN, 1] - eye_f
    span_s = side[CHIN, 1] - eye_s
    eye_cg = src3d[list(EYE_CORNERS)].mean(axis=0)
    r_side = (eye_cg[1] - src3d[CHIN][1]) / span_s
    mid = np.array(MIDLINE)
    rows = np.round(eye_s + (front[mid, 1] - eye_f) / span_f * span_s).astype(int)
    sil = np.array([np.nonzero(skin[r])[0].min() for r in rows], dtype=np.float64)
    z_prof = (sil.max() - sil) * r_side  # up to a constant
    offset = np.mean(targets[mid, 2] - z_prof)
    z_new = z_prof + offset
    delta = z_new - targets[mid, 2]
    info["profile_correction_mm_max"] = float(np.abs(delta).max() * 1000)
    out = targets.copy()
    out[mid, 2] = z_new
    # the rest of the face follows the midline's change at the same height, fading towards the sides
    order = np.argsort(targets[mid, 1])
    dy = np.interp(targets[:, 1], targets[mid, 1][order], delta[order])
    fall = np.exp(-(((targets[:, 0] - eye_cg[0]) / 0.045) ** 2))
    rest = np.ones(len(targets), dtype=bool)
    rest[mid] = False
    out[rest, 2] += (dy * fall)[rest]
    return out


def unfold(geom, disp: np.ndarray, rounds: int = 3) -> np.ndarray:
    """Where the fit turned a patch of surface inside out, average its displacement with its neighbours until it is back."""
    keep = geom.part != 2
    faces = geom.faces[keep]
    base_n = vertex_normals(geom.vertices, faces)
    nv = len(geom.vertices)
    e = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
    e = np.unique(e, axis=0)
    adj = sp.coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(nv, nv))
    adj = (adj + adj.T).tocsr()
    inv_deg = sp.diags(1.0 / np.maximum(np.asarray(adj.sum(axis=1)).ravel(), 1))
    for _ in range(rounds):
        n = vertex_normals(geom.vertices + disp, faces)
        bad = (np.einsum("ij,ij->i", n, base_n) < 0.35).astype(float)
        if not bad.any():
            break
        zone = (adj @ (adj @ bad) + adj @ bad + bad) > 0
        for _ in range(12):
            avg = inv_deg @ (adj @ disp)
            disp = np.where(zone[:, None], 0.5 * disp + 0.5 * avg, disp)
    return disp


def smooth_below_jaw(geom, disp: np.ndarray, chin_y: float, rounds: int = 25) -> np.ndarray:
    """Average the displacement with its neighbours under and around the jaw, so the fitted head melts into the neck with no ridge, ring or crease."""
    keep = geom.part != 2
    faces = geom.faces[keep]
    nv = len(geom.vertices)
    e = np.unique(np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1), axis=0)
    adj = sp.coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(nv, nv))
    adj = (adj + adj.T).tocsr()
    inv_deg = sp.diags(1.0 / np.maximum(np.asarray(adj.sum(axis=1)).ravel(), 1))
    y = geom.vertices[:, 1]
    weight = np.clip((chin_y + 0.025 - y) / 0.03, 0, 1) * np.clip((y - (chin_y - 0.16)) / 0.03, 0, 1)
    for _ in range(rounds):
        avg = inv_deg @ (adj @ disp)
        disp = disp * (1 - 0.6 * weight[:, None]) + avg * (0.6 * weight[:, None])
    return disp


def build_fit(character: str, preset: str, height_cm: float, lms_path: Path, out_dir: Path, lam_smooth: float = 0.6, eyelid_weight: float = 3.0) -> dict:
    out_dir.mkdir(parents=True, exist_ok=True)
    lms = dict(np.load(lms_path))
    geom = refine_head(build_geometry(PRESETS[preset], height_cm))
    ids, wts, valid, hit = surface_points(geom, lms["cg_lm"])
    src3d = np.einsum("ij,ijk->ik", wts, geom.vertices[ids])
    targets, info = photo_targets(lms, src3d, valid)
    # take the photo's head pose out: rotate the targets about the eye centre to best fit the CG landmarks
    centre = src3d[list(EYE_CORNERS)].mean(axis=0)
    rot, _ = kabsch(targets[valid] - centre, src3d[valid] - centre)
    angle = float(np.degrees(np.arccos(np.clip((np.trace(rot) - 1) / 2, -1, 1))))
    info["pose_correction_deg"] = angle
    if angle < 8.0:
        targets = (targets - centre) @ rot.T + centre
    # vertices that may move: a soft zone around the landmarks
    tree = cKDTree(src3d[valid])
    dist, _ = tree.query(geom.vertices)
    t = np.clip((dist - 0.045) / (0.16 - 0.045), 0, 1)
    blend = 1 - t * t * (3 - 2 * t)
    # fade out down the neck
    chin_y = src3d[CHIN][1]
    u = np.clip((geom.vertices[:, 1] - (chin_y - 0.12)) / 0.12, 0, 1)
    blend *= u * u * (3 - 2 * u)
    movable = np.nonzero(blend > 1e-3)[0]
    col = -np.ones(len(geom.vertices), dtype=np.int64)
    col[movable] = np.arange(len(movable))
    n = len(movable)
    rows = np.nonzero(valid)[0]
    A = sp.lil_matrix((len(rows), n))
    rhs = np.zeros((len(rows), 3))
    weight = np.ones(len(valid))
    weight[list(EYELIDS)] = eyelid_weight
    weight[list(SIDES)] = 0.4
    for r, k in enumerate(rows):
        base = np.zeros(3)
        for j in range(3):
            v = ids[k, j]
            base += wts[k, j] * geom.vertices[v]
            if col[v] >= 0:
                A[r, col[v]] += weight[k] * wts[k, j] * blend[v]
        rhs[r] = weight[k] * (targets[k] - base)
    A = A.tocsr()
    # graph Laplacian over the movable vertices (neighbours outside are fixed at zero displacement)
    e = np.sort(np.concatenate([geom.faces[:, [0, 1]], geom.faces[:, [1, 2]], geom.faces[:, [2, 0]]]), axis=1)
    e = np.unique(e, axis=0)
    m = (col[e[:, 0]] >= 0) | (col[e[:, 1]] >= 0)
    e = e[m]
    nv = len(geom.vertices)
    adj = sp.coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(nv, nv))
    adj = (adj + adj.T).tocsr()
    deg = np.asarray(adj.sum(axis=1)).ravel()
    lap = sp.diags(deg) - adj
    lap = sp.diags(1.0 / np.maximum(deg, 1)) @ lap
    lap = lap[movable][:, movable].tocsr()
    # the full Laplacian row also sees fixed neighbours at zero: keep their degree so the field decays rather than floating
    full_deg = np.asarray(adj[movable].sum(axis=1)).ravel()
    lap = sp.diags(full_deg / np.maximum(deg[movable], 1)) @ sp.identity(n) - (sp.diags(1.0 / np.maximum(deg[movable], 1)) @ adj[movable][:, movable])
    smooth = lap.T @ lap
    ridge = sp.identity(n) * 1e-4
    normal = A.T @ A + lam_smooth * 1e-3 * smooth + ridge
    solver = spla.splu(normal.tocsc())
    disp = np.zeros((nv, 3))
    for ch in range(3):
        sol = solver.solve(A.T @ rhs[:, ch])
        disp[movable, ch] = sol * blend[movable]
    disp = unfold(geom, disp)
    disp = smooth_below_jaw(geom, disp, chin_y)
    fitted = geom.vertices + disp
    pred = np.einsum("ij,ijk->ik", wts[valid], fitted[ids[valid]])
    residual = np.linalg.norm(pred - targets[valid], axis=1)
    info.update(
        landmarks_used=int(valid.sum()),
        residual_mm_mean=float(residual.mean() * 1000),
        residual_mm_p95=float(np.percentile(residual, 95) * 1000),
        max_displacement_mm=float(np.linalg.norm(disp, axis=1).max() * 1000),
        movable=int(n),
    )
    origin, unit = head_frame(geom)
    np.savez_compressed(
        out_dir / "fit.npz",
        target_local=((fitted - origin) / unit).astype(np.float32),
        blend=blend.astype(np.float32),
        vertex_count=np.array(nv),
        chin_y_local=np.array((chin_y - origin[1]) / unit),
    )
    np.savez_compressed(out_dir / "fit_debug.npz", fitted=fitted, base=geom.vertices, targets=targets, valid=valid, src3d=src3d, ids=ids, wts=wts)
    return info


def main() -> None:
    cmd = sys.argv[1]
    if cmd == "fit":
        character, preset, height, lms, out = sys.argv[2], sys.argv[3], float(sys.argv[4]), Path(sys.argv[5]), Path(sys.argv[6])
        print(build_fit(character, preset, height, lms, out))
    elif cmd == "preview":
        character, preset, height, fit_dir, ref, out = sys.argv[2], sys.argv[3], float(sys.argv[4]), Path(sys.argv[5]), Path(sys.argv[6]), Path(sys.argv[7])
        preview(character, preset, height, fit_dir, ref, out)
    else:
        raise SystemExit(f"unknown command {cmd}")


def preview(character: str, preset: str, height_cm: float, fit_dir: Path, ref_dir: Path, out_png: Path) -> None:
    """Flat-shaded fitted head in the three photo views, under the photos."""
    import cv2

    geom = refine_head(build_geometry(PRESETS[preset], height_cm))
    data = np.load(fit_dir / "fit_debug.npz")
    rows = []
    for v, yaw in (("front", 0.0), ("three-quarter", 35.0), ("side", 90.0)):
        photo = cv2.imread(str(ref_dir / f"{character} {v}.png"))
        h, w = photo.shape[:2]
        shown = []
        for verts in (geom.vertices, data["fitted"]):
            centre = np.array([0.0, 1.575, 0.09])
            cam = Camera.orthographic(yaw, centre, h / 0.31, (w, h))
            keep = geom.part != 2
            f = geom.faces[keep]
            tid, bary, _ = rasterise(cam, verts, f)
            n = vertex_normals(verts, f)
            m = tid >= 0
            nn = np.einsum("ij,ijk->ik", bary[m], n[f[tid[m]]])
            nn /= np.linalg.norm(nn, axis=1, keepdims=True)
            toward = np.array([np.sin(np.radians(yaw)) * 0.5, 0.35, np.cos(np.radians(yaw)) * 0.8 + 0.3])
            toward /= np.linalg.norm(toward)
            img = np.full((h, w, 3), 235, np.uint8)
            img[m] = (np.clip(0.25 + 0.8 * (nn @ toward), 0, 1)[:, None] * np.array([190, 200, 215]) * 1.0).astype(np.uint8)[:, ::-1]
            shown.append(img)
        row = np.hstack([photo, shown[0], shown[1]])
        rows.append(cv2.resize(row, (row.shape[1] // 2, row.shape[0] // 2)))
    cv2.imwrite(str(out_png), np.vstack(rows))


if __name__ == "__main__":
    main()
