"""Samples Anny bodies, takes their tape measurements and renders front and side photos.

    python -m benchmark.synth.generate OUT_DIR [--count 48] [--seed 20261203] [--size 960x1280]
        [--profile standard|heldout] [--front-deg LO HI] [--side-deg LO HI]

One folder per subject (front.jpg, side.jpg, truth.json). The truth is taped on the body with both arms hanging
(anny_fit.body.DOWN_DEG), the posture a tailor and ANSUR II tape in, whatever pose the photos show (sets drawn before
7 Dec 2026 were taped on the front-pose mesh; benchmark/synth/retape.py re-tapes them). Profile `heldout` draws a wider range of bodies (race, cup size, firmness, muscle,
weight extremes) and is for scoring only: nothing is ever tuned on it. Profile `train-wide` is `train` with gender, age and
proportions drawn over the ranges the estimator's BodyBuilder allows (anny_fit/body.py), and front arms down to 12 degrees. Needs torch and anny
(requirements-benchmark.txt). Everything written is SYNTHETIC: a mannequin in a fitted top and
shorts on a plain wall, never a real person. Generated sets live outside the repository.
"""

import argparse
import json
import sys
from dataclasses import dataclass, replace
from pathlib import Path

import anny
import cv2
import numpy as np
import torch

from anny_fit.body import DOWN_DEG, arm_pose_dict, hang_arms
from benchmark.body_truth import TRUTH_DEFINITIONS, MeasureError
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
    """How bodies are drawn. Stature is (mean, sd, low, high) in cm by template; the rest are (low, high) ranges."""

    stature: dict[str, tuple[float, float, float, float]]
    age: tuple[float, float]
    muscle: tuple[float, float]
    weight: tuple[float, float]  # past 1 uses Anny's phenotype extrapolation, for heavier bodies
    proportions: tuple[float, float]
    bmi: tuple[float, float]  # Anny's own estimate (mass at a fixed density), a guard against a degenerate draw
    slack: float  # how far outside the vault advisory range a taped value may lie before the body is redrawn
    extras: bool = False  # draw race, cup size and firmness too (needs the model's "all" phenotypes)
    name: str = ""
    fill: tuple[float, float] = (0.72, 0.84)  # the body's share of the frame height: how far the camera stands
    noise: tuple[float, float] = (2.0, 4.0)  # sensor noise sigma
    shift: tuple[float, float] = (0.03, 0.015)  # frame shift, half-ranges as fractions of width and height
    varied_camera: tuple[tuple[float, float], tuple[float, float]] | None = (
        None  # (vertical field of view in degrees, camera height as a fraction of stature); drawn after the rest
    )
    random_colours: bool = False  # skin, top and shorts drawn as free colours instead of from the palettes
    pose_steps: int = 80  # optimiser steps that pose the arms; fewer is faster and lands within half a degree
    gender: tuple[tuple[float, float], tuple[float, float]] = ((0.9, 1.0), (0.0, 0.1))  # women, men: each sex's side of Anny's gender axis
    front_deg: tuple[float, float] | None = None  # the front arm angles this profile draws, when they differ from the command line's


STANDARD = Profile(
    stature={"women": (163.0, 7.0, 148.0, 184.0), "men": (176.0, 7.5, 160.0, 198.0)},
    age=(0.45, 0.62),
    muscle=(0.25, 0.75),
    weight=(0.15, 2.4),
    proportions=(0.3, 0.7),
    bmi=(15.0, 35.0),
    slack=SLACK,
    name="standard",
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
    name="heldout",
)
# Bodies for training a learned estimator: as wide as the held-out draw, with more varied cameras, light and clothes. Drawn
# from a different seed range from the benchmark sets; nothing in a benchmark set is ever drawn from this profile's seeds.
TRAIN = Profile(
    stature={"women": (163.0, 9.0, 140.0, 195.0), "men": (177.0, 9.5, 152.0, 206.0)},
    age=(0.3, 0.85),
    muscle=(0.0, 1.0),
    weight=(0.0, 3.0),
    proportions=(0.05, 0.95),
    bmi=(14.0, 42.0),
    slack=0.45,
    extras=True,
    name="train",
    fill=(0.66, 0.9),
    noise=(1.0, 5.0),
    shift=(0.05, 0.03),
    varied_camera=((54.0, 68.0), (0.55, 0.88)),
    random_colours=True,
    pose_steps=36,
)
# The training draw widened to what BodyBuilder allows (gender within its side, proportions 0 to 1) and to old age (age 0.3, the trained
# lower end, to 1.0, Anny's "old"), with front arms from 12 degrees: real people fitted in these ranges sit at the trained ranges' limits
# (docs/measurement/dataset-validation.md C1, C6), and the arms-low benchmark set misses at 15 to 24 degrees.
TRAIN_WIDE = replace(TRAIN, name="train-wide", gender=((0.5, 1.0), (0.0, 0.5)), age=(0.3, 1.0), proportions=(0.0, 1.0), front_deg=(12.0, 80.0))
PROFILES = {"standard": STANDARD, "heldout": HELDOUT, "train": TRAIN, "train-wide": TRAIN_WIDE}


