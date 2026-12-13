"""Photoreal cloth: CC0 weave maps (ambientCG) under a procedural print, with cloth sheen.

The print is drawn here (Ankara-style wax print, kaftan tonal damask), so it carries no
third-party licence; the weave normal, roughness and occlusion come from ambientCG, CC0.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

PRINT_TILE_CM = 40.0
SIZE = 2048

ANKARA_PALETTE = {
    "indigo": (24, 36, 104),
    "saffron": (240, 162, 45),
    "vermilion": (208, 66, 42),
    "teal": (22, 128, 130),
    "cream": (243, 230, 200),
}


@dataclass
class Fabric:
    name: str
    base_color: Image.Image
    normal: Image.Image
    orm: Image.Image  # R occlusion, G roughness, B metallic
    sheen_color: tuple[float, float, float]
    sheen_roughness: float
    tile_cm: float
    licences: list[str]


def _medallion(d: ImageDraw.ImageDraw, cx: float, cy: float, r: float, cols: list[tuple[int, int, int]]) -> None:
    for k, col in enumerate(cols):
        rr = r * (1.0 - k / len(cols))
        d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=col)
    n = 16
    for i in range(n):  # petals around the rim
        a = 2 * math.pi * i / n
        px, py = cx + math.cos(a) * r * 1.12, cy + math.sin(a) * r * 1.12
        pr = r * 0.13
        d.ellipse([px - pr, py - pr, px + pr, py + pr], fill=cols[1])
    for i in range(8):  # feathers
        a = 2 * math.pi * i / 8 + 0.2
        pts = []
        for t in np.linspace(0, 1, 12):
            rr = r * (0.2 + 0.7 * t)
            w = math.sin(t * math.pi) * r * 0.1
            pts.append((cx + math.cos(a) * rr - math.sin(a) * w, cy + math.sin(a) * rr + math.cos(a) * w))
        for t in np.linspace(1, 0, 12):
            rr = r * (0.2 + 0.7 * t)
            w = math.sin(t * math.pi) * r * 0.1
            pts.append((cx + math.cos(a) * rr + math.sin(a) * w, cy + math.sin(a) * rr - math.cos(a) * w))
        d.polygon(pts, fill=cols[-2])


def ankara_print(seed: int = 7, size: int = SIZE) -> Image.Image:
    """Wax-print tile: staggered medallions on an indigo ground with dotted borders; tiles seamlessly."""
    rng = np.random.default_rng(seed)
    ss = 2
    n = size * ss
    P = ANKARA_PALETTE
    img = Image.new("RGB", (n, n), P["indigo"])
    d = ImageDraw.Draw(img)
    for i in range(0, n, n // 64):  # fine woven ground lines, under the motifs
        d.line([(0, i), (n, i)], fill=(30, 46, 120), width=2)
    step = n / 4.0
    for row in range(-1, 5):
        for col in range(-1, 5):
            cx = col * step + (step / 2 if row % 2 else 0) + step / 2
            cy = row * step + step / 2
            for dx in (-n, 0, n):
                for dy in (-n, 0, n):
                    r = step * 0.36
                    cols = [P["cream"], P["vermilion"], P["saffron"], P["teal"], P["indigo"], P["saffron"]]
                    _medallion(d, cx + dx, cy + dy, r, cols)
                    fx, fy = cx + dx + step / 2, cy + dy + step / 2  # filler motif between medallions
                    q = step * 0.11
                    d.polygon([(fx, fy - q), (fx + q * 0.7, fy), (fx, fy + q), (fx - q * 0.7, fy)], fill=P["teal"])
                    d.ellipse([fx - q * 0.3, fy - q * 0.3, fx + q * 0.3, fy + q * 0.3], fill=P["saffron"])
    for _ in range(260):  # wax crackle flecks
        x, y = rng.integers(0, n, 2)
        rr = int(rng.integers(2, 5))
        d.ellipse([x - rr, y - rr, x + rr, y + rr], fill=P["cream"] if rng.random() < 0.5 else P["saffron"])
    img = img.resize((size, size), Image.LANCZOS)
    return img


def damask_tonal(rgb: tuple[int, int, int], seed: int = 3, size: int = SIZE) -> Image.Image:
    """Tone-on-tone jacquard (diamonds, inner diamonds, dots) for the kaftan and trousers."""
    ss = 2
    n = size * ss
    base = np.array(rgb, float)
    img = Image.new("RGB", (n, n), tuple(int(c) for c in base))
    d = ImageDraw.Draw(img)
    hi = tuple(int(min(255, c * 1.38 + 14)) for c in base)
    lo = tuple(int(c * 0.72) for c in base)
    cells = 6
    s = n / cells
    for i in range(-1, cells + 1):
        for j in range(-1, cells + 1):
            cx, cy = (i + 0.5) * s, (j + 0.5) * s
            for k, col in ((0.42, hi), (0.30, lo), (0.18, hi)):
                d.polygon([(cx, cy - s * k), (cx + s * k * 0.68, cy), (cx, cy + s * k), (cx - s * k * 0.68, cy)], outline=col, width=7)
            d.ellipse([cx - 14, cy - 14, cx + 14, cy + 14], fill=hi)
            for ox, oy in ((0.5, 0.0), (0.0, 0.5), (-0.5, 0.0), (0.0, -0.5)):
                x, y = cx + ox * s, cy + oy * s
                d.ellipse([x - 9, y - 9, x + 9, y + 9], fill=lo)
    return img.resize((size, size), Image.LANCZOS)


def _load(path: Path, mode: str = "RGB") -> np.ndarray:
    return np.asarray(Image.open(path).convert(mode), dtype=np.float32) / 255.0


def _tile(a: np.ndarray, reps: int) -> np.ndarray:
    return np.tile(a, (reps, reps, 1))


def make_fabric(
    name: str,
    print_img: Image.Image,
    weave_dir: Path,
    weave_id: str,
    reps: int,
    roughness_scale: float,
    sheen: tuple[float, float, float],
    sheen_rough: float,
    tile_cm: float = PRINT_TILE_CM,
) -> Fabric:
    """Print over an ambientCG weave: colour, normal and roughness at SIZE x SIZE."""
    pre = f"{weave_dir}/{weave_id}/{weave_id}_1K-JPG"
    col = _tile(_load(Path(pre + "_Color.jpg")), reps)
    rough = _tile(_load(Path(pre + "_Roughness.jpg"), "L")[..., None], reps)[..., 0]
    nrm = _tile(_load(Path(pre + "_NormalGL.jpg")), reps)
    ao = _tile(_load(Path(pre + "_AmbientOcclusion.jpg"), "L")[..., None], reps)[..., 0]
    size = print_img.size[0]
    if col.shape[0] != size:

        def rs(a, m):
            im = Image.fromarray((a * 255).astype(np.uint8)).resize((size, size), Image.BILINEAR)
            return np.asarray(im, dtype=np.float32) / 255.0

        col, nrm = rs(col, "RGB"), rs(nrm, "RGB")
        rough, ao = rs(rough, "L"), rs(ao, "L")
    lum = col.mean(-1)
    lum = (lum - lum.mean()) / max(lum.std(), 1e-6)
    pr = np.asarray(print_img, dtype=np.float32) / 255.0
    albedo = np.clip(pr * (1.0 + 0.10 * lum[..., None]), 0, 1)
    base = Image.fromarray((albedo * 255).astype(np.uint8))
    normal = Image.fromarray((nrm * 255).astype(np.uint8))
    orm = np.stack([np.clip(ao * 1.05, 0, 1), np.clip(rough * roughness_scale, 0, 1), np.zeros_like(ao)], axis=-1)
    orm_img = Image.fromarray((orm * 255).astype(np.uint8))
    lic = [f"ambientCG {weave_id} (CC0 1.0): weave normal, roughness, occlusion", "print drawn by tryon.materials (no third-party licence)"]
    return Fabric(name, base, normal, orm_img, sheen, sheen_rough, tile_cm, lic)


def ankara_fabric(assets: Path) -> Fabric:
    return make_fabric("ankara_wax_print", ankara_print(), assets / "ambientcg", "Fabric082A", 4, 1.0, (0.9, 0.8, 0.7), 0.5)


def kaftan_fabric(assets: Path, rgb=(36, 72, 92)) -> Fabric:
    return make_fabric("kaftan_damask", damask_tonal(rgb), assets / "ambientcg", "Fabric036", 5, 0.95, (0.55, 0.65, 0.7), 0.45, 30.0)


def trouser_fabric(assets: Path, rgb=(30, 58, 76)) -> Fabric:
    plain = Image.new("RGB", (SIZE, SIZE), rgb)
    return make_fabric("trouser_cotton_twill", plain, assets / "ambientcg", "Fabric036", 6, 1.0, (0.45, 0.5, 0.55), 0.5, 30.0)


def skin_tone(index: int) -> tuple[float, float, float]:
    tones = [(0.42, 0.27, 0.19), (0.30, 0.19, 0.13), (0.55, 0.37, 0.27), (0.22, 0.14, 0.10)]
    return tones[index % len(tones)]
