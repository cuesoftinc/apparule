"""Stage 0 of the character fit: a flat render of the stock head, so a face-landmark model can find the same features on it as on the photos.

    python -m body3d.tools.character_prep PRESET HEIGHT_CM OUT.png

Rasterised on the GPU (`gpuraster.py`); the picture is shaded skin colour with dark irises, front on, 1000 px square.
"""

from __future__ import annotations

import sys

import cv2
import numpy as np

from ..body import build_geometry, vertex_normals
from ..params import PRESETS
from ..refine import refine_head
from .character_fit import CG_SIZE, CG_VIEW, cg_camera, eye_centre_of
from .gpuraster import rasterise


def render(preset: str, height_cm: float) -> np.ndarray:
    geom = refine_head(build_geometry(PRESETS[preset], height_cm))
    eye = eye_centre_of(geom)
    cam = cg_camera(eye)
    keep = geom.part != 2
    faces = geom.faces[keep]
    part = geom.part[keep]
    xy, z = cam.project(geom.vertices)
    tid, bary, _ = rasterise(xy, z, faces, (CG_SIZE, CG_SIZE), stage="CG head render")
    normals = vertex_normals(geom.vertices, faces)
    hit = tid >= 0
    t = tid[hit]
    nrm = np.einsum("ij,ijk->ik", bary[hit], normals[faces[t]])
    nrm /= np.linalg.norm(nrm, axis=1, keepdims=True)
    light = np.array([0.2, 0.4, 1.0])
    light /= np.linalg.norm(light)
    shade = 0.30 + 0.85 * np.clip(nrm @ light, 0, 1)
    img = np.zeros((CG_SIZE, CG_SIZE, 3), np.float32) + 0.82
    colour = np.tile(np.array([0.55, 0.40, 0.32], np.float32), (len(t), 1)) * shade[:, None]
    eyeball = part[t] == 1
    colour[eyeball] = np.array([0.9, 0.88, 0.86]) * shade[eyeball][:, None]
    img[hit] = colour
    ids = np.unique(geom.faces[geom.part == 1])
    for side in (1, -1):
        pts = geom.vertices[ids]
        pts = pts[pts[:, 0] * side > 0]
        c = pts.mean(axis=0)
        c[2] = pts[:, 2].max()
        px, _ = cam.project(c[None])
        cv2.circle(img, (int(px[0, 0]), int(px[0, 1])), int(0.0058 * CG_VIEW), (0.13, 0.07, 0.05), -1)
    return (np.clip(img, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)[:, :, ::-1]


def main() -> None:
    cv2.imwrite(sys.argv[3], render(sys.argv[1], float(sys.argv[2])))


if __name__ == "__main__":
    main()
