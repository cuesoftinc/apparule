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
    "nylon": (0.78, 0.12, 0.7, 0.3),  # crisp and nearly matte: at 0.5 and a 0.3 sheen a dark coach jacket read as striped satin in the viewers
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
SMOOTH_PX = 9  # the window (pixels) over which a pixel's surroundings are measured
SMOOTH_SPREAD = 7.0  # grey levels: skin-range pixels with less variation than this around them are skin
STANDING_RATIO = 2.0  # a picture of a body is this many times taller than it is wide
PLAIN_SKIN_SHARE = 0.6  # less than this share of a standing figure's region left after the skin range: the cloth is in skin hues
NARROW_RATIO = 1.8
TORSO_CORE = 0.62  # the middle of the figure's width that the swatch is cut from
COLOUR_AGREE = 80.0  # a plain item's photo colour may sit this far (RGB) from the reading's before the reading's is kept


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


def _skin_of(rgb: np.ndarray, body: np.ndarray) -> np.ndarray:
    """The skin in the picture: pixels in the skin range that are also smooth. A print in skin hues (a kente's tan and mauve) has a pattern, so its pixels vary
    from their neighbours; a limb's do not. (A plain cloth in skin hues is read as skin, and the region falls back to the whole figure.)"""
    from scipy.ndimage import uniform_filter

    grey = rgb.astype(np.float32).mean(axis=-1)
    mean = uniform_filter(grey, SMOOTH_PX)
    spread = np.sqrt(np.maximum(uniform_filter(grey * grey, SMOOTH_PX) - mean * mean, 0.0))
    return _skin(rgb) & (spread < SMOOTH_SPREAD)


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


def _largest(mask: np.ndarray) -> np.ndarray:
    """The biggest connected piece of the mask: the figure, without the shadow or the prop that stands apart from it."""
    from scipy.ndimage import label

    parts, n = label(mask)
    if n < 2:
        return mask
    sizes = np.bincount(parts.ravel())
    sizes[0] = 0
    return parts == int(sizes.argmax())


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
    body = person if person is not None else _largest(_foreground(rgb))
    rows = np.where(body.any(axis=1))[0]
    if len(rows) == 0:
        return rgb, np.ones(body.shape, bool)
    top, span = rows[0], max(rows[-1] - rows[0], 1)
    cols = np.where(body.any(axis=0))[0]
    standing = person is not None or span > STANDING_RATIO * max(cols[-1] - cols[0], 1)  # a figure on its feet, not a flat-lay
    band = {"top": (0.18, 0.62), "bottom": (0.5, 0.95)}.get(role, (0.18, 0.9)) if standing else (0.0, 1.0)
    y = np.arange(body.shape[0])[:, None]
    inside = (y >= top + band[0] * span) & (y <= top + band[1] * span)
    if standing:
        inside = inside & _torso_columns(body, top, span)
    whole = _erode(body & inside, 3)
    cloth = _erode(body & inside & ~_skin_of(rgb, body), 3)
    if cloth.mean() < 0.01 or (standing and cloth.sum() < PLAIN_SKIN_SHARE * whole.sum()):
        cloth = whole  # nothing (or, on a figure whose limbs are cut away by position, most of it) is left after the skin range: a cloth in skin hues, the region as it is
    return rgb, cloth if cloth.any() else np.ones(body.shape, bool)


def _torso_columns(body: np.ndarray, top: int, span: int) -> np.ndarray:
    """The columns the torso and the skirt or legs fill, narrowed to their middle: the arms and hands hang beside them, and cloth in skin hues cannot be told
    from them by colour. A swatch cut from a window with a hand in it, mirrored 2 x 2, ran a stripe of hands down the 3D garment (staging 3418d664)."""
    lower = body[int(top + 0.5 * span) : int(top + 0.9 * span)]
    cols = np.where(lower.any(axis=0))[0] if lower.size else np.array([])
    if len(cols) == 0:
        return np.ones(body.shape, bool)
    centre, half = (cols[0] + cols[-1]) / 2, (cols[-1] - cols[0]) / 2
    x = np.arange(body.shape[1])[None, :]
    return np.abs(x - centre) <= TORSO_CORE * half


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


