"""Does the refusal hold through the real pipeline? One photo of someone else's body, or a photo with no body, paired with synthetic views.

    python -m anny_fit.probe --photo PHOTO --height 168 --sex women --sides DATA_DIR [--limit 64] [--other IMAGE ...]

Every pairing goes through `CapturePipeline._measure` exactly as the service runs it (decode, QC, then the estimator), so a photo QC already
fails never reaches the estimator, and one that does is refused or measured by the envelope, the agreement floor, the tape and the fit.
`--photo` is paired as the front view with the side photo of every subject of DATA_DIR; each `--other` image (a photo with no body in it)
is paired with itself, as a front view with a synthetic side, and as a side view with a synthetic front; a folder stands for every .jpg, .jpeg
and .png in it and is tallied as one. `--variants SEED` replaces each such image by five of its variants (three random crops at 100%, 60% and 35%
of its sides, a quarter turn and a mirror image, each resized to 960 by 1280), so a pose model's chance hits on scenery are counted over more frames.
`--squash FACTOR` narrows every subject's front photo to FACTOR of its width (a picture squeezed by a bad resize) and pairs it with the subject's
own side; `--turn DEGREES` turns every subject's front photo, then its side photo, by DEGREES (a camera turned a quarter or tilted; the other view stays upright);
`--cross-sex` pairs each subject's front with the side of every subject of the other sex (two different people, as when the wrong side
photo is uploaded). Prints one line of outcome counts per photo, folder or mode. The photos stay on the machine; nothing is written.
"""

import argparse
import sys
from collections import Counter
from pathlib import Path

import cv2
import numpy as np

from benchmark.dataset import load_dataset
from benchmark.fields import TEMPLATES
from benchmark.run import build_pipeline

IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png"}
VARIANT_SIZE = (960, 1280)  # width, height
CROP_SCALES = (1.0, 0.6, 0.35)


def outcome(pipeline, images: dict[str, bytes], height_cm: float, sex: str) -> str:
    """measured, or the QC code and pose that failed, with the estimator's own reason for a refusal."""
    msg = {"height_cm": height_cm, "template": sex, "measures": [{"name": n} for n in TEMPLATES[sex]]}
    result = pipeline._measure(images, msg)
    if result["status"] == "measured":
        return "measured"
    qc = result["qc"]
    why = getattr(pipeline, "last_refusal", None) if qc["code"] == "not_measurable" else None
    return f"{qc['code']} ({qc['pose']}" + (f", {why})" if why else ")")


def image_paths(paths: list[Path]) -> list[Path]:
    """Each file as given, each folder as its images in name order."""
    out = []
    for p in paths:
        out += sorted(f for f in p.iterdir() if f.suffix.lower() in IMAGE_SUFFIXES) if p.is_dir() else [p]
    return out


def variants(data: bytes, seed: int) -> list[bytes]:
    """Five variants of one encoded image: three random crops (CROP_SCALES of each side), a quarter turn and a mirror image, all VARIANT_SIZE JPEGs."""
    image = cv2.imdecode(np.frombuffer(data, dtype=np.uint8), cv2.IMREAD_COLOR)
    rng = np.random.default_rng(seed)
    h, w = image.shape[:2]
    frames = []
    for scale in CROP_SCALES:
        ch, cw = int(h * scale), int(w * scale)
        y, x = int(rng.integers(0, h - ch + 1)), int(rng.integers(0, w - cw + 1))
        frames.append(image[y : y + ch, x : x + cw])
    frames += [np.rot90(image), image[:, ::-1]]
    return [cv2.imencode(".jpg", cv2.resize(np.ascontiguousarray(f), VARIANT_SIZE, interpolation=cv2.INTER_CUBIC))[1].tobytes() for f in frames]


def squash(data: bytes, factor: float) -> bytes:
    """An encoded image narrowed to `factor` of its width, its height unchanged."""
    image = cv2.imdecode(np.frombuffer(data, dtype=np.uint8), cv2.IMREAD_COLOR)
    h, w = image.shape[:2]
    return cv2.imencode(".jpg", cv2.resize(image, (max(1, round(w * factor)), h), interpolation=cv2.INTER_AREA))[1].tobytes()


