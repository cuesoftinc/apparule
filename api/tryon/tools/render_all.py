"""Render the review views of every outfit .glb with Blender Cycles (CPU), one process per body."""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tryon.materials import skin_tone  # noqa: E402

BODIES = ["f_average", "f_petite_curvy", "f_tall_slim", "m_average", "m_tall_athletic", "m_stocky"]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--glbs", type=Path, required=True)
    ap.add_argument("--hdri", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--blender-python", type=Path, default=Path(os.environ.get("TRYON_BPY_PYTHON", "python")))
    ap.add_argument("--samples", type=int, default=64)
    ap.add_argument("--views", default="front,side,back")
    ap.add_argument("--only", nargs="*")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    env = {**os.environ, "TRYON_GPU": "0"}
    for i, name in enumerate(BODIES):
        if a.only and name not in a.only:
            continue
        skin = ",".join(f"{c:.3f}" for c in skin_tone(i))
        cmd = [str(a.blender_python), str(Path(__file__).with_name("render_review.py")), "--glb", str(a.glbs / f"{name}.glb"),
               "--hdri", str(a.hdri), "--out", str(a.out), "--prefix", name, "--views", a.views, "--samples", str(a.samples), "--skin", skin]  # fmt: skip
        print(" ".join(cmd[:3]), name, flush=True)
        subprocess.run(cmd, check=True, env=env)


if __name__ == "__main__":
    main()
