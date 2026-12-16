"""Which base piece of the Measure body a Try On garment leaves bare, so the body always wears something where the item sold does not.

The Measure body wears a grey fitted tee and mid-thigh shorts. The garment Try On draws is the item sold alone (the shopper's own clothes are not drawn), so a
top alone would stand on a bare body. The base layer is part of the body, never priced or selectable; the sold garment is drawn over it.

It is decided from where the draped cloth reaches on the body, not from `meta.upper` and `meta.bottom`: a dress cut as one top sets only `meta.upper`, and the
cloth's own extent is what the shopper sees.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

UPPER_COVERED = 0.72  # a garment reaching above this fraction of the body's height covers the chest (shoulders and neck are at 0.82 to 0.87)
SHORTS_HEM = 0.36  # the base shorts end at mid-thigh; a garment whose hem is below this covers them whole


@dataclass(frozen=True)
class BasePieces:
    tee: bool
    shorts: bool
    tee_to_waist: bool  # trousers or a skirt over the tee: it ends at the waist

    @property
    def names(self) -> frozenset[str]:
        return frozenset(n for n, on in (("tee", self.tee), ("shorts", self.shorts)) if on)


def base_pieces(cloth_v: np.ndarray, body_v: np.ndarray) -> BasePieces:
    """The base pieces to wear under the cloth (vertices as the fit has them, cm, y up; `body_v` the body it was draped on)."""
    floor, top = float(body_v[:, 1].min()), float(body_v[:, 1].max())
    height = max(top - floor, 1e-6)
    hem = (float(cloth_v[:, 1].min()) - floor) / height
    reach = (float(cloth_v[:, 1].max()) - floor) / height
    covers_upper = reach >= UPPER_COVERED
    covers_lower = hem <= SHORTS_HEM
    return BasePieces(tee=not covers_upper, shorts=not covers_lower, tee_to_waist=not covers_upper and hem < 0.62)