def turn(data: bytes, degrees: float) -> bytes:
    """An encoded image turned by `degrees` (counter-clockwise): a quarter turn exactly, any other angle on a grey canvas big enough to hold it."""
    image = cv2.imdecode(np.frombuffer(data, dtype=np.uint8), cv2.IMREAD_COLOR)
    h, w = image.shape[:2]
    if degrees % 90 == 0:
        turned = np.ascontiguousarray(np.rot90(image, int(degrees // 90) % 4))
    else:
        m = cv2.getRotationMatrix2D((w / 2, h / 2), degrees, 1.0)
        cos, sin = abs(m[0, 0]), abs(m[0, 1])
        nw, nh = int(h * sin + w * cos), int(h * cos + w * sin)
        m[0, 2] += nw / 2 - w / 2
        m[1, 2] += nh / 2 - h / 2
        turned = cv2.warpAffine(image, m, (nw, nh), borderValue=(200, 200, 200))
    return cv2.imencode(".jpg", turned)[1].tobytes()


def cross_sex_pairs(subjects: list) -> list[tuple]:
    """(front subject, side subject) for every pair of subjects of different sex, in name order."""
    return [(a, b) for a in subjects for b in subjects if a.sex != b.sex]


def tally(name: str, outcomes: list[str]) -> None:
    counts = Counter(outcomes)
    print(f"{name}: {len(outcomes)} pairings; " + "; ".join(f"{k} {v}" for k, v in sorted(counts.items())))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--photo", type=Path, default=None, help="a photo of a body, paired as the front view")
    ap.add_argument("--height", type=float, default=168.0)
    ap.add_argument("--sex", choices=sorted(TEMPLATES), default="women")
    ap.add_argument("--sides", type=Path, required=True, help="a benchmark folder whose side photos the others are paired with")
    ap.add_argument("--limit", type=int, default=0, help="pair with the first N subjects only")
    ap.add_argument("--other", type=Path, nargs="*", default=[], help="photos with no body in them, or folders of them")
    ap.add_argument("--variants", type=int, default=None, metavar="SEED", help="count five variants of each --other image instead of the image itself")
    ap.add_argument("--squash", type=float, default=None, metavar="FACTOR", help="each subject's front photo narrowed to FACTOR of its width, with its own side")
    ap.add_argument("--turn", type=float, default=None, metavar="DEGREES", help="each subject's front photo, then its side photo, turned by DEGREES, the other view upright")
    ap.add_argument("--cross-sex", action="store_true", help="each subject's front photo with the side photo of every subject of the other sex")
    ap.add_argument("--method", default="anny_fit_v1")
    args = ap.parse_args(argv)

    subjects = load_dataset(args.sides)
    if args.limit:
        subjects = subjects[: args.limit]
    pipeline, analyzer = build_pipeline(args.method)
    try:
        if args.photo:
            photo = args.photo.read_bytes()
            tally(f"{args.photo.name} as front with each subject's side", [outcome(pipeline, {"front": photo, "side": s.image("side")}, args.height, args.sex) for s in subjects])
        if args.squash is not None:
            narrowed = [(squash(s.image("front"), args.squash), s) for s in subjects]
            tally(f"each front at {args.squash:.0%} width with its own side", [outcome(pipeline, {"front": f, "side": s.image("side")}, s.height_cm, s.sex) for f, s in narrowed])
        if args.turn is not None:
            for view, other in (("front", "side"), ("side", "front")):
                tally(
                    f"each {view} turned {args.turn:g} degrees with its own {other}",
                    [outcome(pipeline, {view: turn(s.image(view), args.turn), other: s.image(other)}, s.height_cm, s.sex) for s in subjects],
                )
        if args.cross_sex:
            pairs = cross_sex_pairs(subjects)
            tally(
                "each front with the side of a subject of the other sex",
                [outcome(pipeline, {"front": a.image("front"), "side": b.image("side")}, a.height_cm, a.sex) for a, b in pairs],
            )
        for arg in args.other:
            blobs = [path.read_bytes() for path in image_paths([arg])]
            if args.variants is not None:
                blobs = [v for b in blobs for v in variants(b, args.variants)]
            tally(f"{arg.name} as both views", [outcome(pipeline, {"front": d, "side": d}, args.height, args.sex) for d in blobs])
            tally(f"{arg.name} as front with each subject's side", [outcome(pipeline, {"front": d, "side": s.image("side")}, args.height, s.sex) for d in blobs for s in subjects])
            tally(f"{arg.name} as side with each subject's front", [outcome(pipeline, {"front": s.image("front"), "side": d}, s.height_cm, s.sex) for d in blobs for s in subjects])
    finally:
        analyzer.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
