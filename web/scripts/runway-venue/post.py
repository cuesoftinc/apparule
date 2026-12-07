"""Finishes a venue render: soft bloom on the lamps, a vignette, a little grain (it also hides
banding in the lacquer) and a black level above 5 so no pixel is pure black, then WebP.

usage: post.py <light|dark> <in.png> <out.webp>
"""

import subprocess
import sys

import numpy as np
from PIL import Image, ImageFilter

mode, src, dst = sys.argv[1:4]
img = Image.open(src).convert("RGB")
a = np.asarray(img).astype(np.float32) / 255.0

# bloom: the bright lamps and the doorway bleed into the haze
lum = a.max(axis=2)
mask = np.clip((lum - 0.72) / 0.28, 0, 1)[..., None] * a
bright = Image.fromarray((mask * 255).astype(np.uint8))
glow = np.zeros_like(a)
for radius, weight in ((6, 0.5), (22, 0.45), (60, 0.35)):
    glow += np.asarray(bright.filter(ImageFilter.GaussianBlur(radius))).astype(np.float32) / 255.0 * weight
a = 1 - (1 - a) * (1 - np.clip(glow * (0.55 if mode == "dark" else 0.4), 0, 1))

# vignette
h, w = a.shape[:2]
yy, xx = np.mgrid[0:h, 0:w]
r = np.sqrt(((xx - w / 2) / (w / 2)) ** 2 + ((yy - h * 0.55) / (h / 2)) ** 2)
a *= (1 - 0.32 * np.clip(r - 0.55, 0, 1) ** 1.6)[..., None]

# grade: a touch of warmth in the lights, cooler shadows
tone = np.array([1.015, 1.0, 0.985]) if mode == "light" else np.array([1.02, 1.0, 0.975])
a *= tone

# grain, then a lifted black
rng = np.random.default_rng(3)
a += rng.normal(0, 0.012 if mode == "dark" else 0.008, a.shape[:2])[..., None]
floor = 7 / 255.0
a = floor + np.clip(a, 0, 1) * (1 - floor)

out = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8))
tmp = dst + ".png"
out.save(tmp)
subprocess.run(["cwebp", "-quiet", "-q", "86", "-m", "6", "-sharp_yuv", tmp, "-o", dst], check=True)
import os

os.remove(tmp)
print("wrote", dst, os.path.getsize(dst))