def _window(cloth: np.ndarray) -> tuple[int, int, int, int]:
    """(y0, y1, x0, x1) of the square-ish window with the most cloth in it (side: half the cloth's extent), so a tile is cut where the cloth is, not across a gap."""
    ys, xs = np.where(cloth)
    h = max(int((ys.max() - ys.min()) * 0.5), 8)
    narrow = (ys.max() - ys.min()) > NARROW_RATIO * max(xs.max() - xs.min(), 1)  # the middle of a standing figure: a window of half its width would be a postage stamp
    w = max(int((xs.max() - xs.min()) * (0.9 if narrow else 0.5)), 8)
    h = w = min(h, w, cloth.shape[0], cloth.shape[1])  # a square: the tile is laid on the cloth as one, and a tall strip stretched to it
    ii = np.pad(cloth.astype(np.int32).cumsum(0).cumsum(1), ((1, 0), (1, 0)))
    step = max(min(h, w) // 8, 1)
    best, at = -1, (0, 0)
    for y in range(0, cloth.shape[0] - h + 1, step):
        for x in range(0, cloth.shape[1] - w + 1, step):
            n = ii[y + h, x + w] - ii[y, x + w] - ii[y + h, x] + ii[y, x]
            if n > best:
                best, at = n, (y, x)
    return at[0], at[0] + h, at[1], at[1] + w


def _swatch(rgb: np.ndarray, cloth: np.ndarray) -> bytes:
    """A seamless tile cut from the printed cloth: its densest window, skin and backdrop pixels painted over with the cloth's mean, mirrored 2 x 2."""
    y0, y1, x0, x1 = _window(cloth)
    crop = rgb[y0:y1, x0:x1].copy()
    keep = cloth[y0:y1, x0:x1]
    if keep.any():
        crop[~keep] = crop[keep].mean(axis=0).astype(np.uint8)
    img = Image.fromarray(crop).resize((SWATCH_PX, SWATCH_PX), Image.LANCZOS)
    a = np.asarray(img)
    row = np.concatenate([a, a[:, ::-1]], axis=1)
    out = io.BytesIO()
    Image.fromarray(np.concatenate([row, row[::-1]], axis=0)).save(out, "JPEG", quality=88)
    return out.getvalue()


def _agree(centres: np.ndarray, share: np.ndarray, main: np.ndarray, reading_colour: str) -> np.ndarray:
    """The photo colour of a plain item, held to the reading's own: a backdrop or skin left in the sample can win the clustering (a flat-lay's wood table, a pink
    tan for dark grey wool). Only a sample in skin tones is doubted:
    the cluster nearest the reading's colour (with a tenth of the sample) is taken if close enough; if none is, the reading's colour is."""
    want = np.array([int(reading_colour[i : i + 2], 16) for i in (1, 3, 5)], dtype=np.float32)
    if float(np.linalg.norm(main - want)) <= COLOUR_AGREE or not bool(_skin(main.reshape(1, 1, 3))[0, 0]):
        return main  # near the reading's, or not a skin or table tone: the photo's colour stands (a dark jacket's lit grey is not for the reading's guess to lift)
    near = [i for i in range(len(centres)) if share[i] >= 0.1 and float(np.linalg.norm(centres[i] - want)) <= COLOUR_AGREE]
    if near:
        return centres[min(near, key=lambda i: float(np.linalg.norm(centres[i] - want)))]
    return want


def derive_material(image: Image.Image, fabric: object = None, printed: bool | None = None, role: str = "outfit", fallback_colour: str | None = None) -> dict:
    """The material of the item in the seller's photo: colour, fabric, surface numbers, and a base64 jpeg swatch when it is printed.

    A plain item keeps one colour (its dominant cluster); a printed one a swatch of its own cloth, so the print is the photo's.
    `printed` is the reading's say (None: decided from the photo)."""
    word = fabric_word(fabric)
    rough, sheen, sheen_rough, normal = SURFACES[word]
    rgb, cloth = garment_region(image, role)
    px = rgb[cloth]
    colour, swatch = fallback_colour or "#cccccc", None
    if len(px) >= 50:
        centres, share = _kmeans(px)
        order = np.argsort(-share)
        main = centres[order[0]]
        seen = len(order) > 1 and share[order[1]] >= PRINT_SHARE and float(np.linalg.norm(centres[order[1]] - main)) > PRINT_GAP
        if (bool(printed) or (printed is None and seen)) and cloth.sum() > 400:
            swatch = base64.b64encode(_swatch(rgb, cloth)).decode()
        elif fallback_colour and fallback_colour.startswith("#") and len(fallback_colour) == 7:
            main = _agree(centres, share, main, fallback_colour)  # only a plain item is held to the reading's colour: a print's own colours are the photo's
        colour = "#" + "".join(f"{min(255, max(0, int(round(c)))):02x}" for c in main)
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
