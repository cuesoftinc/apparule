"""Procedural blue and orange ankara fan print, tileable, written as a webp."""
import math, sys
import numpy as np
import cv2

SIZE = 1024
SS = 2
N = SIZE * SS
rng = np.random.default_rng(7)

BLUE = (0xA0, 0x30, 0x10)  # BGR of #1030A0
BLUE_DEEP = (0x78, 0x1C, 0x08)
ORANGE = (0x1E, 0x6A, 0xE0)
ORANGE_DEEP = (0x14, 0x48, 0xB8)
CREAM = (0xD2, 0xE6, 0xF2)
WHITE = (0xF2, 0xF6, 0xFA)

img = np.full((N, N, 3), BLUE, np.uint8)
# Slight dye mottling in the ground.
noise = cv2.GaussianBlur(rng.random((N, N)).astype(np.float32), (0, 0), 24)
noise = (noise - noise.mean()) / (noise.std() + 1e-6)
ground = np.clip(np.array(BLUE, np.float32) + noise[..., None] * 4, 0, 255)
img = ground.astype(np.uint8)

def circle(cx, cy, r, color):
    for ox in (-N, 0, N):
        for oy in (-N, 0, N):
            cv2.circle(img, (int(cx + ox), int(cy + oy)), int(r), color, -1, cv2.LINE_AA)

def ring_spokes(cx, cy, r0, r1, count, color, gap=0.22, tilt=0.0):
    for k in range(count):
        a0 = tilt + (k + gap / 2) / count * 2 * math.pi
        a1 = tilt + (k + 1 - gap / 2) / count * 2 * math.pi
        pts = []
        steps = 8
        for s in range(steps + 1):
            a = a0 + (a1 - a0) * s / steps
            pts.append((cx + r1 * math.cos(a), cy + r1 * math.sin(a)))
        for s in range(steps, -1, -1):
            a = a0 + (a1 - a0) * s / steps
            pts.append((cx + r0 * math.cos(a), cy + r0 * math.sin(a)))
        poly = np.array(pts, np.float32)
        for ox in (-N, 0, N):
            for oy in (-N, 0, N):
                cv2.fillPoly(img, [np.round((poly + [ox, oy]) * 16).astype(np.int32)], color, cv2.LINE_AA, 4)

def fan(cx, cy, R, tilt):
    circle(cx, cy, R * 1.06, ORANGE_DEEP)
    circle(cx, cy, R, ORANGE)
    ring_spokes(cx, cy, R * 0.70, R * 0.97, 30, WHITE, 0.34, tilt)
    circle(cx, cy, R * 0.64, ORANGE)
    ring_spokes(cx, cy, R * 0.40, R * 0.62, 18, CREAM, 0.34, tilt + 0.1)
    circle(cx, cy, R * 0.38, BLUE_DEEP)
    circle(cx, cy, R * 0.30, ORANGE)
    circle(cx, cy, R * 0.18, CREAM)
    circle(cx, cy, R * 0.08, BLUE_DEEP)

for j in range(8):
    for i in range(8):
        cx = (i + 0.5) * (N / 8)
        cy = (j + 0.5) * (N / 8)
        circle(cx, cy, N * 0.011, ORANGE if (i + j) % 2 else CREAM)
# Staggered grid of fans, two sizes, with small dots between.
cell = N / 2
for j in range(2):
    for i in range(2):
        cx = (i + 0.5 + (0.5 if j % 2 else 0)) * cell
        cy = (j + 0.5) * cell
        fan(cx % N, cy, cell * 0.42, rng.random() * 6.28)
out = cv2.resize(img, (SIZE, SIZE), interpolation=cv2.INTER_AREA)
cv2.imwrite(sys.argv[1], out, [cv2.IMWRITE_WEBP_QUALITY, 88])
print("wrote", sys.argv[1])
