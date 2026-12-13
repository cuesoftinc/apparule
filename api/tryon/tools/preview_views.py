"""Front, side, back and three-quarter previews of a finished drape, side by side, for reading a garment by eye.

usage: preview_views.py <cloth.npz> <body faces .obj|.npz> <colour #rrggbb> <out.png> [--yaw 0,90,180,-45]
`cloth.npz` is a job's `<id>.cloth.npz` (v, f, ref); the body faces come from the Anny body folder (`anny_f1.obj`) or any npz with `body_f`.
"""

from __future__ import annotations

import argparse
import io
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from tryon.post3d import preview_png  # noqa: E402


def body_faces(path: Path) -> np.ndarray:
    if path.suffix == ".npz":
        return np.load(path)["body_f"].astype(np.int64)
    faces = []
    for line in path.read_text().splitlines():
        if line.startswith("f "):
            idx = [int(t.split("/")[0]) - 1 for t in line.split()[1:]]
            faces += [[idx[0], idx[k], idx[k + 1]] for k in range(1, len(idx) - 1)]
    return np.asarray(faces, dtype=np.int64)


def main(argv=None) -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("cloth")
    ap.add_argument("body")
    ap.add_argument("colour")
    ap.add_argument("out")
    ap.add_argument("--yaw", default="0,90,180,-45")
    a = ap.parse_args(argv)
    z = np.load(a.cloth)
    faces = body_faces(Path(a.body))
    views = [
        Image.open(io.BytesIO(preview_png(z["v"].astype(float), z["f"], z["ref"].astype(float), faces, a.colour, (400, 640), float(yaw)))).convert("RGBA")
        for yaw in a.yaw.split(",")
    ]
    sheet = Image.new("RGBA", (400 * len(views), 640), (255, 255, 255, 255))
    for k, img in enumerate(views):
        sheet.alpha_composite(img, (400 * k, 0))
    sheet.convert("RGB").save(a.out)


if __name__ == "__main__":
    main()
