"""Where a garment's hem must be cut so it hangs just above the floor once it is on the body."""

from __future__ import annotations

TOLERANCE = 1.0  # cm: a hem within this of its wanted height is left alone
MAX_PASSES = 3


def corrected_floor(floor: float, hem_gap: float, lowest: float) -> float | None:
    """The floor length to draft for when the box mesh's lowest point (`lowest`, cm above the soles) is not `hem_gap` above the floor.

    GarmentCode measures a garment from its top edge, which sits above the body's own neck height, and a hem can hang lower at its sides than at its middle,
    so the drafted length reaches below the floor. Drafting `floor` less the miss puts the lowest point where it is wanted; None when it already is.
    """
    miss = hem_gap - lowest
    if abs(miss) <= TOLERANCE:
        return None
    return floor - miss
