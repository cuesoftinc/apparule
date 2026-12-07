"""The fitted body's outline drawn over a photo, to look at how well the fit agrees with the picture.

The mesh is posed with the refined arms and projected through the refined camera of that photo (anny_fit/refine.py). Nothing is taken from the truth."""

import cv2
import numpy as np
import torch

from anny_fit import camera as cam
from anny_fit.body import FitModel
from anny_fit.refine import Refinement
from anny_fit.tape import shape_kwargs


def project_view(model: FitModel, fit: Refinement, view: str, size: tuple[int, int]) -> tuple[np.ndarray, np.ndarray]:
    """Pixel coordinates (V, 2) of the fitted mesh in one photo's pose and camera, and the faces."""
    i = 0 if view == "front" else 1
    arms = torch.tensor(fit.arm_rotvec[i], dtype=torch.float32)[None, None]
    with torch.no_grad():
        out = model.forward(shape_kwargs(fit.shape), arms)
        v = out["vertices"]
        c = fit.cameras[view]
        vc = cam.ViewCamera(
            yaw=torch.tensor([np.radians(c["yaw_deg"])], dtype=torch.float32),
            ppx=torch.tensor([c["ppx"]], dtype=torch.float32),
            ppy=torch.tensor([c["ppy"]], dtype=torch.float32),
            distance=torch.tensor([c["distance_m"]], dtype=torch.float32),
            height=torch.tensor([c["height_m"]], dtype=torch.float32),
            pitch=torch.tensor([np.radians(c["pitch_deg"])], dtype=torch.float32),
            vfov=torch.tensor([np.radians(fit.vfov_deg)], dtype=torch.float32),
        )
        uv = cam.project(v, view, vc, v[..., 2].amin(-1), size)[0].numpy()
    return uv, model.faces


def silhouette(uv: np.ndarray, faces: np.ndarray, size: tuple[int, int]) -> np.ndarray:
    width, height = size
    m = np.zeros((height, width), np.uint8)
    tri = np.round(uv[faces] * 16).astype(np.int32)
    for t in tri:
        cv2.fillConvexPoly(m, t, 255, lineType=cv2.LINE_8, shift=4)
    return m > 0


GREEN = (60, 200, 90)  # BGR


def draw_outline(image: np.ndarray, sil: np.ndarray, colour=GREEN, thickness: int = 3) -> np.ndarray:
    out = image.copy()
    contours, _ = cv2.findContours(sil.astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    cv2.drawContours(out, contours, -1, colour, thickness, lineType=cv2.LINE_AA)
    return out


def overlap(sil: np.ndarray, mask: np.ndarray) -> float:
    """Intersection over union of the fitted silhouette and the person's mask."""
    union = (sil | mask).sum()
    return float((sil & mask).sum() / union) if union else 0.0
