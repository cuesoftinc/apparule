"""A contact sheet of the fitted bodies' outlines over the photos, front and side, for a few subjects of a set.

    python -m anny_fit.figure DATA_DIR OUT.png --pick 0 11 22 33 44 55 [--typed]

Each subject is fitted from its two photos and its height only (the truth is read for the caption's errors, never to fit). The outline is the
fitted body, posed with the arm angle read from the front photo (8 degrees on the side photo), placed on the person's mask by height and
centre line (anny_fit/overlay.py). The sheet is at most 1400 px wide.
"""

import argparse
import sys
from pathlib import Path

import cv2
import numpy as np

from anny_fit import overlay
from anny_fit.dataset import detect_subject
from anny_fit.features import raw_features
from anny_fit.fit import AnnyFit
from benchmark.dataset import load_dataset
from benchmark.run import height_for

LABEL = ("bust", "chest", "waist", "hip", "thigh", "skirt_length", "trouser_length")


def panel(fit: AnnyFit, folder: Path, sex: str, height_cm: float, truth_cm: dict[str, float], analyzer):
    dets = detect_subject(analyzer, folder)
    result = fit.fit(raw_features(*dets), height_cm, sex)
    builder = fit.builder
    photos = [cv2.imdecode(np.frombuffer((folder / f"{v}.jpg").read_bytes(), np.uint8), cv2.IMREAD_COLOR) for v in ("front", "side")]
    out, ious = [], []
    for view, photo, det, deg in zip(("front", "side"), photos, dets, (result.arm_deg, overlay.SIDE_ARM_DEG), strict=True):
        sil = overlay.silhouette(builder.posed(result.params, deg), builder.bodies.faces, view, det.mask)
        out.append(overlay.draw_outline(photo, sil))
        ious.append(overlay.overlap(sil, det.mask))
    errors = {n: result.measures[n] - truth_cm[n] for n in LABEL if n in truth_cm and n in result.measures}
    return out, ious, errors, result


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("data", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--pick", type=int, nargs="+", required=True, help="positions in the set, 0-based")
    ap.add_argument("--typed", action="store_true", help="fit with the typed height instead of the exact stature")
    ap.add_argument("--models", type=Path, default=None)
    ap.add_argument("--title", default="SYNTHETIC")
    args = ap.parse_args(argv)

    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    from benchmark.run import build_pipeline

    subjects = load_dataset(args.data)
    fit = AnnyFit(args.models)
    _, analyzer = build_pipeline()
    try:
        picks = [subjects[i] for i in args.pick]
        cols = 4
        rows = int(np.ceil(len(picks) * 2 / cols))
        fig, axes = plt.subplots(rows, cols, figsize=(13.6, rows * 5.05), dpi=100)
        axes = np.atleast_2d(axes)
        for k, s in enumerate(picks):
            h = height_for(s, "typed" if args.typed else "exact")
            images, ious, errors, _ = panel(fit, s.path, s.sex, h, s.truth_cm, analyzer)
            for v, (img, iou) in enumerate(zip(images, ious, strict=True)):
                ax = axes[(2 * k + v) // cols, (2 * k + v) % cols]
                ax.imshow(cv2.cvtColor(img, cv2.COLOR_BGR2RGB))
                ax.set_xticks([])
                ax.set_yticks([])
                title = f"{s.id.replace('subject_', '')}  {s.height_cm:.0f} cm  {('front', 'side')[v]}  overlap {iou:.2f}"
                ax.set_title(title, fontsize=8)
                if v == 0:
                    ax.set_xlabel("  ".join(f"{n} {e:+.1f}" for n, e in list(errors.items())[:4]), fontsize=7)
                else:
                    ax.set_xlabel("  ".join(f"{n} {e:+.1f}" for n, e in list(errors.items())[4:]), fontsize=7)
        for ax in axes.ravel()[len(picks) * 2 :]:
            ax.axis("off")
        fig.suptitle(f"{args.title}: the fitted Anny body (green) over each photo; errors in cm, estimate minus tape", fontsize=10)
        fig.tight_layout(rect=(0, 0, 1, 0.98))
        args.out.parent.mkdir(parents=True, exist_ok=True)
        fig.savefig(args.out, dpi=100)
    finally:
        analyzer.close()
    print(f"wrote {args.out}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
