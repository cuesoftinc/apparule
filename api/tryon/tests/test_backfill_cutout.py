"""tools/backfill_cutout: lists the portrait jpgs without a png, writes the png beside them, never touches a jpg."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

pytest.importorskip("numpy")
pytest.importorskip("scipy")
pytest.importorskip("PIL")

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import backfill_cutout  # noqa: E402

PNG = b"\x89PNG\r\n\x1a\n-cut"


def tree(tmp_path: Path) -> tuple[Path, list[str]]:
    base = tmp_path / "apparule/stg/media/tryon-render/acct"
    base.mkdir(parents=True)
    (base / "portrait-old.jpg").write_bytes(b"jpg-old")
    (base / "portrait-done.jpg").write_bytes(b"jpg-done")
    (base / "portrait-done.png").write_bytes(b"png-done")
    (base / "try-on.jpg").write_bytes(b"jpg-try-on")  # not in the portrait list
    keys = ["apparule/stg/media/tryon-render/acct/portrait-old.jpg", "apparule/stg/media/tryon-render/acct/portrait-done.jpg", "apparule/stg/media/other/x.jpg"]
    return tmp_path, keys


def test_only_listed_portraits_without_a_png_are_pending(tmp_path):
    root, keys = tree(tmp_path)
    assert [p.name for p in backfill_cutout.pending(root, keys)] == ["portrait-old.jpg"]


def test_a_dry_run_counts_and_writes_nothing(tmp_path):
    root, keys = tree(tmp_path)
    count, written = backfill_cutout.run(root, keys, dry_run=True, cut=lambda b: PNG)
    assert (count, written) == (1, []) and not (root / keys[0]).with_suffix(".png").exists()


def test_the_png_is_written_beside_the_untouched_jpg(tmp_path):
    root, keys = tree(tmp_path)
    count, written = backfill_cutout.run(root, keys, dry_run=False, cut=lambda b: PNG)
    jpg = root / keys[0]
    assert count == 1 and len(written) == 1 and jpg.read_bytes() == b"jpg-old" and jpg.with_suffix(".png").read_bytes() == PNG
    assert (root / keys[1]).with_suffix(".png").read_bytes() == b"png-done"  # an existing png is never replaced


def test_a_picture_that_cannot_be_cut_out_is_left_as_it_was(tmp_path):
    root, keys = tree(tmp_path)
    count, written = backfill_cutout.run(root, keys, dry_run=False, cut=lambda b: None)
    assert (count, written) == (1, []) and not (root / keys[0]).with_suffix(".png").exists()


def test_main_prints_the_count_on_a_dry_run(tmp_path, capsys):
    root, keys = tree(tmp_path)
    listing = tmp_path / "keys.txt"
    listing.write_text("\n".join(keys), encoding="utf-8")
    assert backfill_cutout.main(["--root", str(root), "--portraits", str(listing), "--dry-run"]) == 0
    assert capsys.readouterr().out.startswith("1 portrait jpg(s) without a png")
