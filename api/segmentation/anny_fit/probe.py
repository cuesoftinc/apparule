"""Does the refusal hold through the real pipeline? One photo of someone else's body, or a photo with no body, paired with synthetic views.

    python -m anny_fit.probe --photo PHOTO --height 168 --sex women --sides DATA_DIR [--limit 64] [--other IMAGE ...]

Every pairing goes through `CapturePipeline._measure` exactly as the service runs it (decode, QC, then the estimator), so a photo QC already
fails never reaches the estimator, and one that does is refused or measured by the envelope, the agreement floor, the tape and the fit.
`--photo` is paired as the front view with the side photo of every subject of DATA_DIR; each `--other` image (a photo with no body in it)
is paired with itself, as a front view with a synthetic side, and as a side view with a synthetic front. Prints one line per outcome count.
The photos stay on the machine; nothing is written.
"""

import argparse
import sys
from collections import Counter
from pathlib import Path

from benchmark.dataset import load_dataset
from benchmark.fields import TEMPLATES
from benchmark.run import build_pipeline


def outcome(pipeline, images: dict[str, bytes], height_cm: float, sex: str) -> str:
    """measured, or the QC code and pose that failed, with the estimator's own reason for a refusal."""
    msg = {"height_cm": height_cm, "template": sex, "measures": [{"name": n} for n in TEMPLATES[sex]]}
    result = pipeline._measure(images, msg)
    if result["status"] == "measured":
        return "measured"
    qc = result["qc"]
    why = getattr(pipeline.last_fit, "refused", None) if qc["code"] == "not_measurable" else None
    return f"{qc['code']} ({qc['pose']}" + (f", {why})" if why else ")")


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
    ap.add_argument("--other", type=Path, nargs="*", default=[], help="photos with no body in them")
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
        for path in args.other:
            data = path.read_bytes()
            tally(f"{path.name} as both views", [outcome(pipeline, {"front": data, "side": data}, args.height, args.sex)])
            tally(f"{path.name} as front with each subject's side", [outcome(pipeline, {"front": data, "side": s.image("side")}, args.height, s.sex) for s in subjects])
            tally(f"{path.name} as side with each subject's front", [outcome(pipeline, {"front": s.image("front"), "side": data}, s.height_cm, s.sex) for s in subjects])
    finally:
        analyzer.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
