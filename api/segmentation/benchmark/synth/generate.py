"""Samples Anny bodies, takes their tape measurements and renders front and side photos.

    python -m benchmark.synth.generate OUT_DIR [--count 48] [--seed 20261203] [--size 960x1280]

One folder per subject (front.jpg, side.jpg, truth.json). Needs torch and anny
(requirements-benchmark.txt). Everything written is SYNTHETIC: a mannequin in a fitted top and
shorts on a plain wall, never a real person. Generated sets live outside the repository.
"""

import argparse
import json
import sys
from pathlib import Path

import anny
import cv2
import numpy as np
import torch

from benchmark.body_truth import MeasureError
from benchmark.fields import out_of_range
from benchmark.synth.anny_body import AnnyBodies, arm_pose
from benchmark.synth.render import Look, render

SKIN = [(150, 175, 215), (125, 160, 205), (95, 135, 180), (70, 105, 150), (55, 85, 125), (45, 70, 105)]
TOPS = [(120, 110, 90), (90, 100, 160), (80, 130, 90), (150, 120, 90), (60, 90, 150), (110, 80, 120), (140, 140, 120)]
BOTTOMS = [(70, 62, 58), (90, 70, 60), (60, 70, 90), (80, 90, 70), (100, 90, 110)]

# Realistic ranges (mean, sd, low, high) for stature in cm, by sex.
STATURE = {"women": (163.0, 7.0, 148.0, 184.0), "men": (176.0, 7.5, 160.0, 198.0)}
BMI_RANGE = (15.0, 35.0)  # Anny's own estimate (mass at a fixed density), a guard against a degenerate draw


def sample_params(rng: np.random.Generator, sex: str) -> tuple[dict[str, float], float]:
    gender = rng.uniform(0.9, 1.0) if sex == "women" else rng.uniform(0.0, 0.1)
    params = dict(
        gender=float(gender),
        age=float(rng.uniform(0.45, 0.62)),
        muscle=float(rng.uniform(0.25, 0.75)),
        weight=float(rng.uniform(0.15, 2.4)),  # past 1 uses Anny's phenotype extrapolation, for heavier bodies
        height=0.5,
        proportions=float(rng.uniform(0.3, 0.7)),
    )
    mean, sd, lo, hi = STATURE[sex]
    return params, float(np.clip(rng.normal(mean, sd), lo, hi))


def make_subject(bodies: AnnyBodies, anthro, rng: np.random.Generator, sex: str, size: tuple[int, int]) -> tuple[dict, np.ndarray, np.ndarray]:
    """One subject: its truth.json content and the two photos. Resamples until every field can be taped and reads inside the vault's advisory range."""
    for _ in range(20):
        params, stature = sample_params(rng, sex)
        params = bodies.fit_height(params, stature)
        rest = bodies.build(params)
        with torch.no_grad():
            bmi = float(anthro(torch.tensor(rest.vertices, dtype=torch.float32)[None])["bmi"][0])
        if not BMI_RANGE[0] <= bmi <= BMI_RANGE[1]:
            continue
        try:
            tape = bodies.tape(rest)
            truth = tape.measure(sex)
        except MeasureError as e:
            print(f"  resampling: {e}", file=sys.stderr)
            continue
        if odd := out_of_range(truth.cm):
            print(f"  resampling: outside the vault advisory range: {odd}", file=sys.stderr)
            continue
        front_deg, side_deg = float(rng.uniform(22, 34)), float(rng.uniform(5, 12))
        front = bodies.build(params, arm_pose(bodies, params, front_deg))
        side = bodies.build(params, arm_pose(bodies, params, side_deg))
        look = Look(
            skin_bgr=SKIN[int(rng.integers(len(SKIN)))],
            top_bgr=TOPS[int(rng.integers(len(TOPS)))],
            bottom_bgr=BOTTOMS[int(rng.integers(len(BOTTOMS)))],
            fill=float(rng.uniform(0.72, 0.84)),
            light=(float(rng.uniform(0.2, 0.5)), float(rng.uniform(0.4, 0.7))),
            noise_sigma=float(rng.uniform(2.0, 4.0)),
            shift=(float(rng.uniform(-0.03, 0.03)), float(rng.uniform(-0.015, 0.015))),
        )
        seed = int(rng.integers(1 << 31))
        img_front = render(front.vertices, bodies.faces, "front", bodies.region, look, size, seed)
        img_side = render(side.vertices, bodies.faces, "side", bodies.region, look, size, seed + 1)
        data = {
            "schema": 1,
            "source": "synthetic-anny",
            "label": "SYNTHETIC: an Anny mesh, taped on the mesh, rendered; not a real person",
            "sex": sex,
            "height_cm": round(tape.stature * 100, 1),
            "measures": truth.cm,
            "meta": {
                "anny_version": anny.__version__,
                "phenotype": {k: round(v, 4) for k, v in params.items()},
                "bmi_anny": round(bmi, 1),
                "arm_abduction_deg": {"front": round(front_deg, 1), "side": round(side_deg, 1)},
                "landmark_heights_cm": {k: round((v - tape.floor) * 100, 1) for k, v in truth.landmarks.items()},
                "frame_px": list(size),
            },
        }
        return data, img_front, img_side
    raise RuntimeError(f"no valid {sex} body after 20 draws")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("out", type=Path)
    ap.add_argument("--count", type=int, default=48)
    ap.add_argument("--seed", type=int, default=20261203)
    ap.add_argument("--size", default="960x1280", help="WIDTHxHEIGHT, a 3:4 portrait frame")
    args = ap.parse_args(argv)
    width, height = (int(x) for x in args.size.split("x"))

    bodies = AnnyBodies()
    anthro = anny.Anthropometry(bodies.model)
    args.out.mkdir(parents=True, exist_ok=True)
    for i in range(args.count):
        sex = "women" if i % 2 == 0 else "men"
        rng = np.random.default_rng([args.seed, i])
        data, front, side = make_subject(bodies, anthro, rng, sex, (width, height))
        folder = args.out / f"subject_{i + 1:03d}_{sex}"
        folder.mkdir(exist_ok=True)
        cv2.imwrite(str(folder / "front.jpg"), front, [cv2.IMWRITE_JPEG_QUALITY, 92])
        cv2.imwrite(str(folder / "side.jpg"), side, [cv2.IMWRITE_JPEG_QUALITY, 92])
        (folder / "truth.json").write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        print(f"{folder.name}: {data['height_cm']} cm, bmi {data['meta']['bmi_anny']}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
