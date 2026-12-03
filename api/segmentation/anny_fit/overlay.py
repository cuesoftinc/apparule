"""The fitted body's outline drawn over a photo, to look at how well the fit agrees with the picture.

The mesh is posed (the front photo's arm angle from the landmarks, a typical 8 degrees on the side view, where the arms are not visible) and projected
with a phone-like pinhole camera (benchmark/synth/render.py's field of view and height) placed so the body's height matches the person's mask
height and its centre line matches the body's centre in the picture. Nothing is taken from the truth.
"""

import cv2
import numpy as np

from benchmark.synth.render import Look, camera, outward_faces

SIDE_ARM_DEG = 8.0
GREEN = (60, 200, 90)  # BGR


def _project(vertices: np.ndarray, faces: np.ndarray, view: str, size: tuple[int, int], fill: float, shift: tuple[float, float]) -> np.ndarray:
    width, height = size
    cam = camera(vertices, view, Look(fill=fill, shift=shift), size)
    px, py, _ = cam.project(vertices)
    canvas = np.zeros((height, width), dtype=np.uint8)
    tri = np.round(np.stack([px[faces], py[faces]], axis=2) * 16).astype(np.int32)
    for t in tri:
        cv2.fillConvexPoly(canvas, t, 255, lineType=cv2.LINE_8, shift=4)
    return canvas > 0


def silhouette(vertices: np.ndarray, faces: np.ndarray, view: str, mask: np.ndarray, rounds: int = 4) -> np.ndarray:
    """The fitted body's silhouette in the photo's frame (bool). The camera's distance and shift are adjusted until the silhouette's
    top, bottom and horizontal centre match the person's mask (a few rounds are enough: it is nearly linear)."""
    height, width = mask.shape
    faces = outward_faces(vertices, faces)
    rows = np.flatnonzero(mask.any(axis=1))
    top, bottom = float(rows[0]), float(rows[-1])
    centre_x = float(np.flatnonzero(mask.any(axis=0)).mean())
    fill, shift = (bottom - top + 1) / height, [0.0, ((top + bottom) / 2 - height / 2) / height]
    sil = _project(vertices, faces, view, (width, height), fill, (shift[0], shift[1]))
    for _ in range(rounds):
        if not sil.any():
            break
        r = np.flatnonzero(sil.any(axis=1))
        fill *= (bottom - top + 1) / (r[-1] - r[0] + 1)
        shift[1] += ((top + bottom) / 2 - (r[0] + r[-1]) / 2) / height
        shift[0] += (centre_x - np.flatnonzero(sil.any(axis=0)).mean()) / width
        sil = _project(vertices, faces, view, (width, height), fill, (shift[0], shift[1]))
    return sil


def draw_outline(photo: np.ndarray, sil: np.ndarray, colour: tuple[int, int, int] = GREEN, thickness: int = 3) -> np.ndarray:
    out = photo.copy()
    contours, _ = cv2.findContours(sil.astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    cv2.drawContours(out, contours, -1, colour, thickness, lineType=cv2.LINE_AA)
    return out


def overlap(sil: np.ndarray, mask: np.ndarray) -> float:
    """Intersection over union of the fitted silhouette and the person's mask."""
    union = (sil | mask).sum()
    return float((sil & mask).sum() / union) if union else 0.0
