"""Build the six review bodies (three per sex) from Anny and save them as .npz."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tryon.anny_body import PRESETS, build_anny_body  # noqa: E402


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, required=True)
    out = ap.parse_args().out
    out.mkdir(parents=True, exist_ok=True)
    for name, (sex, params) in PRESETS.items():
        body = build_anny_body(name, sex, params, 36.0 if sex == "male" else 28.0)
        body.save(out / f"{name}.npz")
        print(name, round(body.height, 1), flush=True)


if __name__ == "__main__":
    main()