def sample_params(rng: np.random.Generator, template: str, profile: Profile) -> tuple[dict[str, float], float]:
    feminine = rng.uniform(*profile.gender[0 if template == "women" else 1])
    params = dict(
        gender=float(feminine),
        age=float(rng.uniform(*profile.age)),
        muscle=float(rng.uniform(*profile.muscle)),
        weight=float(rng.uniform(*profile.weight)),
        height=0.5,
        proportions=float(rng.uniform(*profile.proportions)),
    )
    if profile.extras:
        african, asian, caucasian = (float(x) for x in rng.dirichlet([0.7, 0.7, 0.7]))
        params |= dict(cupsize=float(rng.uniform(0.0, 1.0)), firmness=float(rng.uniform(0.0, 1.0)), african=african, asian=asian, caucasian=caucasian)
    mean, sd, lo, hi = profile.stature[template]
    return params, float(np.clip(rng.normal(mean, sd), lo, hi))


def hanging_pose(bodies: AnnyBodies, params: dict[str, float]) -> dict[str, torch.Tensor]:
    """The truth's pose: both arms hanging DOWN_DEG from the sides, solved to convergence the way the estimator's tape hangs them (anny_fit.body)."""
    return arm_pose_dict(hang_arms(bodies.model, bodies._shape(params), DOWN_DEG))


def draw_look(rng: np.random.Generator, profile: Profile) -> Look:
    """Clothes, light, framing and camera of one subject's photos, drawn as the profile says."""
    if profile.random_colours:
        skin, top, bottom = (tuple(int(c) for c in rng.integers(40, 235, 3)) for _ in range(3))
    else:
        skin, top, bottom = SKIN[int(rng.integers(len(SKIN)))], TOPS[int(rng.integers(len(TOPS)))], BOTTOMS[int(rng.integers(len(BOTTOMS)))]
    look = Look(
        skin_bgr=skin,
        top_bgr=top,
        bottom_bgr=bottom,
        fill=float(rng.uniform(*profile.fill)),
        light=(float(rng.uniform(0.2, 0.5)), float(rng.uniform(0.4, 0.7))),
        noise_sigma=float(rng.uniform(*profile.noise)),
        shift=(float(rng.uniform(-profile.shift[0], profile.shift[0])), float(rng.uniform(-profile.shift[1], profile.shift[1]))),
    )
    if profile.varied_camera:
        (v_lo, v_hi), (c_lo, c_hi) = profile.varied_camera
        look = replace(look, vfov_deg=float(rng.uniform(v_lo, v_hi)), camera_height=float(rng.uniform(c_lo, c_hi)))
    return look


def make_subject(
    bodies: AnnyBodies,
    anthro,
    rng: np.random.Generator,
    template: str,
    size: tuple[int, int],
    profile: Profile = STANDARD,
    front_deg_range: tuple[float, float] = FRONT_DEG,
    side_deg_range: tuple[float, float] = SIDE_DEG,
) -> tuple[dict, np.ndarray, np.ndarray]:
    """One subject: its truth.json content and the two photos. Resamples until every field can be taped and reads inside the vault's advisory range."""
    for _ in range(40):
        params, stature = sample_params(rng, template, profile)
        params = bodies.fit_height(params, stature)
        rest = bodies.build(params)
        with torch.no_grad():
            bmi = float(anthro(torch.tensor(rest.vertices, dtype=torch.float32)[None])["bmi"][0])
        if not profile.bmi[0] <= bmi <= profile.bmi[1]:
            continue
        front_deg, side_deg = float(rng.uniform(*(profile.front_deg or front_deg_range))), float(rng.uniform(*side_deg_range))
        front = bodies.build(params, arm_pose(bodies, params, front_deg, profile.pose_steps))
        down = bodies.build(params, hanging_pose(bodies, params))
        try:
            tape = bodies.tape(down)  # the truth is taped with the arms hanging, as a tailor tapes
            truth = tape.measure(template)
        except MeasureError as e:
            print(f"  resampling: {e}", file=sys.stderr)
            continue
        if odd := out_of_range(truth.cm, profile.slack):
            print(f"  resampling: outside the vault advisory range: {odd}", file=sys.stderr)
            continue
        side = bodies.build(params, arm_pose(bodies, params, side_deg, profile.pose_steps))
        look = draw_look(rng, profile)
        seed = int(rng.integers(1 << 31))
        img_front = render(front.vertices, bodies.faces, "front", bodies.region, look, size, seed)
        img_side = render(side.vertices, bodies.faces, "side", bodies.region, look, size, seed + 1)
        data = {
            "schema": 1,
            "source": "synthetic-anny",
            "label": "SYNTHETIC: an Anny mesh, taped with the arms hanging, rendered; not a real person",
            "sex": template,
            "height_cm": round(tape.stature * 100, 1),
            "measures": truth.cm,
            "meta": {
                "anny_version": anny.__version__,
                "profile": profile.name,
                "phenotype": {k: round(v, 4) for k, v in params.items()},
                "bmi_anny": round(bmi, 1),
                "arm_abduction_deg": {"front": round(front_deg, 1), "side": round(side_deg, 1)},
                "truth_pose": f"arms hanging {DOWN_DEG:g} degrees from the sides (anny_fit.body.DOWN_DEG)",
                "truth_definitions": TRUTH_DEFINITIONS,
                "landmark_heights_cm": {k: round((v - tape.floor) * 100, 1) for k, v in truth.landmarks.items()},
                "frame_px": list(size),
                "camera": {"vfov_deg": round(look.vfov_deg, 1), "camera_height": round(look.camera_height, 3), "fill": round(look.fill, 3)},
            },
        }
        return data, img_front, img_side
    raise RuntimeError(f"no valid {template} body after 40 draws")


