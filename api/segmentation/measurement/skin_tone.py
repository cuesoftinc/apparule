"""The skin tone of the person in the front photo, as one of the 3D body's eight tones (body3d.params.SKIN_TONES).

The body's default tone comes from here, so the 3D body agrees with the photo the shopper sees; a tone they pick still wins (api/common).

Where the skin is found: by the pose landmarks, never by a colour range. The two cheeks (between the outer eye corner and the mouth corner)
are sampled, the hands only when the face gives nothing. A skin-colour filter (YCbCr, HSV) is the wrong tool: deep skin in warm or dim light
reads as a grey-brown such as #504d44, which such a filter calls "not skin" and so leaves the shadow, the hair or the wall to decide (N331).

What is read: the pixels of the patches that lie on the person, trimmed to the middle of their lightness (a highlight, a shadow, a stray hair or
a beard edge drop out), the median in linear light, then CIELAB. The nearest tone is chosen mostly by lightness, which holds up under a warm or
cool light, and only lightly by chroma, which a coloured light moves. A photo with too few pixels, a patch mixing dark and light things, or a
colour far from every tone gives nothing, and the body keeps its default.
"""

import logging
from collections.abc import Sequence

import cv2
import numpy as np

from body3d.params import SKIN_TONES

log = logging.getLogger(__name__)

# Pose landmark indexes (MediaPipe BlazePose).
NOSE, LEFT_EYE_OUTER, RIGHT_EYE_OUTER, LEFT_EAR, RIGHT_EAR, MOUTH_LEFT, MOUTH_RIGHT = 0, 3, 6, 7, 8, 9, 10
LEFT_WRIST, RIGHT_WRIST, LEFT_INDEX, RIGHT_INDEX = 15, 16, 19, 20

MIN_VISIBILITY = 0.3
MIN_PIXELS = 120  # patch pixels on the person after trimming, below which a reading is not trusted
TRIM = (15.0, 85.0)  # percentiles of lightness kept
MAX_SPREAD = 22.0  # L* between the trimmed ends beyond which the patch mixes things (skin and hair, skin and glasses)
CHROMA_WEIGHT = 0.25  # a coloured light moves chroma far more than lightness
MAX_DISTANCE = 30.0  # weighted Lab distance to the nearest tone beyond which nothing is read


def _linear(srgb8: np.ndarray) -> np.ndarray:
    c = np.asarray(srgb8, dtype=np.float64) / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def _lab_of_linear(rgb: np.ndarray) -> np.ndarray:
    """CIELAB (D65) of linear sRGB rows."""
    m = np.array([[0.4124564, 0.3575761, 0.1804375], [0.2126729, 0.7151522, 0.0721750], [0.0193339, 0.1191920, 0.9503041]])
    xyz = rgb @ m.T / np.array([0.95047, 1.0, 1.08883])
    f = np.where(xyz > 216 / 24389, np.cbrt(xyz), (24389 / 27 * xyz + 16) / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], axis=-1)


TONE_NAMES = list(SKIN_TONES)
_TONE_LAB = _lab_of_linear(_linear(np.array([SKIN_TONES[n] for n in TONE_NAMES])))


def nearest_tone(lab: np.ndarray) -> tuple[str, float]:
    """The tone closest to a Lab colour and its weighted distance."""
    d = (_TONE_LAB[:, 0] - lab[0]) ** 2 + CHROMA_WEIGHT * ((_TONE_LAB[:, 1] - lab[1]) ** 2 + (_TONE_LAB[:, 2] - lab[2]) ** 2)
    i = int(np.argmin(d))
    return TONE_NAMES[i], float(np.sqrt(d[i]))


def _point(lm: Sequence, i: int, w: int, h: int) -> np.ndarray | None:
    p = lm[i]
    if p.visibility < MIN_VISIBILITY or not (0.0 <= p.x <= 1.0 and 0.0 <= p.y <= 1.0):
        return None
    return np.array([p.x * w, p.y * h])


