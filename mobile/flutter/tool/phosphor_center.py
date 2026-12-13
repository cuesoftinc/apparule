"""Centres every Phosphor glyph on the em box by the centre of its ink mass,
in place, so an icon looks centred in the round disc or button that holds it.
The box of the ink is not enough: a play triangle, a heart, a bell or a lock
has its weight to one side, and sits visibly off centre when only its box is
centred. Run after phosphor_round.py. The four chevrons keep their optical
weight toward the point. Needs fonttools and pillow.

  python3 tool/phosphor_center.py assets/fonts/PhosphorRound.ttf assets/fonts/PhosphorFill.ttf
"""
import sys

import numpy as np
from fontTools.ttLib import TTFont
from PIL import ImageFont

CHEVRONS = {0xE138, 0xE13A, 0xE136, 0xE13C}
CENTRE_X, CENTRE_Y = 512, 439


def ink_centroid(face, code):
    """Centre of the ink mass in font units (y up from the baseline)."""
    mask, (ox, oy) = face.getmask2(chr(code), mode="L", anchor="ls")
    w, h = mask.size
    weights = np.asarray(mask, dtype=float).reshape(h, w)
    total = weights.sum()
    if total == 0:
        return None
    ys, xs = np.mgrid[0:h, 0:w]
    return (
        ox + ((weights * (xs + 0.5)).sum() / total),
        -(oy + ((weights * (ys + 0.5)).sum() / total)),
    )


for path in sys.argv[1:]:
    font = TTFont(path)
    glyf = font["glyf"]
    face = ImageFont.truetype(path, font["head"].unitsPerEm)
    for code, name in font.getBestCmap().items():
        glyph = glyf[name]
        if glyph.numberOfContours == 0 or glyph.isComposite():
            continue
        if code not in CHEVRONS:
            centroid = ink_centroid(face, code)
            if centroid is not None:
                glyph.coordinates.translate(
                    (
                        round(CENTRE_X - centroid[0]),
                        round(CENTRE_Y - centroid[1]),
                    )
                )
        glyph.recalcBounds(glyf)
        font["hmtx"][name] = (font["hmtx"][name][0], glyph.xMin)
    font.save(path)
