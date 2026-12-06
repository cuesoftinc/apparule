"""Writes scenes/walkerTrack.ts from the matte metrics: per-frame torso x, head top and hem bottom."""
import json, sys
import numpy as np
metrics = json.load(open(sys.argv[1]))
out = sys.argv[2]
rows = np.array(metrics["frames"], dtype=float)
def smooth(x, sigma=4.0):
    r = int(sigma * 3)
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2); k /= k.sum()
    p = np.pad(x, r, mode="edge")
    return np.convolve(p, k, mode="valid")
head = smooth(rows[:, 0]); hem = smooth(rows[:, 1]); cx = smooth(rows[:, 2], 2.0)
def arr(a): return "[" + ", ".join(str(int(round(v))) for v in a) + "]"
open(out, "w").write(f"""// Per-frame position of the cut-out walker in public/landing/runway/walker.webm,
// in pixels of the {metrics['w']} by {metrics['h']} source frame: torso centre x, head top and hem
// bottom. Written by scripts/walker-clip/build.sh.
export const WALKER = {{
  fps: {metrics['fps']},
  frames: {len(rows)},
  /** Source frame size the pixel values below refer to. */
  frame: {{ width: {metrics['w']}, height: {metrics['h']}, cropTop: {metrics['crop'][1]} }},
  cx: {arr(cx)},
  head: {arr(head)},
  hem: {arr(hem)},
}} as const;
""")
print("wrote", out, len(rows))
