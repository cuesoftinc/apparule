"""Frame a body in the Body Capture viewfinder and trace its silhouette into the dashed guide.

    python capture_guide.py render BODY.glb VIEW OUT_PREFIX --hair BODY_hair.npz --height-m 1.72 [--samples 48] [--ao ...]
    python capture_guide.py trace FRAMES_DIR
    python capture_guide.py emit GUIDES_DIR

`render` places the body so the outline drawn round it fills the guide rectangle the app uses (top and height as
fractions of the viewfinder, centred), writes the sample photo `OUT_PREFIX_VIEW.png` (2400 x 1280, the frame the fake
camera serves) and `OUT_PREFIX_VIEW.guide.json`: the outline traced from that same frame's alpha, a constant `margin`
outside the body, as an SVG path of cubic curves in the frame's pixels. So the dashes follow her own contour, the
photo and the guide cannot drift apart, and the gap is even all round.

`trace` traces the guide of frames drawn elsewhere: `FRAMES_DIR/<body>/sample_<view>_mask.png` (the landing engine's
renders of each body's own model file, web/scripts/landing-capture-frames.mjs, so the sample photos are the model the app's
3D viewer draws) into `sample_<view>.guide.json` beside them.
`emit` writes the traced paths of every body into `capture_outline_paths.dart` (the app) and `captureOutlines.ts` (the web).
Runs under the body3d virtualenv (numpy, scipy, opencv, pillow) and calls the bpy virtualenv's `render_blender.py`.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

import cv2
import numpy as np
from scipy.ndimage import gaussian_filter1d

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
WIDTH, HEIGHT = 2400, 1280
GUIDE_TOP, GUIDE_HEIGHT = 0.0797, 0.8224  # fractions of the viewfinder height, as the app places the guide
MARGIN_DISPLAY = 7.0  # px between body and dashes on the 353 x 458 viewfinder (iPhone)
MARGIN = MARGIN_DISPLAY * HEIGHT / 458  # the same gap in the 1280 px tall frame
TAN_HALF = 18.0 / 85.0  # 85 mm lens on a 36 mm vertical sensor
PY_BPY = os.environ.get("PY_BPY", str(Path.home() / "work/venvs/apparule-bpy/bin/python"))
HDRI = os.environ.get("HDRI", str(Path.home() / "work/apparule-ml/assets/hdri/studio_small_09_4k.hdr"))
BODIES = ("women", "men", "neutral")
VIEWS = ("front", "side")


def blender(glb: str, prefix: str, view: str, hair: str, extra: list[str]) -> None:
    command = [
        PY_BPY,
        str(HERE / "render_blender.py"),
        glb,
        prefix,
        "--hdri",
        HDRI,
        *(["--hair", hair] if Path(hair).exists() else []),
        "--views",
        view,
        *extra,
    ]
    subprocess.run(command, check=True, stdout=subprocess.DEVNULL)  # on the Mac GPU: BODY3D_DEVICE=cpu is the only way off it


def body_box(mask_png: str, scale: float = 1.0) -> tuple[float, float, float, float]:
    """x0, x1, y0, y1 of the body's alpha, in full-frame pixels."""
    alpha = cv2.imread(mask_png, cv2.IMREAD_UNCHANGED)[:, :, 3] > 127
    ys, xs = np.nonzero(alpha)
    return xs.min() * scale, (xs.max() + 1) * scale, ys.min() * scale, (ys.max() + 1) * scale


