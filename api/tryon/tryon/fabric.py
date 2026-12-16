"""The garment's material as pictured: its colour and print from the seller's photo, its fabric from the listing.

The garment region of the photo is found (the person's mask without skin, else the picture without its backdrop), then a plain item gets its dominant colour and a
printed one a seamless swatch cut from its own cloth. The fabric word (the design reading's, read from the caption and the photo) picks the surface: nylon crisp
with a slight sheen, cotton matte, wax matte with a print. The numbers of the first six are the viewers' fabric presets' own (web try-on-options.ts, the app's
FabricPreset), so a fabric looks the same whether it is a chip or read from the item.
"""

from __future__ import annotations

import base64
import io
from pathlib import Path

import numpy as np
from PIL import Image

# fabric word -> roughness, sheen, sheen roughness, normal scale
SURFACES: dict[str, tuple[float, float, float, float]] = {
    "cotton": (0.85, 0.1, 0.8, 0.6),
    "satin": (0.28, 0.9, 0.3, 0.1),
    "velvet": (0.95, 1.0, 0.5, 0.8),
    "lace": (0.7, 0.2, 0.7, 1.6),
    "linen": (0.9, 0.05, 0.9, 1.2),
    "wax": (0.78, 0.15, 0.7, 0.9),
    "nylon": (0.5, 0.3, 0.4, 0.3),  # crisp, a slight sheen
    "denim": (0.9, 0.1, 0.8, 1.0),
    "wool": (0.95, 0.25, 0.9, 1.0),
    "knit": (0.92, 0.2, 0.85, 1.1),
    "leather": (0.45, 0.2, 0.5, 0.5),
    "silk": (0.32, 0.8, 0.35, 0.1),
    "chiffon": (0.6, 0.3, 0.6, 0.2),
}
FABRICS = tuple(SURFACES)
ALIASES = {
    "polyester": "nylon",
    "ripstop": "nylon",
    "taffeta": "nylon",
    "windbreaker": "nylon",
    "poplin": "cotton",
    "twill": "cotton",
    "jersey": "cotton",
    "corduroy": "cotton",
    "ankara": "wax",
    "kitenge": "wax",
    "adire": "wax",
    "aso oke": "wax",
    "brocade": "satin",
    "organza": "chiffon",
    "tulle": "chiffon",
    "fleece": "knit",
    "cashmere": "wool",
    "tweed": "wool",
    "suede": "leather",
}
MAX_SIDE = 512
SWATCH_PX = 256
TILE_CM = 36.0  # the mirrored 2 x 2 swatch covers this much cloth
PRINT_SHARE = 0.12  # a second colour on this share of the garment, well apart from the first, is a print
PRINT_GAP = 60.0  # RGB distance between the two colours


def fabric_word(raw: object) -> str:
    """One of FABRICS from the reading's fabric word (a synonym is mapped), else cotton."""
    word = " ".join(str(raw or "").lower().split())
    if word in SURFACES:
        return word
    for key, name in ALIASES.items():
        if key in word:
            return name
    return next((f for f in FABRICS if f in word), "cotton")


def _skin(rgb: np.ndarray) -> np.ndarray:
    """Pixels in the skin range of YCbCr."""
    r, g, b = (rgb[..., i].astype(np.float32) for i in range(3))
    cb = 128 - 0.168736 * r - 0.331264 * g + 0.5 * b
    cr = 128 + 0.5 * r - 0.418688 * g - 0.081312 * b
    return (cb > 77) & (cb < 127) & (cr > 133) & (cr < 173) & (r > 60)


def _person(image: Image.Image) -> np.ndarray | None:
    try:
        from .cutout import MODEL, person_mask

        if MODEL is None:
            return None
        mask = person_mask(image, MODEL) > 0.5
        return mask if 0.05 < mask.mean() < 0.95 else None
    except Exception:  # noqa: BLE001  no segmenter here: the backdrop fallback is used
        return None


def _foreground(rgb: np.ndarray) -> np.ndarray:
    """The picture without its backdrop: pixels far from the colour the border is made of."""
    border = np.concatenate([rgb[:4].reshape(-1, 3), rgb[-4:].reshape(-1, 3), rgb[:, :4].reshape(-1, 3), rgb[:, -4:].reshape(-1, 3)]).astype(np.float32)
    ground = np.median(border, axis=0)
    return np.linalg.norm(rgb.astype(np.float32) - ground, axis=-1) > 28


def _erode(mask: np.ndarray, px: int) -> np.ndarray:
    for _ in range(px):
        out = mask.copy()
        out[1:-1, 1:-1] &= mask[:-2, 1:-1] & mask[2:, 1:-1] & mask[1:-1, :-2] & mask[1:-1, 2:]
        mask = out
    return mask