_WORKER: dict = {}


def _init_worker(phenotypes: str, args: dict) -> None:
    torch.set_num_threads(1)
    _WORKER["bodies"] = AnnyBodies(phenotypes=phenotypes)
    _WORKER["args"] = args


def write_subject(bodies: AnnyBodies, i: int, args: dict) -> str:
    """Subject number `i` (0-based) of a set: the same folder whatever process draws it, because its rng is seeded by (seed, i)."""
    template = "women" if i % 2 == 0 else "men"
    folder = Path(args["out"]) / f"subject_{i + 1:0{args['digits']}d}_{template}"
    if args.get("skip_existing") and (folder / "truth.json").exists():
        return folder.name
    rng = np.random.default_rng([args["seed"], i])
    profile = PROFILES[args["profile"]]
    data, front, side = make_subject(bodies, bodies.anthro, rng, template, tuple(args["size"]), profile, tuple(args["front_deg"]), tuple(args["side_deg"]))
    folder.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(folder / "front.jpg"), front, [cv2.IMWRITE_JPEG_QUALITY, 92])
    cv2.imwrite(str(folder / "side.jpg"), side, [cv2.IMWRITE_JPEG_QUALITY, 92])
    (folder / "truth.json").write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {folder.name}", file=sys.stderr, flush=True)
    return folder.name


def _work(i: int) -> str:
    return write_subject(_WORKER["bodies"], i, _WORKER["args"])


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("out", type=Path)
    ap.add_argument("--count", type=int, default=48)
    ap.add_argument("--start", type=int, default=0, help="the number of the first subject (0-based); a set can be drawn in pieces")
    ap.add_argument("--workers", type=int, default=1, help="processes drawing subjects at once")
    ap.add_argument("--seed", type=int, default=20261203)
    ap.add_argument("--skip-existing", action="store_true", help="leave subjects whose folder already has a truth.json (resume a set)")
    ap.add_argument("--digits", type=int, default=3, help="digits in the subject number of a folder name")
    ap.add_argument("--size", default="960x1280", help="WIDTHxHEIGHT, a 3:4 portrait frame")
    ap.add_argument("--profile", choices=sorted(PROFILES), default="standard")
    ap.add_argument("--front-deg", nargs=2, type=float, default=FRONT_DEG, metavar=("LO", "HI"), help="front arm angle range out from the sides, degrees")
    ap.add_argument("--side-deg", nargs=2, type=float, default=SIDE_DEG, metavar=("LO", "HI"))
    args = ap.parse_args(argv)
    profile = PROFILES[args.profile]
    width, height = (int(x) for x in args.size.split("x"))
    phenotypes = "all" if profile.extras else "default"
    job = dict(
        out=str(args.out),
        digits=args.digits,
        skip_existing=args.skip_existing,
        seed=args.seed,
        profile=args.profile,
        size=(width, height),
        front_deg=tuple(args.front_deg),
        side_deg=tuple(args.side_deg),
    )
    args.out.mkdir(parents=True, exist_ok=True)
    indices = range(args.start, args.start + args.count)
    if args.workers > 1:
        import multiprocessing as mp

        with mp.get_context("spawn").Pool(args.workers, _init_worker, (phenotypes, job)) as pool:
            for _ in pool.imap_unordered(_work, indices, chunksize=4):
                pass
    else:
        bodies = AnnyBodies(phenotypes=phenotypes)
        for i in indices:
            write_subject(bodies, i, job)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
