"""Where a garment's hem must be cut so it hangs just above the floor once it is on the body."""

from __future__ import annotations

import re

import numpy as np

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


LOWER_PANEL = re.compile(r"skirt|pant|leg|godet|level|wb|belt|waist", re.I)  # GarmentCode's panel names of the lower garment


def panel_of_each_vertex(verts: np.ndarray, labels: list[str], ring: list[int] | None = None) -> list[str]:
    """The panel each vertex belongs to: its own label, or for a seam vertex (whose label is its seam's) the label of the nearest vertex that has a panel's.

    The panels of a box mesh share their seam vertices, so the mesh is one piece and connectivity cannot tell the garments apart. The `ring` (the lower garment's top
    edge, held at the waist) belongs to the lower garment."""
    from scipy.spatial import cKDTree

    plain = np.array([not label.startswith("stitch") for label in labels])
    tree = cKDTree(verts[plain])
    names = np.array(labels, dtype=object)[plain]
    out = list(labels)
    for i in np.flatnonzero(~plain):
        out[i] = str(names[tree.query(verts[i])[1]])
    for i in ring or []:
        out[i] = "skirt_ring"
    return out


def lift_lower(verts: np.ndarray, panels: list[str], ring: list[int], waist: float) -> tuple[np.ndarray, float]:
    """(vertices, lift): the lower garment's vertices raised so its top ring (the vertices held at the waist) starts at `waist`, and the raise in cm.

    GarmentCode drafts the lower garment's top a few cm under the body's waist level and its own simulation pulls it up. A hem drafted to the floor would end that far above
    it, so the garment is drafted already where it is held."""
    if not ring or not any(LOWER_PANEL.search(p) for p in panels):
        return verts, 0.0
    lift = float(waist - verts[ring, 1].mean())
    lower = np.array([bool(LOWER_PANEL.search(p)) for p in panels])
    out = verts.copy()
    out[lower, 1] += lift
    return out, lift
