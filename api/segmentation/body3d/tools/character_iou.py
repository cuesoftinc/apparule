"""How well a character's head and neck fill the side photo's silhouette: intersection over union of the rendered silhouette and the photo's person mask above the shoulders.

    python -m body3d.tools.character_iou CHARACTER PRESET HEIGHT_CM LMS.npz FIT_DIR REF_DIR

Three numbers: the whole head with hair and neck, the skin only (no hair) above the shoulders, and the neck band alone (chin level down to 14 cm below). Rasterised on the GPU.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

from ..body import build_geometry
from ..character import head_frame, load, sculpt
from ..haircards import build_cards
from ..params import PRESETS
from .character_bake import fit_pose, load_lms, side_camera
from .gpuraster import rasterise


def iou(a: np.ndarray, b: np.ndarray) -> float:
    union = (a | b).sum()
    return float((a & b).sum() / union) if union else 0.0


def measure(character: str, preset: str, height_cm: float, lms_path: Path, fit_dir: Path, directory: str | None = None, overlay: Path | None = None, ch=None) -> dict[str, float]:
    lms = load_lms(lms_path)
    dbg = np.load(fit_dir / "fit_debug.npz")
    ch = ch if ch is not None else load(character, directory)
    geom = sculpt(build_geometry(PRESETS[preset], height_cm), ch)
    pred = np.einsum("ij,ijk->ik", dbg["wts"], geom.vertices[dbg["ids"]])
    seg = lms["side_seg"]
    h, w = seg.shape
    cam = side_camera(lms, pred, (w, h))
    origin, unit = head_frame(geom)
    chin = origin[1] + ch.chin_y_local * unit
    y_cut = chin - 0.14
    row = lambda y: int(round(float(cam.project(np.array([[0.0, y, 0.0]]))[0][0, 1])))  # noqa: E731
    r_chin, r_cut = row(chin), row(y_cut)
    keep = (geom.part != 2) & (geom.vertices[geom.faces][..., 1].min(axis=1) > y_cut)
    faces = geom.faces[keep]
    xy, z = cam.project(geom.vertices)

    def raster(f: np.ndarray, extra: tuple[np.ndarray, np.ndarray] | None = None) -> np.ndarray:
        xs, zs, fs = xy, z, f
        if extra is not None:
            pos, idx = extra
            exy, ez = cam.project(pos)
            fs = np.concatenate([f, idx + len(xs)])
            xs, zs = np.concatenate([xs, exy]), np.concatenate([zs, ez])
        tid, _, _ = rasterise(xs, zs, fs, (w, h), stage="side silhouette")
        return tid >= 0

    skin = raster(faces)
    cards = build_cards(geom, ch)
    both = raster(faces, (cards.positions.astype(np.float64), cards.indices.astype(np.int64))) if cards is not None else skin
    rows = np.arange(h)[:, None] <= r_cut
    person = np.isin(seg, (1, 2, 3))
    skin_photo = np.isin(seg, (2, 3))
    band = (np.arange(h)[:, None] >= r_chin) & rows
    r_eye = row(origin[1])
    lower = (np.arange(h)[:, None] >= r_eye) & rows
    if overlay is not None:
        import cv2

        pic = np.zeros((h, w, 3), np.uint8)
        pic[person & rows] = (0, 0, 255)  # photo only: red
        pic[both & rows] = (255, 0, 0)  # render only: blue
        pic[person & both & rows] = (255, 255, 255)  # both: white
        cv2.imwrite(str(overlay), pic)
    # the same measure in the front photo's view
    fseg = lms["front_seg"]
    fh, fw = fseg.shape
    cam_f = fit_pose(pred[dbg["valid"]], lms["front_lm"][dbg["valid"], :2], (fw, fh))
    fxy, fz = cam_f.project(geom.vertices)
    ftid, _, _ = rasterise(fxy, fz, faces, (fw, fh), stage="front silhouette")
    f_rows = np.arange(fh)[:, None] <= int(round(float(cam_f.project(np.array([[0.0, y_cut, 0.0]]))[0][0, 1])))
    front_iou = iou((ftid >= 0) & f_rows, np.isin(fseg, (2, 3)) & f_rows)
    return {
        "iou_front_skin": front_iou,
        "iou_head_hair_neck": iou(both & rows, person & rows),
        "iou_skin_above_shoulders": iou(skin & rows, skin_photo & rows),
        "iou_lower_head_neck": iou(skin & lower, skin_photo & lower),
        "iou_neck_band": iou(skin & band, skin_photo & band),
    }


def main() -> None:
    a = sys.argv[1:]
    print({k: round(v, 3) for k, v in measure(a[0], a[1], float(a[2]), Path(a[3]), Path(a[4]), overlay=Path(a[5]) if len(a) > 5 else None).items()})


if __name__ == "__main__":
    main()
