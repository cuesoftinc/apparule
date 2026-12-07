"""Fails when the walker's matte frays at the hem in any frame of the clip as it ships.

usage: check_matte.py <dir of RGBA frames decoded from walker.webm>

Below the knees (the bottom 42% of the frame) a clean cut-out has a narrow soft edge on a smooth
outline. Two readings per frame: `fray`, the pixels that are neither gown nor backdrop (alpha
between 0.1 and 0.9) per pixel of outline, and `rough`, the outline's length over the length of
the same outline smoothed. Exits 3 when any frame is over either limit, 1 when it read no frames.
"""

import glob
import os
import sys

import cv2
import numpy as np

FRAY_MAX = 2.9
ROUGH_MAX = 1.18
HEM_ROWS = 0.58

frames = sorted(glob.glob(os.path.join(sys.argv[1], "*.png")))
if not frames:
    print("check_matte: read 0 frames")
    sys.exit(1)
worst = []
bad = []
for path in frames:
    rgba = cv2.imread(path, cv2.IMREAD_UNCHANGED)
    if rgba is None or rgba.ndim != 3 or rgba.shape[2] != 4:
        print("check_matte: no alpha in", path)
        sys.exit(1)
    a = rgba[int(rgba.shape[0] * HEM_ROWS) :, :, 3].astype(np.float32) / 255
    mask = (a > 0.5).astype(np.uint8)
    outline = int((mask - cv2.erode(mask, np.ones((3, 3), np.uint8))).sum())
    if outline == 0:
        print("check_matte: no figure in", path)
        sys.exit(1)
    fray = float(((a > 0.1) & (a < 0.9)).sum()) / outline
    smooth = (cv2.GaussianBlur(mask.astype(np.float32), (0, 0), 4.0) > 0.5).astype(np.uint8)
    smooth_outline = int((smooth - cv2.erode(smooth, np.ones((3, 3), np.uint8))).sum())
    rough = outline / max(smooth_outline, 1)
    name = os.path.basename(path)
    worst.append((fray, rough, name))
    if fray > FRAY_MAX or rough > ROUGH_MAX:
        bad.append(f"{name} fray {fray:.2f} rough {rough:.3f}")
fray_hi = max(worst)
rough_hi = max(worst, key=lambda w: w[1])
print(
    f"check_matte: {len(frames)} frames, {len(bad)} frayed; "
    f"highest fray {fray_hi[0]:.2f} ({fray_hi[2]}), highest rough {rough_hi[1]:.3f} ({rough_hi[2]})"
)
for line in bad:
    print("  frayed", line)
sys.exit(3 if bad else 0)
