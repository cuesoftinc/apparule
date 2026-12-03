"""Samples Anny bodies, takes their tape measurements and renders front and side photos.

    python -m benchmark.synth.generate OUT_DIR [--count 48] [--seed 20261203] [--size 960x1280]
        [--profile standard|heldout] [--front-deg LO HI] [--side-deg LO HI]

One folder per subject (front.jpg, side.jpg, truth.json). The truth is taped on the front-pose mesh, the same
mesh the front photo shows. Profile `heldout` draws a wider range of bodies (race, cup size, firmness, muscle,
weight extremes) and is for scoring only: nothing is ever tuned on it. Needs torch and anny
(requirements-benchmark.txt). Everything written is SYNTHETIC: a mannequin in a fitted top and
shorts on a plain wall, never a real person. Generated sets live outside the repository.
"""

import argparse
import json
import sys
from dataclasses import dataclass
from pathlib import Path

import anny
import cv2
import numpy as np
import torch

from benchmark.body_truth import MeasureError
from benchmark.fields import SLACK, out_of_range
from benchmark.synth.anny_body import AnnyBodies, arm_pose
from benchmark.synth.render import Look, render

SKIN = [(150, 175, 215), (125, 160, 205), (95, 135, 180), (70, 105, 150), (55, 85, 125), (45, 70, 105)]
TOPS = [(120, 110, 90), (90, 100, 160), (80, 130, 90), (150, 120, 90), (60, 90, 150), (110, 80, 120), (140, 140, 120)]
BOTTOMS = [(70, 62, 58), (90, 70, 60), (60, 70, 90), (80, 90, 70), (100, 90, 110)]

# The arm angles the capture guide draws (docs/capture-qc.md §3): both arms straight, this far out from the body's sides.
FRONT_DEG = (40.0, 50.0)
SIDE_DEG = (5.0, 12.0)


@dataclass(frozen=True)
class Profile:
    """How bodies are drawn. Stature is (mean, sd, low, high) in cm by sex; the rest are (low, high) ranges."""

    stature: dict[str, tuple[float, float, float, float]]
    age: tuple[float, float]
    muscle: tuple[float, float]
    weight: tuple[float, float]  # past 1 uses Anny's phenotype extrapolation, for heavier bodies
    proportions: tuple[float, float]
    bmi: tuple[float, float]  # Anny's own estimate (mass at a fixed density), a guard against a degenerate draw
    slack: float  # how far outside the vault advisory range a taped value may lie before the body is redrawn
    extras: bool = False  # draw race, cup size and firmness too (needs the model's "all" phenotypes)


STANDARD = Profile(
    stature={"women": (163.0, 7.0, 148.0, 184.0), "men": (176.0, 7.5, 160.0, 198.0)},
    age=(0.45, 0.62),
    muscle=(0.25, 0.75),
    weight=(0.15, 2.4),
    proportions=(0.3, 0.7),
    bmi=(15.0, 35.0),
    slack=SLACK,
)
HELDOUT = Profile(
    stature={"women": (162.0, 8.5, 143.0, 192.0), "men": (177.0, 9.0, 155.0, 204.0)},
    age=(0.38, 0.75),
    muscle=(0.0, 1.0),
    weight=(0.0, 3.0),
    proportions=(0.1, 0.9),
    bmi=(14.0, 42.0),
    slack=0.4,
    extras=True,
)
PROFILES = {"standard": STANDARD, "heldout": HELDOUT}


def sample_params(rng: np.random.Generator, sex: str, profile: Profile) -> tuple[dict[str, float], float]:
    gender = rng.uniform(0.9, 1.0) if sex == "women" else rng.uniform(0.0, 0.1)
    params = dict(
        gender=float(gender),
        age=float(rng.uniform(*profile.age)),
        muscle=float(rng.uniform(*profile.muscle)),
        weight=float(rng.uniform(*profile.weight)),
        height=0.5,
        proportions=float(rng.uniform(*profile.proportions)),
    )
    if profile.extras:
        african, asian, caucasian = (float(x) for x in rng.dirichlet([0.7, 0.7, 0.7]))
        params |= dict(cupsize=float(rng.uniform(0.0, 1.0)), firmness=float(rng.uniform(0.0, 1.0)), african=african, asian=asian, caucasian=caucasian)
    mean, sd, lo, hi = profile.stature[sex]
    return params, float(np.clip(rng.normal(mean, sd), lo, hi))


