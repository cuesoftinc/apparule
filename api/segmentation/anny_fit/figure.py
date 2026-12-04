"""A contact sheet of the fitted bodies' outlines over the photos, front and side, for a few subjects of a set and optionally a photo of a real person.

    python -m anny_fit.figure DATA_DIR OUT.png --pick 0 11 22 33 44 55 [--typed] [--photo PATH --photo-height 168 --photo-side 0]
        [--also DIR:0,1 ...]

Each subject is fitted from its two photos and its height only (the truth is read for the caption's errors, never to fit). The outline is the
fitted body, posed with the refined arms and projected through the refined camera of that photo (anny_fit/overlay.py). A capture the fit
refuses is shown without an outline and says why. `--photo` is one photo of an unscored sample (origin unknown) used as the front view with the
side photo of the subject at `--photo-side` of DATA_DIR, so the pair is two photos of two bodies; it is shown only to see what the fit does with
a photo unlike the training photos. Each `--also DIR:POS,POS` adds subjects of another set (the arm sets). The sheet is at most 1400 px wide.
"""

import argparse
import sys
from pathlib import Path

import cv2
import numpy as np

from anny_fit import overlay
from anny_fit.dataset import detect_subject
from anny_fit.estimate import AnnyFit
from anny_fit.features import raw_features
from anny_fit.observations import from_detection
from benchmark.dataset import load_dataset
from benchmark.run import height_for

LABEL = ("bust", "chest", "waist", "hip", "thigh", "skirt_length", "trouser_length")


def fit_photos(fit: AnnyFit, dets, sex: str, height_cm: float):
    dilate = fit.refine_config.mask_dilate
    obs = {"front": from_detection(dets[0], dilate), "side": from_detection(dets[1], dilate)}
    return fit.fit(raw_features(*dets), height_cm, sex, obs)


def outlines(fit: AnnyFit, result, photos: list[np.ndarray], dets) -> tuple[list[np.ndarray], list[float | None]]:
    """The photos with the fitted outline drawn on (the photo as it is when the capture was refused), and each view's overlap with the mask."""
    if result.refinement is None:
        return photos, [None, None]
    out, ious = [], []
    for view, photo, det in zip(("front", "side"), photos, dets, strict=True):
        size = (photo.shape[1], photo.shape[0])
        uv, faces = overlay.project_view(fit.model, result.refinement, view, size)
        sil = overlay.silhouette(uv, faces, size)
        out.append(overlay.draw_outline(photo, sil))
        ious.append(overlay.overlap(sil, det.mask))
    return out, ious


def read(path: Path) -> np.ndarray:
    return cv2.imdecode(np.frombuffer(path.read_bytes(), np.uint8), cv2.IMREAD_COLOR)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("data", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--pick", type=int, nargs="*", default=[], help="positions in the set, 0-based")
    ap.add_argument("--typed", action="store_true", help="fit with the typed height instead of the exact stature")
    ap.add_argument("--photo", type=Path, default=None, help="an unscored sample photo, used as the front view")
    ap.add_argument("--photo-side", type=int, default=0, help="the position in DATA_DIR of the subject whose side photo goes with --photo")
    ap.add_argument("--also", nargs="*", default=[], metavar="DIR:POS,POS", help="subjects of other sets, shown after the picks of DATA_DIR")
    ap.add_argument("--photo-height", type=float, default=168.0)
    ap.add_argument("--photo-sex", default="women", choices=("women", "men"))
    ap.add_argument("--models", type=Path, default=None)
    ap.add_argument("--title", default=None)
    args = ap.parse_args(argv)

    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    from benchmark.run import build_pipeline

    subjects = load_dataset(args.data)
    fit = AnnyFit(args.models)
    _, analyzer = build_pipeline()
    try:
        panels = []  # (photos, title per view, caption per view)
        picks = [(subjects, i) for i in args.pick]
        for spec in args.also:
            folder, _, positions = spec.rpartition(":")
            other = load_dataset(Path(folder))
            picks += [(other, int(i)) for i in positions.split(",")]
        for pool, i in picks:
            s = pool[i]
            h = height_for(s, "typed" if args.typed else "exact")
            dets = detect_subject(analyzer, s.path)
            result = fit_photos(fit, dets, s.sex, h)
            photos = [read(s.path / f"{v}.jpg") for v in ("front", "side")]
            images, ious = outlines(fit, result, photos, dets)
            errors = {n: result.measures[n] - s.truth_cm[n] for n in LABEL if n in s.truth_cm and n in result.measures}
            titles = [
                f"{s.id.replace('subject_', '')}  {s.height_cm:.0f} cm  {v}" + ("" if iou is None else f"  overlap {iou:.2f}")
                for v, iou in zip(("front", "side"), ious, strict=True)
            ]
            shown = list(errors.items())
            captions = (
                [f"REFUSED: {result.refused} (agreement {result.agreement:.2f})"] * 2
                if result.refused
                else ["  ".join(f"{n} {e:+.1f}" for n, e in shown[:4]), "  ".join(f"{n} {e:+.1f}" for n, e in shown[4:])]
            )
            panels.append((images, titles, captions))
        if args.photo:
            photo = read(args.photo)
            donor = subjects[args.photo_side]
            side_photo = read(donor.path / "side.jpg")
            dets = (detect_subject_image(analyzer, photo), detect_subject_image(analyzer, side_photo))
            result = fit_photos(fit, dets, args.photo_sex, args.photo_height)
            images, ious = outlines(fit, result, [photo, side_photo], dets)
            caption = f"REFUSED: {result.refused} (agreement {result.agreement:.2f}, floor {fit.meta['confidence_floor']:.2f})" if result.refused else "measured (not refused)"
            panels.append(
                (
                    images,
                    [f"SAMPLE PHOTO (unscored, origin unknown) as front, {args.photo_height:.0f} cm typed", f"side of {donor.id.replace('subject_', '')} (another body)"],
                    [caption, "synthetic"],
                )
            )

        cols = 4
        rows = int(np.ceil(len(panels) * 2 / cols))
        fig, axes = plt.subplots(rows, cols, figsize=(13.6, rows * 5.05), dpi=100)
        axes = np.atleast_2d(axes)
        for k, (images, titles, captions) in enumerate(panels):
            for v in range(2):
                ax = axes[(2 * k + v) // cols, (2 * k + v) % cols]
                ax.imshow(cv2.cvtColor(images[v], cv2.COLOR_BGR2RGB))
                ax.set_xticks([])
                ax.set_yticks([])
                ax.set_title(titles[v], fontsize=8)
                ax.set_xlabel(captions[v], fontsize=7)
        for ax in axes.ravel()[len(panels) * 2 :]:
            ax.axis("off")
        title = args.title or ("SYNTHETIC (the last two panels pair an unscored sample photo with a synthetic side)" if args.photo else "SYNTHETIC")
        fig.suptitle(f"{title}: the fitted Anny body (green) over each photo; errors in cm, estimate minus tape", fontsize=10)
        fig.tight_layout(rect=(0, 0, 1, 0.98))
        args.out.parent.mkdir(parents=True, exist_ok=True)
        fig.savefig(args.out, dpi=100)
    finally:
        analyzer.close()
    print(f"wrote {args.out}", file=sys.stderr)
    return 0


def detect_subject_image(analyzer, image: np.ndarray):
    det = analyzer.analyze(image)
    if det.people == 0 or det.mask is None or not det.mask.any():
        raise SystemExit("no person in the photo")
    return det


if __name__ == "__main__":
    raise SystemExit(main())
