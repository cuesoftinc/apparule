"""Stage 2b of the character fit: put the neck and the ears where the side and front photos have them.

    python -m body3d.tools.character_neck CHARACTER PRESET HEIGHT_CM LMS.npz FIT_DIR

At each height under the chin the side photo gives the neck's front and back edge and the front photo its half width; the ears' rear edge comes from the side photo's face skin.
All are stored in the head frame (`neck.npz` next to `fit.npz`) and applied by `character.place_neck_and_ears` to any body.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

from ..body import build_geometry
from ..character import Character, head_frame, load_neck, sculpt
from ..params import PRESETS
from .character_bake import fit_pose, load_lms, side_camera


def row_of(cam, y: float) -> int:
    return int(round(float(cam.project(np.array([[0.0, y, 0.0]]))[0][0, 1])))


def search_pose(ch, character: str, preset: str, height_cm: float, lms_path: Path, fit_dir: Path, payload: dict) -> tuple[float, dict[float, float]]:
    """Pitch the head and neck as one about the neck's base and keep the angle that fills the side photo's silhouette best."""
    from dataclasses import replace

    from .character_iou import measure

    scores = {}
    for pitch in (-24.0, -20.0, -16.0, -12.0, -8.0, -4.0, 0.0, 4.0):
        nk = {k: np.array(v) for k, v in payload.items()}
        nk["pose_pitch_deg"] = np.array(pitch)
        scores[pitch] = measure(character, preset, height_cm, lms_path, fit_dir, ch=replace(ch, neck=nk))["iou_lower_head_neck"]
    best = max(scores, key=scores.get)
    return best, scores


def build_neck(character: str, preset: str, height_cm: float, lms_path: Path, fit_dir: Path) -> dict[str, float]:
    lms = load_lms(lms_path)
    fit = np.load(fit_dir / "fit.npz")
    dbg = np.load(fit_dir / "fit_debug.npz")
    blank = np.zeros((2, 2, 3), np.uint8)
    ch = Character(character, fit["target_local"], fit["blend"], np.ones(3, np.float32), {}, blank, blank, blank, chin_y_local=float(fit["chin_y_local"]))
    geom = sculpt(build_geometry(PRESETS[preset], height_cm), ch)
    origin, unit = head_frame(geom)
    chin = origin[1] + ch.chin_y_local * unit
    pred = np.einsum("ij,ijk->ik", dbg["wts"], geom.vertices[dbg["ids"]])
    side_seg, front_seg = lms["side_seg"], lms["front_seg"]
    sh, sw = side_seg.shape
    fh, fw = front_seg.shape
    cam_s = side_camera(lms, pred, (sw, sh))
    cam_f = fit_pose(pred[dbg["valid"]], lms["front_lm"][dbg["valid"], :2], (fw, fh))
    skin_v = np.zeros(len(geom.vertices), dtype=bool)
    skin_v[np.unique(geom.faces[geom.part == 0])] = True
    v = geom.vertices
    ys = chin - 0.01 - 0.01 * np.arange(19)
    rec = []
    for y in ys:
        rs, rf = row_of(cam_s, y), row_of(cam_f, y)
        if not (0 <= rs < sh and 0 <= rf < fh):
            rec.append((np.nan,) * 3)
            continue
        xs = np.nonzero(side_seg[rs] == 2)[0]
        xf = np.nonzero(front_seg[rf] == 2)[0]
        if len(xs) < 5 or len(xf) < 5:
            rec.append((np.nan,) * 3)
            continue
        z_of = lambda px: (px - cam_s.P[0, 3]) / cam_s.P[0, 2]  # noqa: E731
        zf, zb = z_of(xs.min()), z_of(xs.max())
        hw = (xf.max() - xf.min()) / 2 / np.linalg.norm(cam_f.P[0, :3])
        rec.append((zf, zb, hw))
    rec = np.array(rec)
    ok = ~np.isnan(rec[:, 0])
    # the ears: their rear edge in the side photo against the stock head's
    eye_y = origin[1]
    rows = range(row_of(cam_s, eye_y + 0.01), row_of(cam_s, eye_y - 0.05))
    px_back = max((np.nonzero(side_seg[r] == 3)[0].max() for r in rows if (side_seg[r] == 3).any()), default=None)
    ear_sel = skin_v & (np.abs(v[:, 0]) > 0.068) & (np.abs(v[:, 1] - (eye_y - 0.02)) < 0.04) & (v[:, 2] < origin[2] + 0.02)
    dz = 0.0
    centre = np.zeros(3)
    if px_back is not None and ear_sel.sum() > 5:
        z_photo = (px_back - cam_s.P[0, 3]) / cam_s.P[0, 2]
        dz = float(np.clip(z_photo - v[ear_sel, 2].min(), -0.04, 0.04))
        centre = np.abs(v[ear_sel]).mean(axis=0) * np.array([1, 0, 0]) + np.array([0, v[ear_sel, 1].mean(), v[ear_sel, 2].mean()])
    # the jaw: the front photo's face half width at each height from the chin up to the mouth
    jaw_ys = chin + 0.005 + 0.005 * np.arange(8)
    jaw_rows = [row_of(cam_f, y) for y in jaw_ys]
    jaw_hw = []
    for r in jaw_rows:
        xf = np.nonzero(front_seg[r] == 3)[0] if 0 <= r < fh else []
        jaw_hw.append((xf.max() - xf.min()) / 2 / np.linalg.norm(cam_f.P[0, :3]) if len(xf) > 5 else np.nan)
    jaw_hw = np.array(jaw_hw)
    jok = ~np.isnan(jaw_hw)
    payload = dict(
        ys_local=((ys[ok] - origin[1]) / unit).astype(np.float32),
        zf_local=((rec[ok, 0] - origin[2]) / unit).astype(np.float32),
        zb_local=((rec[ok, 1] - origin[2]) / unit).astype(np.float32),
        hw_local=(rec[ok, 2] / unit).astype(np.float32),
        ear_dz_local=np.array(dz / unit, dtype=np.float32),
        ear_centre_local=((centre - origin) / unit).astype(np.float32),
        jaw_ys_local=((jaw_ys[jok] - origin[1]) / unit).astype(np.float32),
        jaw_hw_local=(jaw_hw[jok] / unit).astype(np.float32),
        pose_pitch_deg=np.array(0.0, dtype=np.float32),
    )
    np.savez_compressed(fit_dir / "neck.npz", **payload)
    best, scores = search_pose(ch, character, preset, height_cm, lms_path, fit_dir, payload)
    payload["pose_pitch_deg"] = np.array(best, dtype=np.float32)
    np.savez_compressed(fit_dir / "neck.npz", **payload)
    assert load_neck(fit_dir / "neck.npz") is not None
    return {"pitch_deg": best, "iou_by_pitch": {str(k): round(v, 3) for k, v in scores.items()}, "heights": int(ok.sum()), "ear_shift_mm": round(dz * 1000, 1)}


def main() -> None:
    a = sys.argv[1:]
    print(build_neck(a[0], a[1], float(a[2]), Path(a[3]), Path(a[4])))


if __name__ == "__main__":
    main()
