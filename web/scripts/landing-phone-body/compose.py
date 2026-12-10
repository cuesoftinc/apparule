"""Lay the chosen model's three body renders into the Your 3D Body phone stills (public/landing/phone-body-<theme>.w411|w822.webp).

usage: compose.py LANDING_DIR FRONT.jpg SIDE.jpg BACK.jpg   (renders from api/segmentation/body3d, wearing the measurement rings)
Reads the w822 stills, replaces the front tile and the Side and Back thumbnails, redraws the leader lines inside the tile, writes both widths.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

landing, front, side, back = Path(sys.argv[1]), *map(Image.open, sys.argv[2:5])
TILE = (91, 445, 490, 1098)
THUMBS = {"side": (523, 934, 617, 1068), "back": (636, 934, 730, 1068)}
RING_Y = {"chest": 357 / 1340, "waist": 537 / 1340, "hip": 689 / 1340}  # rings in the front render, as a share of its height
LEADERS = {"chest": (312, 582), "waist": (362, 781), "hip": (377, 870)}  # elbow x and label y of each leader, in the 822 still
LINE = {"light": (163, 151, 224), "dark": (114, 113, 163)}
SCALE = 4
FIT = 0.884  # the figure fills this share of the tile height, as the picture it replaces did


def cover(img: Image.Image, w: int, h: int) -> Image.Image:
    k = max(w / img.width, h / img.height)
    img = img.resize((round(img.width * k), round(img.height * k)), Image.LANCZOS)
    x, y = (img.width - w) // 2, (img.height - h) // 2
    return img.crop((x, y, x + w, y + h))


def fitted(img: Image.Image, w: int, h: int) -> Image.Image:
    """The render at FIT of the tile, its studio ground carried out to the tile edges."""
    k = FIT * h / img.height
    small = img.resize((round(img.width * k), round(img.height * k)), Image.LANCZOS).convert("RGB")
    left, top = (w - small.width) // 2, (h - small.height) // 2
    pad = np.pad(np.asarray(small), ((top, h - small.height - top), (left, w - small.width - left), (0, 0)), mode="edge")
    ground = Image.fromarray(pad).filter(ImageFilter.GaussianBlur(24))
    mask = Image.new("L", small.size, 0)
    ImageDraw.Draw(mask).rectangle((3, 3, small.width - 4, small.height - 4), fill=255)
    ground.paste(small, (left, top), mask.filter(ImageFilter.GaussianBlur(2)))
    return ground


def rounded(img: Image.Image, radius: int) -> Image.Image:
    big = Image.new("L", (img.width * SCALE, img.height * SCALE), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), radius * SCALE, fill=255)
    out = img.convert("RGBA")
    out.putalpha(big.resize(img.size, Image.LANCZOS))
    return out


for theme in ("light", "dark"):
    still = Image.open(landing / f"phone-body-{theme}.w822.webp").convert("RGBA")
    x0, y0, x1, y1 = TILE
    still.alpha_composite(rounded(fitted(front, x1 - x0, y1 - y0), 24), (x0, y0))
    for name, (a, b, c, d) in THUMBS.items():
        still.alpha_composite(rounded(cover(side if name == "side" else back, c - a, d - b), 12), (a, b))
    draw = ImageDraw.Draw(still)
    for ring, (ex, ly) in LEADERS.items():
        ry = round(y0 + (1 - FIT) / 2 * (y1 - y0) + RING_Y[ring] * FIT * (y1 - y0))
        draw.line((ex, ry, ex, ly), fill=LINE[theme], width=3)
        draw.line((ex, ly, x1, ly), fill=LINE[theme], width=3)
    still.save(landing / f"phone-body-{theme}.w822.webp", quality=86, alpha_quality=100)
    still.resize((411, round(still.height * 411 / 822)), Image.LANCZOS).save(landing / f"phone-body-{theme}.w411.webp", quality=86, alpha_quality=100)
    print(theme, "written")
