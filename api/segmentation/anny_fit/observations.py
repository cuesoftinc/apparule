"""What the fit sees of one photo: MediaPipe keypoints, the person mask as a distance field and its contour."""

from dataclasses import dataclass

import cv2
import numpy as np
import torch

from anny_fit.body import KEYPOINTS

MIN_COMPONENT = 0.02  # a mask blob smaller than this fraction of the largest is dropped
VIS_LOW, VIS_HIGH = 0.4, 0.8  # keypoint weight ramps from 0 at the low visibility to 1 at the high one
CONTOUR_POINTS = 360


@dataclass
class Observation:
    size: tuple[int, int]  # (width, height) in pixels
    keypoints: torch.Tensor  # (K, 2) pixels, in anny_fit.body.KEYPOINTS order
    weights: torch.Tensor  # (K,) visibility weight times the keypoint's own
    distance: torch.Tensor  # (H, W) pixels to the nearest person pixel, 0 on the person
    contour: torch.Tensor  # (M, 2) pixels on the mask's outer and inner boundaries
    stature_px: float  # the mask's height
    top: float  # row of the mask's top
    bottom: float  # row of the mask's bottom
    centre_x: float  # mean column of the mask
    area_px: float

    @property
    def mask_ok(self) -> bool:
        return self.area_px > 0 and self.stature_px > 0


def clean_mask(mask: np.ndarray) -> np.ndarray:
    """The person's blobs only: tiny islands dropped, small holes closed."""
    m = mask.astype(np.uint8)
    n, labels, stats, _ = cv2.connectedComponentsWithStats(m, connectivity=8)
    if n <= 1:
        return m.astype(bool)
    areas = stats[1:, cv2.CC_STAT_AREA]
    keep = [i + 1 for i, a in enumerate(areas) if a >= MIN_COMPONENT * areas.max()]
    return np.isin(labels, keep)


def contour_points(mask: np.ndarray, count: int = CONTOUR_POINTS) -> np.ndarray:
    contours, _ = cv2.findContours(mask.astype(np.uint8), cv2.RETR_CCOMP, cv2.CHAIN_APPROX_NONE)
    pts = np.concatenate([c[:, 0, :] for c in contours]).astype(np.float32) if contours else np.empty((0, 2), np.float32)
    if len(pts) > count:
        pts = pts[np.linspace(0, len(pts) - 1, count).astype(int)]
    return pts


def observe(landmarks: np.ndarray, mask: np.ndarray, size: tuple[int, int], dilate: float = 0.0) -> Observation:
    """landmarks: (33, 4) normalised x, y, z, visibility; mask: (H, W) bool; size: (width, height). `dilate` grows the mask by
    that fraction of its height (in whole pixels): the segmenter's edge sits a little inside the body's."""
    width, height = size
    mask = clean_mask(mask)
    rows0 = np.flatnonzero(mask.any(axis=1))
    k = int(round(dilate * (rows0[-1] - rows0[0] + 1))) if rows0.size else 0
    if k > 0:
        mask = cv2.dilate(mask.astype(np.uint8), cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * k + 1, 2 * k + 1))).astype(bool)
    rows = np.flatnonzero(mask.any(axis=1))
    if not rows.size:
        return Observation(size, torch.zeros(len(KEYPOINTS), 2), torch.zeros(len(KEYPOINTS)), torch.zeros(height, width), torch.zeros(0, 2), 0.0, 0.0, 0.0, 0.0, 0.0)
    kp = np.array([[landmarks[i, 0] * width, landmarks[i, 1] * height] for _, i, _ in KEYPOINTS], dtype=np.float32)
    vis = np.array([landmarks[i, 3] for _, i, _ in KEYPOINTS])
    w = np.clip((vis - VIS_LOW) / (VIS_HIGH - VIS_LOW), 0.0, 1.0) * np.array([k[2] for k in KEYPOINTS])
    dist = cv2.distanceTransform((~mask).astype(np.uint8), cv2.DIST_L2, 5).astype(np.float32)
    return Observation(
        size=size,
        keypoints=torch.from_numpy(kp),
        weights=torch.from_numpy(w.astype(np.float32)),
        distance=torch.from_numpy(dist),
        contour=torch.from_numpy(contour_points(mask)),
        stature_px=float(rows[-1] - rows[0] + 1),
        top=float(rows[0]),
        bottom=float(rows[-1]),
        centre_x=float(np.nonzero(mask)[1].mean()),
        area_px=float(mask.sum()),
    )


def from_detection(detection, dilate: float = 0.0) -> Observation:
    """The observation of a pose Detection (33 landmarks with x, y, z, visibility, and the person mask)."""
    marks = np.array([[m.x, m.y, m.z, m.visibility] for m in detection.landmarks], dtype=np.float32)
    return observe(marks, detection.mask, (detection.width, detection.height), dilate)