def _patch(image_rgb: np.ndarray, mask: np.ndarray | None, centre: np.ndarray, radius: float) -> np.ndarray:
    """The pixels of a disc, on the person, as an (n, 3) array of sRGB 0-255."""
    h, w = image_rgb.shape[:2]
    r = max(int(round(radius)), 2)
    x0, x1 = max(int(centre[0]) - r, 0), min(int(centre[0]) + r + 1, w)
    y0, y1 = max(int(centre[1]) - r, 0), min(int(centre[1]) + r + 1, h)
    if x1 <= x0 or y1 <= y0:
        return np.empty((0, 3))
    yy, xx = np.mgrid[y0:y1, x0:x1]
    inside = (xx - centre[0]) ** 2 + (yy - centre[1]) ** 2 <= r * r
    if mask is not None:
        inside &= mask[y0:y1, x0:x1]
    return image_rgb[y0:y1, x0:x1][inside].astype(np.float64)


def _face_patches(lm: Sequence, w: int, h: int) -> list[tuple[np.ndarray, float]]:
    """(centre, radius) of each cheek in pixels."""
    nose = _point(lm, NOSE, w, h)
    ears = [_point(lm, LEFT_EAR, w, h), _point(lm, RIGHT_EAR, w, h)]
    eyes = [_point(lm, LEFT_EYE_OUTER, w, h), _point(lm, RIGHT_EYE_OUTER, w, h)]
    mouths = [_point(lm, MOUTH_LEFT, w, h), _point(lm, MOUTH_RIGHT, w, h)]
    if nose is None:
        return []
    if ears[0] is not None and ears[1] is not None:
        width = float(np.linalg.norm(ears[0] - ears[1]))
    elif eyes[0] is not None and eyes[1] is not None:
        width = 2.2 * float(np.linalg.norm(eyes[0] - eyes[1]))
    else:
        return []
    out = []
    for eye, mouth in zip(eyes, mouths, strict=True):
        if eye is None or mouth is None:
            continue
        centre = (eye + mouth) / 2
        centre = centre + 0.15 * (nose - centre)  # a little toward the nose: off the jaw line and the beard
        out.append((centre, 0.10 * width))
    return out


def _hand_patches(lm: Sequence, w: int, h: int) -> list[tuple[np.ndarray, float]]:
    out = []
    for wrist, index in ((LEFT_WRIST, LEFT_INDEX), (RIGHT_WRIST, RIGHT_INDEX)):
        a, b = _point(lm, wrist, w, h), _point(lm, index, w, h)
        if a is None or b is None:
            continue
        span = float(np.linalg.norm(a - b))
        if span >= 6:
            out.append(((a + b) / 2, 0.3 * span))
    return out


def _read(image_rgb: np.ndarray, mask: np.ndarray | None, patches: list[tuple[np.ndarray, float]]) -> np.ndarray | None:
    """The Lab colour of the pooled patches, or None when they are too few or mix things."""
    pixels = [p for p in (_patch(image_rgb, mask, c, r) for c, r in patches) if len(p)]
    if not pixels:
        return None
    lab = _lab_of_linear(_linear(np.concatenate(pixels)))
    lo, hi = np.percentile(lab[:, 0], TRIM)
    keep = (lab[:, 0] >= lo) & (lab[:, 0] <= hi)
    if keep.sum() < MIN_PIXELS or hi - lo > MAX_SPREAD:
        return None
    return np.median(lab[keep], axis=0)


def sample(image_bgr: np.ndarray, landmarks: Sequence, mask: np.ndarray | None) -> str | None:
    """The tone id of the person's skin in a decoded front photo, or None when it cannot be read with confidence."""
    if image_bgr is None or not len(landmarks):
        return None
    h, w = image_bgr.shape[:2]
    rgb = cv2.cvtColor(image_bgr, cv2.COLOR_BGR2RGB)
    for patches in (_face_patches(landmarks, w, h), _hand_patches(landmarks, w, h)):
        lab = _read(rgb, mask, patches) if patches else None
        if lab is None:
            continue
        tone, distance = nearest_tone(lab)
        if distance <= MAX_DISTANCE:
            return tone
    return None


def sample_safely(image_bgr: np.ndarray, landmarks: Sequence, mask: np.ndarray | None) -> str | None:
    """`sample`, that never fails a capture: a reading that errors is no reading."""
    try:
        return sample(image_bgr, landmarks, mask)
    except Exception:
        log.warning("skin tone not read", extra={"step": "skin_tone"}, exc_info=True)
        return None
