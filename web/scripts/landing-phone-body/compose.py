"""Lay the chosen model's three body renders into the Your 3D Body phone stills (public/landing/phone-body-<theme>.w411|w822.webp).

usage: compose.py LANDING_DIR FRONT.jpg SIDE.jpg BACK.jpg FRONT.json   (renders and the ring anchors from api/segmentation/body3d/tools/render_blender.py)
Reads the w822 stills, replaces the front tile and the Side and Back thumbnails, redraws the leader lines inside the tile
from the anchors (where each ring meets the body's outline in the front render), writes both widths.
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

landing, front, side, back = Path(sys.argv[1]), *map(Image.open, sys.argv[2:5])
ANCHORS = json.loads(Path(sys.argv[5]).read_text())["anchors"]
TILE = (91, 445, 490, 1098)
THUMBS = {"side": (523, 934, 617, 1068), "back": (636, 934, 730, 1068)}
LABEL_Y = {"chest": 582, "waist": 781, "hip": 870}  # height of each read-out's line in the 822 still
GAP = 24  # how far right of its ring each leader turns, and between two turns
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
    fit_w, fit_h = round(front.width * FIT * (y1 - y0) / front.height), round(FIT * (y1 - y0))
    left, top = x0 + (x1 - x0 - fit_w) // 2, y0 + ((y1 - y0) - fit_h) // 2
    turn = -1e9
    for ring in ("hip", "waist", "chest"):  # lowest first, so each line turns right of the one below
        u, v = ANCHORS[ring]
        sx, sy = round(left + u * fit_w), round(top + v * fit_h)
        turn = min(max(sx + GAP, turn + GAP), x1 - GAP)
        draw.line((sx, sy, turn, sy), fill=LINE[theme], width=3)
        draw.line((turn, sy, turn, LABEL_Y[ring]), fill=LINE[theme], width=3)
        draw.line((turn, LABEL_Y[ring], x1, LABEL_Y[ring]), fill=LINE[theme], width=3)
    still.save(landing / f"phone-body-{theme}.w822.webp", quality=86, alpha_quality=100)
    still.resize((411, round(still.height * 411 / 822)), Image.LANCZOS).save(landing / f"phone-body-{theme}.w411.webp", quality=86, alpha_quality=100)
    print(theme, "written")