def frame(glb: str, view: str, prefix: str, hair: str, height_m: float, tmp: Path) -> dict[str, float]:
    """Camera arguments that put the body's outline, `MARGIN` outside it, on the guide rectangle."""
    distance, cam_x, cam_z = height_m * 2.62, 0.0, height_m / 2
    top = GUIDE_TOP * HEIGHT + MARGIN
    bottom = (GUIDE_TOP + GUIDE_HEIGHT) * HEIGHT - MARGIN
    for _ in range(4):
        pose = ["--camera-x", str(cam_x), "--camera-z", str(cam_z), "--distance", str(distance)]
        blender(glb, str(tmp / "pass"), view, hair, ["--mask-only", "--size", f"{WIDTH // 2}x{HEIGHT // 2}", *pose])
        x0, x1, y0, y1 = body_box(str(tmp / f"pass_{view}_mask.png"), 2.0)
        k = (bottom - top) / (y1 - y0)
        ppm = HEIGHT / (2 * distance / k * TAN_HALF)
        dy = (top + bottom) / 2 - (HEIGHT / 2 + ((y0 + y1) / 2 - HEIGHT / 2) * k)
        dx = WIDTH / 2 - (WIDTH / 2 + ((x0 + x1) / 2 - WIDTH / 2) * k)
        distance, cam_z, cam_x = distance / k, cam_z + dy / ppm, cam_x - dx / ppm
        if abs(k - 1) < 0.002 and abs(dy) < 1.5 and abs(dx) < 1.5:
            break
    return {"camera_x": cam_x, "camera_z": cam_z, "distance": distance}


