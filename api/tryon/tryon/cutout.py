"""A transparent cut-out of the person in a rendered portrait, so a client draws them on its own page ground with no backdrop.

MediaPipe's selfie segmenter (the model `api/segmentation` uses, copied beside the assets in the image) says which pixels are the person. The mask is made solid,
the floor under the feet is dropped, the edge is eroded and feathered, and the colours of the edge ring are painted from just inside the person, so no halo of
the old backdrop is left. A picture with no clear person in it, or a fault, answers None: the worker tries once more and then fails the portrait,
never storing the opaque picture.
"""

from __future__ import annotations

import io
import logging
from collections.abc import Callable
from pathlib import Path

import numpy as np
from PIL import Image

log = logging.getLogger("tryon.cutout")

MODEL = next(
    (
        p
        for p in (Path(__file__).resolve().parents[1] / "assets" / "selfie_segmenter.tflite", Path(__file__).resolve().parents[2] / "segmentation" / "selfie_segmenter.tflite")
        if p.is_file()
    ),
    None,
)
MIN_PERSON, MAX_PERSON = 0.05, 0.9  # the share of the picture a person plausibly fills
ERODE_PX = 2  # the edge pixels mix the person with the old backdrop; they are cut away
FEATHER_PX = 1.0
INTERIOR_PX = 4  # colours within this of the edge are taken from inside the person
FEET_BAND = 0.10  # the lowest tenth of the person, where the floor and its shadow are
GREY_CHROMA = 22  # a pixel this grey in the feet band is floor, not skin


def person_mask(image: Image.Image, model_path: Path | str) -> np.ndarray:
    """The person's confidence per pixel, 0..1 (needs mediapipe)."""
    import mediapipe as mp
    from mediapipe.tasks import python as mpt
    from mediapipe.tasks.python import vision

    opts = vision.ImageSegmenterOptions(base_options=mpt.BaseOptions(model_asset_path=str(model_path)), output_confidence_masks=True)
    with vision.ImageSegmenter.create_from_options(opts) as segmenter:
        result = segmenter.segment(mp.Image(image_format=mp.ImageFormat.SRGB, data=np.ascontiguousarray(np.asarray(image.convert("RGB")))))
        mask = np.array(result.confidence_masks[0].numpy_view(), dtype=np.float32, copy=True)
    return mask.reshape(image.height, image.width)  # copied inside the block: the view points into memory the segmenter frees on close


def _people(mask: np.ndarray) -> np.ndarray | None:
    """The person as a solid region: holes filled, specks dropped; None when no plausible person is in the mask."""
    from scipy import ndimage as ndi

    solid = ndi.binary_fill_holes(mask > 0.5)
    share = float(solid.mean())
    if not MIN_PERSON <= share <= MAX_PERSON:
        return None
    labels, count = ndi.label(solid)
    sizes = ndi.sum(solid, labels, range(1, count + 1))
    keep = [i + 1 for i, n in enumerate(sizes) if n >= 0.05 * sizes.max()]  # the body and any hand the mask split off
    return np.isin(labels, keep)


def _without_floor(person: np.ndarray, rgb: np.ndarray) -> np.ndarray:
    """The person without the floor and its shadow under the feet: the grey, unsaturated pixels of the lowest tenth that lie below the person's
    lowest coloured pixel (a foot, a shoe) in their column. Grey clothing over the feet (the women's grey leggings) is above it and stays."""
    rows = np.flatnonzero(person.any(axis=1))
    top, bottom = rows[0], rows[-1]
    band = np.zeros_like(person)
    band[int(bottom - FEET_BAND * (bottom - top)) : bottom + 1] = True
    chroma = rgb.max(axis=2) - rgb.min(axis=2)
    grey = band & (chroma < GREY_CHROMA)
    coloured = person & band & ~grey
    row = np.arange(person.shape[0])[:, None]
    lowest = np.where(coloured, row, -1).max(axis=0)  # -1 in a column with nothing coloured: all its grey is floor
    return person & ~(grey & (row > lowest[None, :]))


def _inner_colours(rgb: np.ndarray, person: np.ndarray) -> np.ndarray:
    """The picture with the person's edge ring painted from just inside it, so no backdrop colour is left in the edge pixels."""
    from scipy import ndimage as ndi

    inside = ndi.binary_erosion(person, iterations=INTERIOR_PX).astype(np.float32)
    weight = ndi.gaussian_filter(inside, 3)
    painted = np.stack([ndi.gaussian_filter(rgb[:, :, c] * inside, 3) for c in range(3)], axis=2) / np.maximum(weight, 1e-4)[:, :, None]
    ring = (~ndi.binary_erosion(person, iterations=INTERIOR_PX)) & (weight > 1e-3)
    out = rgb.copy()
    out[ring] = painted[ring]
    return out


def refine(rgb: np.ndarray, mask: np.ndarray) -> tuple[np.ndarray, np.ndarray] | None:
    """(colours, 8-bit alpha) of the person in [rgb] (float, H x W x 3), or None when the mask holds no clear person."""
    from scipy import ndimage as ndi

    person = _people(mask)
    if person is None:
        return None
    person = _without_floor(person, rgb)
    person = ndi.binary_erosion(person, iterations=ERODE_PX)
    people = _people(person.astype(np.float32))  # specks the erosion and the floor cut left behind
    if people is None:
        return None
    soft = ndi.gaussian_filter(people.astype(np.float32), FEATHER_PX)
    alpha = (np.clip((soft - 0.3) / 0.5, 0, 1) * 255).astype(np.uint8)
    return _inner_colours(rgb, people), alpha


def cut_out(picture: bytes, mask_of: Callable[[Image.Image], np.ndarray] | None = None) -> bytes | None:
    """The picture as a PNG with the person on a transparent ground, or None when it cannot be cut out (no model, no person, a fault)."""
    try:
        image = Image.open(io.BytesIO(picture)).convert("RGB")
        if mask_of is None:
            if MODEL is None:
                log.warning("cut-out skipped: no segmenter model")
                return None

            def mask_of(im: Image.Image) -> np.ndarray:
                return person_mask(im, MODEL)

        refined = refine(np.asarray(image, dtype=np.float32), mask_of(image))
        if refined is None:
            log.warning("cut-out skipped: no clear person in the picture")
            return None
        colours, alpha = refined
        out = io.BytesIO()
        rgba = np.dstack([np.clip(colours, 0, 255).astype(np.uint8), alpha])
        Image.fromarray(rgba, "RGBA").save(out, format="PNG", optimize=True)
        return out.getvalue()
    except Exception as exc:  # noqa: BLE001
        log.warning("cut-out failed", extra={"error": type(exc).__name__})
        return None
