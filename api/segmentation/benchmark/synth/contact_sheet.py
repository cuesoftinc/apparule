"""A contact sheet of front and side pairs from a synthetic set, labelled SYNTHETIC.

    python -m benchmark.synth.contact_sheet DATA_DIR OUT.png [--pairs 12]

Picks pairs evenly across stature, half women and half men; the sheet is at most 1400 px wide.
"""

import argparse
import json
from pathlib import Path

import cv2
import numpy as np

SHEET_WIDTH = 1400
COLUMNS = 3
BAND = 34


def pick(folders: list[Path], count: int) -> list[Path]:
    """`count` subjects, half of each sex, spread evenly over stature."""
    picked: list[Path] = []
    for sex in ("women", "men"):
        mine = sorted((f for f in folders if json.loads((f / "truth.json").read_text())["sex"] == sex), key=lambda f: json.loads((f / "truth.json").read_text())["height_cm"])
        want = count // 2
        picked += [mine[round(i * (len(mine) - 1) / max(want - 1, 1))] for i in range(want)] if len(mine) >= want else mine
    return picked


def tile(folder: Path, width: int) -> np.ndarray:
    data = json.loads((folder / "truth.json").read_text())
    half = width // 2
    pair = []
    for view in ("front", "side"):
        img = cv2.imread(str(folder / f"{view}.jpg"))
        pair.append(cv2.resize(img, (half, round(img.shape[0] * half / img.shape[1])), interpolation=cv2.INTER_AREA))
    body = np.hstack(pair)
    band = np.full((BAND, body.shape[1], 3), 245, dtype=np.uint8)
    label = f"SYNTHETIC  {folder.name.split('_', 2)[2]}  {data['height_cm']:.0f} cm  bmi {data['meta']['bmi_anny']:.0f}"
    cv2.putText(band, label, (8, 23), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (40, 40, 40), 1, cv2.LINE_AA)
    return np.vstack([band, body])


def sheet(folders: list[Path]) -> np.ndarray:
    width = SHEET_WIDTH // COLUMNS
    tiles = [tile(f, width) for f in folders]
    rows = []
    for i in range(0, len(tiles), COLUMNS):
        row = tiles[i : i + COLUMNS]
        row += [np.full_like(row[0], 245)] * (COLUMNS - len(row))
        rows.append(np.hstack(row))
    banner = np.full((44, rows[0].shape[1], 3), 235, dtype=np.uint8)
    cv2.putText(
        banner, "SYNTHETIC: Anny bodies rendered as phone photos (front left, side right), not real people", (8, 29), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (30, 30, 30), 1, cv2.LINE_AA
    )
    return np.vstack([banner, *rows])


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("data", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--pairs", type=int, default=12)
    args = ap.parse_args(argv)
    folders = sorted(p for p in args.data.iterdir() if (p / "truth.json").exists())
    img = sheet(pick(folders, args.pairs))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(args.out), img)
    print(f"{args.out}: {img.shape[1]}x{img.shape[0]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
