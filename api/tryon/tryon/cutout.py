"""A transparent cut-out of the person in a rendered portrait, so a client draws them on its own page ground with no backdrop.

MediaPipe's selfie segmenter (the model `api/segmentation` uses, copied beside the assets in the image) says which pixels are the person; its edge is eroded
a pixel and feathered so no halo of the old backdrop is left. A picture with no clear person in it is left as it is: the caller keeps the opaque picture.
"""

from __future__ import annotations

import io
import logging
from collections.abc import Callable
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

log = logging.getLogger("tryon.cutout")

MODEL = next((p for p in (Path(__file__).resolve().parents[1] / "assets" / "selfie_segmenter.tflite", Path(__file__).resolve().parents[2] / "segmentation" / "selfie_segmenter.tflite") if p.is_file()), None)
MIN_PERSON, MAX_PERSON = 0.05, 0.9  # the share of the picture a person plausibly fills


def person_mask(image: Image.Image, model_path: Path | str) -> np.ndarray:
    """The person's confidence per pixel, 0..1 (needs mediapipe)."""
    import mediapipe as mp
    from mediapipe.tasks import python as mpt
    from mediapipe.tasks.python import vision

    opts = vision.ImageSegmenterOptions(base_options=mpt.BaseOptions(model_asset_path=str(model_path)), output_confidence_masks=True)
    with vision.ImageSegmenter.create_from_options(opts) as segmenter:
        result = segmenter.segment(mp.Image(image_format=mp.ImageFormat.SRGB, data=np.ascontiguousarray(np.asarray(image.convert("RGB")))))
    return np.asarray(result.confidence_masks[0].numpy_view(), dtype=np.float32).reshape(image.height, image.width)


def alpha_from(mask: np.ndarray) -> np.ndarray | None:
    """The 8-bit alpha of a person mask: eroded one pixel, feathered, and None when no plausible person is in it."""
    share = float((mask > 0.5).mean())
    if not MIN_PERSON <= share <= MAX_PERSON:
        return None
    soft = Image.fromarray((np.clip(mask, 0, 1) * 255).astype(np.uint8), "L").filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(1.2))
    return (np.clip((np.asarray(soft, dtype=np.float32) / 255 - 0.35) / 0.4, 0, 1) * 255).astype(np.uint8)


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

        alpha = alpha_from(mask_of(image))
        if alpha is None:
            log.warning("cut-out skipped: no clear person in the picture")
            return None
        out = io.BytesIO()
        Image.merge("RGBA", (*image.split(), Image.fromarray(alpha, "L"))).save(out, format="PNG", optimize=True)
        return out.getvalue()
    except Exception as exc:  # noqa: BLE001
        log.warning("cut-out failed", extra={"error": type(exc).__name__})
        return None
