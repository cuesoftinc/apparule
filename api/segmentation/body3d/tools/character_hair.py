"""Stage 4 of the character fit: the hair's outer surface, carved from the photos' silhouettes (a visual hull), as a distance from the head centre in every direction.

    python -m body3d.tools.character_hair CHARACTER PRESET HEIGHT_CM LMS.npz FIT_DIR REF_DIR OUT_DIR

The head carries its own skull surface; the hull minus the skull is how long the hair is in each direction. Cards are laid between the two at export (`haircards.py`).
"""

from __future__ import annotations

import sys
from pathlib import Path

import cv2
import numpy as np
from scipy import ndimage

from ..body import build_geometry
from ..character import Character, head_frame, load_neck, sculpt
from ..params import PRESETS
from .character_bake import build_cameras, load_lms

N_EL, N_AZ = 56, 120
EL_MIN = np.radians(-12.0)


def directions() -> np.ndarray:
    el = np.linspace(EL_MIN, np.radians(90.0), N_EL)
    az = np.linspace(0, 2 * np.pi, N_AZ, endpoint=False)
    e, a = np.meshgrid(el, az, indexing="ij")
    return np.stack([np.cos(e) * np.sin(a), np.sin(e), np.cos(e) * np.cos(a)], axis=-1)  # az 0 = +z (the face), el 0 = horizontal


def hull_radii(centre: np.ndarray, cams, masks: list[np.ndarray], reach: float = 0.26, step: float = 0.002) -> np.ndarray:
    dirs = directions().reshape(-1, 3)
    rho = np.arange(step, reach, step)
    radii = np.full(len(dirs), reach)
    inside_all = np.ones((len(dirs), len(rho)), dtype=bool)
    for (_, cam, _, _, mirror, _), mask in zip(cams, masks, strict=True):
        pts = centre + dirs[:, None, :] * rho[None, :, None]
        flat = pts.reshape(-1, 3).copy()
        if mirror:
            flat[:, 0] *= -1
        xy, _ = cam.project(flat)
        h, w = mask.shape
        xi, yi = np.round(xy[:, 0]).astype(int), np.round(xy[:, 1]).astype(int)
        ok = (xi >= 0) & (xi < w) & (yi >= 0) & (yi < h)
        hit = np.zeros(len(flat), dtype=bool)
        hit[ok] = mask[yi[ok], xi[ok]]
        inside_all &= hit.reshape(len(dirs), len(rho))
    # first sample that falls outside any view ends the ray
    outside = ~inside_all
    first = np.where(outside.any(axis=1), outside.argmax(axis=1), len(rho) - 1)
    radii = rho[first]
    return radii.reshape(N_EL, N_AZ)


def skull_radii(vertices: np.ndarray, centre: np.ndarray) -> np.ndarray:
    d = vertices - centre
    r = np.linalg.norm(d, axis=1)
    dirs = d / np.maximum(r[:, None], 1e-9)
    grid = directions().reshape(-1, 3)
    out = np.zeros(len(grid))
    # outermost vertex within 4 degrees of each direction
    cos = np.cos(np.radians(4.0))
    for i, g in enumerate(grid):
        near = dirs @ g > cos
        out[i] = r[near].max() if near.any() else 0.0
    return out.reshape(N_EL, N_AZ)


def build_hair(character: str, preset: str, height_cm: float, lms_path: Path, fit_dir: Path, ref_dir: Path, out_dir: Path) -> dict:
    lms = load_lms(lms_path)
    fit = np.load(fit_dir / "fit.npz")
    dbg = np.load(fit_dir / "fit_debug.npz")
    blank = np.zeros((2, 2, 3), np.uint8)
    ch = Character(character, fit["target_local"], fit["blend"], np.ones(3, np.float32), {}, blank, blank, blank)
    ch.chin_y_local = float(fit["chin_y_local"])
    ch.neck = load_neck(fit_dir / "neck.npz")
    geom = sculpt(build_geometry(PRESETS[preset], height_cm), ch)
    origin, unit = head_frame(geom)
    pred = np.einsum("ij,ijk->ik", dbg["wts"], geom.vertices[dbg["ids"]])
    cams = build_cameras(character, lms, pred, dbg["valid"], ref_dir)
    masks = []
    for name, _cam, *_ in cams:
        seg = lms[f"{name.removesuffix('_mirror')}_seg"]
        person = np.isin(seg, (1, 2, 3))
        person = ndimage.binary_opening(person, iterations=2)
        masks.append(ndimage.binary_dilation(person, iterations=2))
    centre = origin + np.array([0.0, -0.025 * unit / 0.11, -0.55 * unit])  # between the ears, a little below the eyes
    hull = hull_radii(centre, cams, masks)
    head = geom.vertices[geom.vertices[:, 1] > origin[1] - 0.07]
    skull = skull_radii(head, centre)
    length = np.clip(hull - skull, 0, None)
    np.savez_compressed(
        out_dir / "hair_hull.npz", centre_local=(centre - origin) / unit, hull=(hull / unit).astype(np.float32), skull=(skull / unit).astype(np.float32), unit_m=unit
    )
    stats = {
        "hair_length_cm_max": float(length.max() * 100),
        "hair_length_cm_top": float(np.median(length[-6:]) * 100),
        "hair_length_cm_back": float(np.median(length[N_EL // 3 : 2 * N_EL // 3, N_AZ // 2 - 6 : N_AZ // 2 + 6]) * 100),
        "hair_length_cm_side": float(np.median(length[N_EL // 3 : 2 * N_EL // 3, N_AZ // 4 - 4 : N_AZ // 4 + 4]) * 100),
    }
    vis = (np.clip(length / max(length.max(), 1e-6), 0, 1) * 255).astype(np.uint8)
    cv2.imwrite(str(out_dir / "hair_length_debug.png"), cv2.resize(vis, (N_AZ * 6, N_EL * 6), interpolation=cv2.INTER_NEAREST))
    return stats


def main() -> None:
    a = sys.argv[1:]
    print(build_hair(a[0], a[1], float(a[2]), Path(a[3]), Path(a[4]), Path(a[5]), Path(a[6])))


if __name__ == "__main__":
    main()
