"""What the pattern cannot draw, painted on the garment as the reading reports it: a front placket and its buttons, a zip, a hem band, pockets.

GarmentCode has no such parts, so the design reading lists them (`details`) and they are baked into a texture laid on the cloth: a grey-scale atlas that multiplies
the material's colour, so the colour chips still recolour the garment and the stitching stays visible in any colour. The atlas has a front half and a back half;
the mesh is cut along its sides (each triangle takes the half it faces, its vertices doubled where the halves meet, positions and normals unchanged), so no
triangle smears across the atlas. Positions are drawn from the cloth's own shape: the opening runs from the highest point of the centre front to its lowest, the hem
band sits on the lowest cloth, the pockets at hip height.
"""

from __future__ import annotations

import io

import numpy as np
from PIL import Image, ImageDraw

HALF_PX = 1024  # each half of the atlas: its width in pixels (the height is the same)
PAINTED = ("zip", "buttons", "placket", "hem_band", "pockets")  # the details this draws; drawstring, embroidery and hood_cord are only reported
BODY_TOP_M = 1.10  # cloth reaching higher than this (metres above the floor) covers the upper body: its opening runs to the hem; lower, it is a fly


def split_halves(verts: np.ndarray, faces: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """(vertices, faces, normals, half) with the triangles that face front first-half and the rest second-half; `half` is 0 or 1 per new vertex."""
    zmid = float(np.median(verts[:, 2]))
    front = verts[faces][:, :, 2].mean(axis=1) >= zmid
    out_v, out_n, out_f, out_h, base = [], [], [], [], 0
    for half, sel in ((0, front), (1, ~front)):
        tri = faces[sel]
        used, inv = np.unique(tri, return_inverse=True)
        out_v.append(verts[used])
        out_n.append(normals[used])
        out_f.append(inv.reshape(-1, 3) + base)
        out_h.append(np.full(len(used), half))
        base += len(used)
    return np.concatenate(out_v), np.concatenate(out_f).astype(np.uint32), np.concatenate(out_n), np.concatenate(out_h)


def layout(verts: np.ndarray) -> dict:
    """Where the cloth is: its centre line, its opening's top and bottom, its lowest point, all in metres."""
    cx = float((verts[:, 0].min() + verts[:, 0].max()) / 2)
    centre = verts[np.abs(verts[:, 0] - cx) < 0.12]
    top = float(centre[:, 1].max()) if len(centre) else float(verts[:, 1].max())
    low = float(centre[:, 1].min()) if len(centre) else float(verts[:, 1].min())
    return {
        "cx": cx,
        "top": top,
        "centre_low": low,
        "low": float(verts[:, 1].min()),
        "x": (float(verts[:, 0].min()), float(verts[:, 0].max())),
        "y": (float(verts[:, 1].min()), float(verts[:, 1].max())),
    }


def atlas(verts: np.ndarray, details: list[str]) -> tuple[bytes, dict]:
    """(png, layout): the multiplier atlas for `details`, white where the cloth is plain. Front half at the left, back half at the right."""
    lay = layout(verts)
    (x0, x1), (y0, y1) = lay["x"], lay["y"]
    w, h = HALF_PX, HALF_PX
    img = Image.new("L", (2 * w, h), 255)
    draw = ImageDraw.Draw(img)

    def px(x: float, y: float, half: int = 0) -> tuple[float, float]:
        return half * w + (x - x0) / (x1 - x0) * (w - 1), (1.0 - (y - y0) / (y1 - y0)) * (h - 1)

    def box(xa: float, ya: float, xb: float, yb: float, value: int, half: int = 0) -> None:
        (ax, ay), (bx, by) = px(xa, ya, half), px(xb, yb, half)
        draw.rectangle([min(ax, bx), min(ay, by), max(ax, bx), max(ay, by)], fill=value)

    def disc(x: float, y: float, r: float, value: int) -> None:
        (cx, cy), (ex, ey) = px(x, y), px(x + r, y + r)
        rx, ry = abs(ex - cx), abs(ey - cy)
        draw.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=value)

    cx = lay["cx"]
    upper = lay["top"] > BODY_TOP_M
    open_top = lay["top"]
    open_low = lay["centre_low"] if upper else lay["top"] - 0.14
    if {"placket", "buttons"} & set(details):
        box(cx - 0.017, open_top, cx + 0.017, open_low, 232)
        for s in (-1, 1):  # the stitched edges
            box(cx + s * 0.017 - 0.0007, open_top, cx + s * 0.017 + 0.0007, open_low, 178)
    if "buttons" in details:
        n = max(int((open_top - open_low) / 0.09), 2)
        for i in range(n):
            y = open_top - 0.045 - i * (open_top - open_low - 0.06) / max(n - 1, 1)
            disc(cx, y, 0.0105, 120)
            disc(cx, y, 0.0072, 70)
    if "zip" in details:
        box(cx - 0.0035, open_top, cx + 0.0035, open_low, 90)
        for i in range(int((open_top - open_low) / 0.012)):  # the teeth
            y = open_top - i * 0.012
            box(cx - 0.0075, y, cx + 0.0075, y - 0.003, 160)
        box(cx - 0.007, open_top - 0.003, cx + 0.007, open_top - 0.035, 60)  # the pull
    if "hem_band" in details:
        for half in (0, 1):
            box(x0, lay["low"] + 0.045, x1, lay["low"], 236, half)
            box(x0, lay["low"] + 0.046, x1, lay["low"] + 0.0437, 175, half)
    if "pockets" in details and upper:
        hip = open_low + 0.30 * (open_top - open_low)
        for s in (-1, 1):  # a slanted welt each side, mouth tilted toward the front
            (ax, ay), (bx, by) = px(cx + s * 0.205, hip + 0.07), px(cx + s * 0.165, hip - 0.07)
            draw.line([ax, ay, bx, by], fill=70, width=5)
            draw.line([ax + 4 * s, ay, bx + 4 * s, by], fill=190, width=3)
    out = io.BytesIO()
    img.convert("RGB").save(out, "PNG", optimize=True)
    return out.getvalue(), lay


def uv_for(verts: np.ndarray, half: np.ndarray, lay: dict) -> np.ndarray:
    """Atlas coordinates of each vertex: across the cloth's width and up its height, in its own half."""
    (x0, x1), (y0, y1) = lay["x"], lay["y"]
    u = (verts[:, 0] - x0) / (x1 - x0) * (HALF_PX - 1) / (2 * HALF_PX) + half * 0.5 + 0.5 / (2 * HALF_PX)
    v = 1.0 - (verts[:, 1] - y0) / (y1 - y0) * (HALF_PX - 1) / HALF_PX - 0.5 / HALF_PX
    return np.stack([u, v], axis=1).astype(np.float32)


def painted(details: object) -> list[str]:
    """The reading's `details` that this draws, in the order given."""
    return [d for d in details if d in PAINTED] if isinstance(details, list) else []