def garment_region(image: Image.Image, role: str) -> tuple[np.ndarray, np.ndarray]:
    """(the picture as an array, the mask of the sold garment's cloth in it); `role` is top, bottom or outfit."""
    image = image.convert("RGB")
    image.thumbnail((MAX_SIDE, MAX_SIDE))
    rgb = np.asarray(image)
    person = _person(image)
    body = person if person is not None else _foreground(rgb)
    rows = np.where(body.any(axis=1))[0]
    if len(rows) == 0:
        return rgb, np.ones(body.shape, bool)
    top, span = rows[0], max(rows[-1] - rows[0], 1)
    band = {"top": (0.18, 0.62), "bottom": (0.5, 0.95)}.get(role, (0.18, 0.9)) if person is not None else (0.0, 1.0)
    y = np.arange(body.shape[0])[:, None]
    inside = (y >= top + band[0] * span) & (y <= top + band[1] * span)
    cloth = _erode(body & inside & ~_skin(rgb), 3)
    if cloth.mean() < 0.01:  # nothing left after the skin range: the whole region, edge trimmed
        cloth = _erode(body & inside, 3)
    return rgb, cloth if cloth.any() else np.ones(body.shape, bool)


def _kmeans(px: np.ndarray, k: int = 4, rounds: int = 8) -> tuple[np.ndarray, np.ndarray]:
    rng = np.random.default_rng(1)
    pts = px[rng.choice(len(px), size=min(len(px), 4000), replace=False)].astype(np.float32)
    centres = pts[rng.choice(len(pts), size=min(k, len(pts)), replace=False)]
    for _ in range(rounds):
        label = np.argmin(((pts[:, None] - centres[None]) ** 2).sum(-1), axis=1)
        for i in range(len(centres)):
            if (label == i).any():
                centres[i] = pts[label == i].mean(axis=0)
    label = np.argmin(((pts[:, None] - centres[None]) ** 2).sum(-1), axis=1)
    return centres, np.bincount(label, minlength=len(centres)) / len(pts)


def _swatch(rgb: np.ndarray, cloth: np.ndarray) -> bytes:
    """A seamless tile cut from the printed cloth: the middle of its extent, mirrored 2 x 2."""
    ys, xs = np.where(cloth)
    y0, y1 = int(np.percentile(ys, 20)), int(np.percentile(ys, 80))
    x0, x1 = int(np.percentile(xs, 25)), int(np.percentile(xs, 75))
    crop = Image.fromarray(rgb[y0 : max(y1, y0 + 8), x0 : max(x1, x0 + 8)]).resize((SWATCH_PX, SWATCH_PX), Image.LANCZOS)
    a = np.asarray(crop)
    row = np.concatenate([a, a[:, ::-1]], axis=1)
    out = io.BytesIO()
    Image.fromarray(np.concatenate([row, row[::-1]], axis=0)).save(out, "JPEG", quality=88)
    return out.getvalue()


def derive_material(image: Image.Image, fabric: object = None, printed: bool | None = None, role: str = "outfit", fallback_colour: str = "#cccccc") -> dict:
    """The material of the item in the seller's photo: colour, fabric, surface numbers, and a base64 jpeg swatch when it is printed.

    A plain item keeps one colour (its dominant cluster); a printed one a swatch of its own cloth, so the print is the photo's.
    `printed` is the reading's say (None: decided from the photo)."""
    word = fabric_word(fabric)
    rough, sheen, sheen_rough, normal = SURFACES[word]
    rgb, cloth = garment_region(image, role)
    px = rgb[cloth]
    colour, swatch = fallback_colour, None
    if len(px) >= 50:
        centres, share = _kmeans(px)
        order = np.argsort(-share)
        main = centres[order[0]]
        colour = "#" + "".join(f"{min(255, max(0, int(round(c)))):02x}" for c in main)
        seen = len(order) > 1 and share[order[1]] >= PRINT_SHARE and float(np.linalg.norm(centres[order[1]] - main)) > PRINT_GAP
        if (bool(printed) or (printed is None and seen)) and cloth.sum() > 400:
            swatch = base64.b64encode(_swatch(rgb, cloth)).decode()
    return {
        "colour": colour,
        "fabric": word,
        "roughness": rough,
        "sheen": sheen,
        "sheen_roughness": sheen_rough,
        "normal_scale": normal,
        "printed": swatch is not None,
        "tile_cm": TILE_CM,
        "swatch": swatch,
    }


def material_from_files(images: list[Path], fabric: object, printed: bool | None, role: str, fallback_colour: str) -> dict | None:
    """The material from the first readable picture; None when none can be read (the reading's flat colour is used)."""
    for path in images:
        try:
            with Image.open(path) as img:
                return derive_material(img, fabric, printed, role, fallback_colour)
        except Exception:  # noqa: BLE001  a picture that cannot be read leaves the reading's colour
            continue
    return None
