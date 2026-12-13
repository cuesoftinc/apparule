"""One-off: cut out the portraits made before the worker did (opaque .jpg, no .png beside them).

Works on a folder (a local copy of the bucket, e.g. from `gcloud storage cp -r`), never on a bucket. `--portraits` is a file of the portrait picture keys, one per
line, relative to the folder: the keys alone cannot tell a portrait from a try-on picture, so the list comes from the database
(`SELECT image_key FROM try_on_render WHERE purpose = 'portrait' AND image_key LIKE '%.jpg'`). A jpg is never deleted or changed; the .png is written beside it with
the same function the worker uses. The database row keeps pointing at the .jpg until it is switched to the printed .png key.

    python tools/backfill_cutout.py --root DIR --portraits keys.txt [--dry-run]
"""

from __future__ import annotations

import argparse
import sys
from collections.abc import Callable
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from tryon.cutout import cut_out  # noqa: E402


def pending(root: Path, keys: list[str]) -> list[Path]:
    """The listed portrait jpgs that are under `tryon-render/` in [root] and have no .png beside them."""
    found = []
    for key in keys:
        jpg = root / key
        if jpg.suffix == ".jpg" and "tryon-render" in jpg.parts and jpg.is_file() and not jpg.with_suffix(".png").exists():
            found.append(jpg)
    return found


def run(root: Path, keys: list[str], dry_run: bool, cut: Callable[[bytes], bytes | None] = cut_out) -> tuple[int, list[tuple[Path, Path]]]:
    """(how many are pending, the (jpg, png) pairs written); nothing is written on a dry run."""
    todo = pending(root, keys)
    written = []
    if not dry_run:
        for jpg in todo:
            png = cut(jpg.read_bytes())
            if png is None:
                continue  # left as the opaque jpg
            target = jpg.with_suffix(".png")
            target.write_bytes(png)
            written.append((jpg, target))
    return len(todo), written


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--portraits", type=Path, required=True)
    parser.add_argument("--dry-run", action="store_true", help="print the count and write nothing")
    args = parser.parse_args(argv)
    keys = [line.strip() for line in args.portraits.read_text(encoding="utf-8").splitlines() if line.strip()]
    count, written = run(args.root, keys, args.dry_run)
    print(f"{count} portrait jpg(s) without a png")
    for jpg, png in written:
        print(f"{jpg.relative_to(args.root)} -> {png.relative_to(args.root)}")
    if not args.dry_run:
        print(f"{len(written)} cut out, {count - len(written)} left as they were")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