def trace(mask_png: str, margin: float) -> dict:
    """The outline `margin` px outside the alpha, smoothed and fitted with cubic curves in the frame's pixels."""
    alpha = cv2.imread(mask_png, cv2.IMREAD_UNCHANGED)[:, :, 3] > 127
    outside = cv2.distanceTransform((~alpha).astype(np.uint8), cv2.DIST_L2, 5)
    region = (outside <= margin).astype(np.uint8)
    contours, _ = cv2.findContours(region, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    points = max(contours, key=cv2.contourArea)[:, 0, :].astype(np.float64)
    smooth = np.stack([gaussian_filter1d(points[:, i], 4.0, mode="wrap") for i in (0, 1)], axis=1)
    kept = cv2.approxPolyDP(smooth.astype(np.float32).reshape(-1, 1, 2), 0.55, True)[:, 0, :].astype(np.float64)
    x0, y0 = kept.min(axis=0)
    x1, y1 = kept.max(axis=0)
    n = len(kept)
    nxt = np.roll(kept, -1, axis=0)
    prev = np.roll(kept, 1, axis=0)
    tangent = nxt - prev
    tangent /= np.maximum(np.linalg.norm(tangent, axis=1, keepdims=True), 1e-9)
    chord = np.linalg.norm(nxt - kept, axis=1, keepdims=True)
    c1 = kept + tangent * chord / 3
    c2 = nxt - np.roll(tangent, -1, axis=0) * chord / 3
    shift = np.array([x0, y0])
    f = lambda v: f"{v[0] - shift[0]:.2f} {v[1] - shift[1]:.2f}"  # noqa: E731
    path = f"M {f(kept[0])} " + " ".join(f"C {f(c1[i])} {f(c2[i])} {f(nxt[i])}" for i in range(n)) + " Z"
    # the fit against the traced contour, and the gap against the body
    t = np.linspace(0, 1, 9)[:, None, None]
    samples = ((1 - t) ** 3 * kept + 3 * (1 - t) ** 2 * t * c1 + 3 * (1 - t) * t**2 * c2 + t**3 * nxt).reshape(-1, 2)
    gap = outside[np.clip(np.round(samples[:, 1]).astype(int), 0, HEIGHT - 1), np.clip(np.round(samples[:, 0]).astype(int), 0, WIDTH - 1)]
    return {
        "box": [round(float(x1 - x0), 2), round(float(y1 - y0), 2)],
        "origin": [round(float(x0), 1), round(float(y0), 1)],
        "path": path,
        "margin": round(margin, 2),
        "gap_min": round(float(gap.min()), 2),
        "gap_max": round(float(gap.max()), 2),
        "segments": n,
    }


def render(args: argparse.Namespace) -> None:
    tmp = Path(args.out_prefix).parent / "tmp"
    tmp.mkdir(parents=True, exist_ok=True)
    camera = frame(args.glb, args.view, args.out_prefix, args.hair, args.height_m, tmp)
    flags = ["--camera-x", f"{camera['camera_x']:.4f}", "--camera-z", f"{camera['camera_z']:.4f}", "--distance", f"{camera['distance']:.4f}", "--size", f"{WIDTH}x{HEIGHT}"]
    blender(args.glb, args.out_prefix, args.view, args.hair, ["--mask-only", *flags])
    guide = trace(f"{args.out_prefix}_{args.view}_mask.png", MARGIN)
    x0, x1, y0, y1 = body_box(f"{args.out_prefix}_{args.view}_mask.png")
    guide["body_box"] = [round(v, 1) for v in (x0, x1, y0, y1)]
    guide["camera"] = camera
    Path(f"{args.out_prefix}_{args.view}.guide.json").write_text(json.dumps(guide, indent=1))
    blender(args.glb, args.out_prefix, args.view, args.hair, ["--samples", str(args.samples), "--hdri-strength", "0.45", "--exposure", "-0.25", "--backdrop", "white", *flags])
    print(json.dumps({k: guide[k] for k in ("box", "gap_min", "gap_max", "segments", "body_box")}))


DART_HEAD = """// Traced from each body's own silhouette (api/segmentation/body3d/tools/
// capture_guide.py): the outline a constant gap outside the render the fake
// camera serves, as SVG path data (M, C and Z only) in the frame's pixels, one
// box per body and view. Regenerate with `capture_guide.py emit`.
import 'dart:math' as math;
import 'dart:ui';

import 'package:apparule/src/core/utils/capture_pose.dart';

/// Whose silhouette a guide traces: the Woman, Man or Unisex model.
enum CaptureBody { women, men, neutral }

/// Top offset and height of the outline as fractions of the viewfinder height.
const double captureOutlineTop = 0.0797;
const double captureOutlineHeight = 0.8224;

/// Never wider than this share of the viewport (narrow, tall frames).
const double captureOutlineMaxWidthShare = 0.9;

/// One traced outline: its box and its path data.
class CaptureOutline {
  const CaptureOutline(this.box, this.data);

  final Size box;
  final String data;
}

/// The outline of [body] for [pose].
CaptureOutline captureOutlineOf(CaptureBody body, CapturePose pose) {
  final front = pose == CapturePose.front;
  return switch (body) {
    CaptureBody.women => front ? _womenFront : _womenSide,
    CaptureBody.men => front ? _menFront : _menSide,
    CaptureBody.neutral => front ? _neutralFront : _neutralSide,
  };
}

/// Where the outline sits in a viewport of [viewport] size: by height
/// fractions, centred across the width and shrunk evenly (about its vertical
/// centre) only when it would pass [captureOutlineMaxWidthShare] of the width.
Rect captureOutlineRect(Size viewport, CaptureOutline outline) {
  final box = outline.box;
  final wanted = viewport.height * captureOutlineHeight;
  final height = math.min(
    wanted,
    captureOutlineMaxWidthShare * viewport.width * box.height / box.width,
  );
  final width = height * box.width / box.height;
  return Rect.fromLTWH(
    (viewport.width - width) / 2,
    viewport.height * captureOutlineTop + (wanted - height) / 2,
    width,
    height,
  );
}

/// Builds the closed outline path from SVG path data of M, C and Z commands.
Path captureOutlinePath(String data) {
  final path = Path();
  final tokens = RegExp(r'[MCZ]|-?\\d+(?:\\.\\d+)?').allMatches(data).toList();
  var i = 0;
  double n(int offset) => double.parse(tokens[i + offset].group(0)!);
  while (i < tokens.length) {
    switch (tokens[i].group(0)) {
      case 'M':
        path.moveTo(n(1), n(2));
        i += 3;
      case 'C':
        path.cubicTo(n(1), n(2), n(3), n(4), n(5), n(6));
        i += 7;
      default:
        path.close();
        i += 1;
    }
  }
  return path;
}
"""

TS_HEAD = """// Traced from each body's own silhouette (api/segmentation/body3d/tools/capture_guide.py): the outline a constant
// gap outside the render of the sample camera, as SVG path data in the frame's pixels. Regenerate with
// `capture_guide.py emit`; never edit by hand.
export type CaptureBody = "women" | "men" | "neutral";
export type CapturePose = "front" | "side";

export interface CaptureOutline {
  box: readonly [number, number];
  path: string;
}

/** Top and height of the outline as fractions of the viewfinder height. */
export const CAPTURE_OUTLINE_TOP = 0.0797;
export const CAPTURE_OUTLINE_HEIGHT = 0.8224;

"""


def wrap(path: str, width: int = 74) -> list[str]:
    """The path data in lines that end on a space, so adjacent Dart string literals join cleanly."""
    lines, line = [], ""
    for token in path.split(" "):
        if len(line) + len(token) + 1 > width and line:
            lines.append(line)
            line = ""
        line += token + " "
    lines.append(line.rstrip())
    return lines


def trace_frames(args: argparse.Namespace) -> None:
    for body in BODIES:
        for view in VIEWS:
            mask = str(Path(args.dir) / body / f"sample_{view}_mask.png")
            guide = trace(mask, MARGIN)
            x0, x1, y0, y1 = body_box(mask)
            guide["body_box"] = [round(v, 1) for v in (x0, x1, y0, y1)]
            (Path(args.dir) / body / f"sample_{view}.guide.json").write_text(json.dumps(guide, indent=1))
            print(body, view, json.dumps({k: guide[k] for k in ("box", "gap_min", "gap_max", "segments", "body_box")}))


def emit(args: argparse.Namespace) -> None:
    guides = {(b, v): json.loads((Path(args.dir) / b / f"sample_{v}.guide.json").read_text()) for b in BODIES for v in VIEWS}
    dart = [DART_HEAD]
    ts = [TS_HEAD, "export const CAPTURE_OUTLINES: Record<\n  CaptureBody,\n  Record<CapturePose, CaptureOutline>\n> = {\n"]
    for body in BODIES:
        ts.append(f"  {body}: {{\n")
        for view in VIEWS:
            g = guides[(body, view)]
            name = f"_{body}{view.capitalize()}"
            literal = "\n    ".join("'" + line + "'" for line in wrap(g["path"]))
            dart.append(f"\nconst CaptureOutline {name} = CaptureOutline(Size({g['box'][0]}, {g['box'][1]}), {literal});\n")
            ts.append(f'    {view}: {{\n      box: [{g["box"][0]}, {g["box"][1]}],\n      path: "{g["path"]}",\n    }},\n')
        ts.append("  },\n")
    ts.append("};\n")
    Path(args.dart).write_text("".join(dart))
    Path(args.ts).write_text("".join(ts))
    print("emitted", args.dart, args.ts)


def main() -> None:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("render")
    r.add_argument("glb")
    r.add_argument("view", choices=VIEWS)
    r.add_argument("out_prefix")
    r.add_argument("--hair", required=True)
    r.add_argument("--height-m", type=float, required=True)
    r.add_argument("--samples", type=int, default=48)
    t = sub.add_parser("trace")
    t.add_argument("dir")
    e = sub.add_parser("emit")
    e.add_argument("dir")
    e.add_argument("--dart", default=str(ROOT / "mobile/flutter/lib/src/core/ui/capture_outline_paths.dart"))
    e.add_argument("--ts", default=str(ROOT / "web/src/components/ui/captureOutlines.ts"))
    args = parser.parse_args()
    {"render": render, "trace": trace_frames, "emit": emit}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
