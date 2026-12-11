"""Where to put the camera so a body stands inside the Body Capture outline guide.

    python guide_fit.py front|side --glb BODY.glb [--hair BODY_hair.npz] [--size 2400x1280] [--check OUT.png]

Prints the render_blender arguments (--camera-x, --camera-z, --distance) that put the crown of the head on the
top of the guide and the soles on its bottom, and the sideways shift at which the body overlaps the guide most.
The guide is the Figma outline in `mobile/flutter/lib/src/core/ui/capture_outline_paths.dart`, placed by the same
height fractions the app uses, centred in the frame. Runs under the body3d virtualenv (numpy, pillow); reads the
body mesh out of the .glb, so the picture is fitted to the mesh that is drawn.
"""

from __future__ import annotations

import argparse
import json
import re
import struct
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

DART = Path(__file__).resolve().parents[4] / "mobile/flutter/lib/src/core/ui/capture_outline_paths.dart"
LENS_MM, SENSOR_MM = 85.0, 36.0  # pr_scene.add_camera: 85 mm, vertical sensor fit
TAN_HALF = SENSOR_MM / 2 / LENS_MM


def outline(view: str) -> tuple[list[tuple[float, float]], tuple[float, float], tuple[float, float]]:
    """The guide polygon in its own box, the box size and the (top, height) fractions of the viewfinder height."""
    text = DART.read_text()
    name = "Front" if view == "front" else "Side"
    data = re.search(rf"captureOutline{name} =\s*((?:'[^']*'\s*)+);", text).group(1)
    data = "".join(re.findall(r"'([^']*)'", data))
    box = re.search(rf"captureOutline{name}Box = Size\(([\d.]+), ([\d.]+)\)", text)
    top = float(re.search(rf"captureOutline{name}Top = ([\d.]+)", text).group(1))
    height = float(re.search(rf"captureOutline{name}Height = ([\d.]+)", text).group(1))
    tokens = re.findall(r"[MCZ]|-?\d+(?:\.\d+)?", data)
    points: list[tuple[float, float]] = []
    i, cur = 0, (0.0, 0.0)
    while i < len(tokens):
        if tokens[i] == "M":
            cur = (float(tokens[i + 1]), float(tokens[i + 2]))
            points.append(cur)
            i += 3
        elif tokens[i] == "C":
            c = [float(t) for t in tokens[i + 1 : i + 7]]
            for k in range(1, 17):
                t = k / 16
                mt = 1 - t
                points.append(
                    (
                        mt**3 * cur[0] + 3 * mt * mt * t * c[0] + 3 * mt * t * t * c[2] + t**3 * c[4],
                        mt**3 * cur[1] + 3 * mt * mt * t * c[1] + 3 * mt * t * t * c[3] + t**3 * c[5],
                    )
                )
            cur = (c[4], c[5])
            i += 7
        else:
            i += 1
    return points, (float(box.group(1)), float(box.group(2))), (top, height)


def read_glb(path: str) -> tuple[np.ndarray, np.ndarray]:
    """Vertices (N, 3) and triangles (F, 3) of the glb's skin mesh, in the glTF frame."""
    blob = Path(path).read_bytes()
    jlen = struct.unpack("<I", blob[12:16])[0]
    doc = json.loads(blob[20 : 20 + jlen])
    binary = blob[20 + jlen + 8 :]

    def accessor(index: int) -> np.ndarray:
        acc = doc["accessors"][index]
        view = doc["bufferViews"][acc["bufferView"]]
        dtype = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[acc["componentType"]]
        count = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
        start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        return (
            np.frombuffer(binary, dtype=dtype, count=acc["count"] * count, offset=start).reshape(acc["count"], count)
            if count > 1
            else np.frombuffer(binary, dtype=dtype, count=acc["count"], offset=start)
        )

    node = next(n for n in doc["nodes"] if n.get("name") == "body")
    prim = doc["meshes"][node["mesh"]]["primitives"][0]
    return accessor(prim["attributes"]["POSITION"]).astype(np.float64), accessor(prim["indices"]).reshape(-1, 3).astype(np.int64)


def screen_axis(vertices: np.ndarray, view: str) -> np.ndarray:
    """Horizontal image coordinate of each vertex: x in front, minus z in the side view (the body faces the left of the frame)."""
    return vertices[:, 0] if view == "front" else -vertices[:, 2]


def mask_of(vertices: np.ndarray, faces: np.ndarray, view: str, ppm: float, shift_px: float, cam_z: float, width: int, height: int) -> np.ndarray:
    u = width / 2 + ppm * screen_axis(vertices, view) + shift_px
    v = height / 2 - ppm * (vertices[:, 1] - cam_z)
    image = Image.new("L", (width, height), 0)
    draw = ImageDraw.Draw(image)
    for a, b, c in faces:
        draw.polygon([(u[a], v[a]), (u[b], v[b]), (u[c], v[c])], fill=255)
    return np.asarray(image) > 0


def guide_mask(view: str, width: int, height: int) -> tuple[np.ndarray, float, float]:
    points, (bw, bh), (top, fraction) = outline(view)
    guide_h = fraction * height
    scale = guide_h / bh
    x0 = width / 2 - bw * scale / 2
    y0 = top * height
    image = Image.new("L", (width, height), 0)
    ImageDraw.Draw(image).polygon([(x0 + x * scale, y0 + y * scale) for x, y in points], fill=255)
    return np.asarray(image) > 0, y0, guide_h


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("view", choices=("front", "side"))
    parser.add_argument("--glb", required=True)
    parser.add_argument("--hair", default=None)
    parser.add_argument("--size", default="2400x1280")
    parser.add_argument("--check", default=None, help="write the guide drawn over the fitted silhouette")
    args = parser.parse_args()
    width, height = (int(x) for x in args.size.split("x"))
    vertices, faces = read_glb(args.glb)
    crown = float(vertices[:, 1].max())
    if args.hair:
        crown = max(crown, float(np.load(args.hair)["points"][:, 1].max()))
    sole = float(vertices[:, 1].min())
    guide, top_px, guide_h = guide_mask(args.view, width, height)
    ppm = guide_h / (crown - sole)
    cam_z = sole + (top_px + guide_h - height / 2) / ppm  # the soles land on the guide's bottom row
    best = (-1.0, 0)
    for shift in range(-260, 261, 4):
        mask = mask_of(vertices, faces, args.view, ppm, float(shift), cam_z, width, height)
        iou = float((mask & guide).sum() / max(1, (mask | guide).sum()))
        if iou > best[0]:
            best = (iou, shift)
    iou, shift = best
    mask = mask_of(vertices, faces, args.view, ppm, float(shift), cam_z, width, height)
    out = {
        "view": args.view,
        "iou": round(iou, 3),
        "inside_share": round(float((mask & guide).sum() / mask.sum()), 3),
        "camera_x": round(-shift / ppm, 4),
        "camera_z": round(cam_z, 4),
        "distance": round(height / (2 * TAN_HALF * ppm), 4),
        "ppm": round(ppm, 2),
    }
    print(json.dumps(out))
    if args.check:
        canvas = np.full((height, width, 3), 235, np.uint8)
        canvas[mask] = (120, 120, 140)
        canvas[guide & ~mask] = (230, 190, 190)
        canvas[guide & mask] = (150, 110, 150)
        Image.fromarray(canvas).save(args.check)


if __name__ == "__main__":
    main()