def make_subject(
    bodies: AnnyBodies,
    anthro,
    rng: np.random.Generator,
    sex: str,
    size: tuple[int, int],
    profile: Profile = STANDARD,
    front_deg_range: tuple[float, float] = FRONT_DEG,
    side_deg_range: tuple[float, float] = SIDE_DEG,
) -> tuple[dict, np.ndarray, np.ndarray]:
    """One subject: its truth.json content and the two photos. Resamples until every field can be taped and reads inside the vault's advisory range."""
    for _ in range(40):
        params, stature = sample_params(rng, sex, profile)
        params = bodies.fit_height(params, stature)
        rest = bodies.build(params)
        with torch.no_grad():
            bmi = float(anthro(torch.tensor(rest.vertices, dtype=torch.float32)[None])["bmi"][0])
        if not profile.bmi[0] <= bmi <= profile.bmi[1]:
            continue
        front_deg, side_deg = float(rng.uniform(*front_deg_range)), float(rng.uniform(*side_deg_range))
        front = bodies.build(params, arm_pose(bodies, params, front_deg))
        try:
            tape = bodies.tape(front)  # the truth is taped on the mesh the front photo shows
            truth = tape.measure(sex)
        except MeasureError as e:
            print(f"  resampling: {e}", file=sys.stderr)
            continue
        if odd := out_of_range(truth.cm, profile.slack):
            print(f"  resampling: outside the vault advisory range: {odd}", file=sys.stderr)
            continue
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
            "label": "SYNTHETIC: an Anny mesh, taped on the front-pose mesh, rendered; not a real person",
            "sex": sex,
            "height_cm": round(tape.stature * 100, 1),
            "measures": truth.cm,
            "meta": {
                "anny_version": anny.__version__,
                "profile": "heldout" if profile.extras else "standard",
                "phenotype": {k: round(v, 4) for k, v in params.items()},
                "bmi_anny": round(bmi, 1),
                "arm_abduction_deg": {"front": round(front_deg, 1), "side": round(side_deg, 1)},
                "landmark_heights_cm": {k: round((v - tape.floor) * 100, 1) for k, v in truth.landmarks.items()},
                "frame_px": list(size),
            },
        }
        return data, img_front, img_side
    raise RuntimeError(f"no valid {sex} body after 40 draws")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("out", type=Path)
    ap.add_argument("--count", type=int, default=48)
    ap.add_argument("--seed", type=int, default=20261203)
    ap.add_argument("--size", default="960x1280", help="WIDTHxHEIGHT, a 3:4 portrait frame")
    ap.add_argument("--profile", choices=sorted(PROFILES), default="standard")
    ap.add_argument("--front-deg", nargs=2, type=float, default=FRONT_DEG, metavar=("LO", "HI"), help="front arm angle range out from the sides, degrees")
    ap.add_argument("--side-deg", nargs=2, type=float, default=SIDE_DEG, metavar=("LO", "HI"))
    args = ap.parse_args(argv)
    profile = PROFILES[args.profile]
    width, height = (int(x) for x in args.size.split("x"))

    bodies = AnnyBodies(phenotypes="all" if profile.extras else "default")
    anthro = bodies.anthro
    args.out.mkdir(parents=True, exist_ok=True)
    for i in range(args.count):
        sex = "women" if i % 2 == 0 else "men"
        rng = np.random.default_rng([args.seed, i])
        data, front, side = make_subject(bodies, anthro, rng, sex, (width, height), profile, tuple(args.front_deg), tuple(args.side_deg))
        folder = args.out / f"subject_{i + 1:03d}_{sex}"
        folder.mkdir(exist_ok=True)
        cv2.imwrite(str(folder / "front.jpg"), front, [cv2.IMWRITE_JPEG_QUALITY, 92])
        cv2.imwrite(str(folder / "side.jpg"), side, [cv2.IMWRITE_JPEG_QUALITY, 92])
        (folder / "truth.json").write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        print(f"{folder.name}: {data['height_cm']} cm, bmi {data['meta']['bmi_anny']}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
