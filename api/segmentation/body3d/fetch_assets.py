"""Download the CC0 assets the body export uses and record their licences.

    python -m body3d.fetch_assets [--root DIR] [--hdri-resolution 4k]

Sources (all CC0 1.0):
  MakeHuman system assets  https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html
  Poly Haven studio_small_09 (Sergej Majboroda)  https://polyhaven.com/a/studio_small_09  licence https://polyhaven.com/license
"""

from __future__ import annotations

import argparse
import json
import shutil
import tempfile
import urllib.request
import zipfile
from pathlib import Path

from .assets import asset_root

MAKEHUMAN_ZIP = "https://files.makehumancommunity.org/asset_packs/makehuman_system_assets/makehuman_system_assets_cc0.zip"
MAKEHUMAN_PAGE = "https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html"
KEEP = ("hair", "eyebrows", "eyelashes", "eyes")
HDRI = {
    "name": "studio_small_09",
    "author": "Sergej Majboroda",
    "page": "https://polyhaven.com/a/studio_small_09",
    "licence": "CC0 1.0",
    "licence_url": "https://polyhaven.com/license",
}


def _download(url: str, dest: Path) -> None:
    with urllib.request.urlopen(url, timeout=120) as response, dest.open("wb") as out:
        shutil.copyfileobj(response, out)


def fetch(root: Path, hdri_resolution: str = "1k") -> Path:
    root.mkdir(parents=True, exist_ok=True)
    licences: dict[str, dict[str, str]] = {}
    with tempfile.TemporaryDirectory() as tmp:
        zip_path = Path(tmp) / "makehuman_system_assets_cc0.zip"
        _download(MAKEHUMAN_ZIP, zip_path)
        extract = Path(tmp) / "x"
        with zipfile.ZipFile(zip_path) as zf:
            zf.extractall(extract)
        target = root / "makehuman"
        for kind in KEEP:
            if (target / kind).exists():
                shutil.rmtree(target / kind)
            shutil.copytree(extract / kind, target / kind)
        pack = json.loads((extract / "packs" / "makehuman_system_assets.json").read_text())
        for name, meta in pack.items():
            if meta.get("type") in KEEP:
                licences[f"makehuman/{meta['type']}/{name}"] = {"licence": meta.get("license", ""), "author": meta.get("author", ""), "source": MAKEHUMAN_PAGE}
    hdri_dir = root / "hdri"
    hdri_dir.mkdir(exist_ok=True)
    hdri_file = hdri_dir / f"{HDRI['name']}_{hdri_resolution}.hdr"
    if not hdri_file.exists():
        _download(f"https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/{hdri_resolution}/{HDRI['name']}_{hdri_resolution}.hdr", hdri_file)
    licences[f"hdri/{hdri_file.name}"] = {"licence": HDRI["licence"], "author": HDRI["author"], "source": HDRI["page"], "licence_url": HDRI["licence_url"]}
    record = root / "LICENSES.json"
    existing = json.loads(record.read_text()) if record.exists() else {}
    existing.update(licences)
    record.write_text(json.dumps(existing, indent=2, sort_keys=True) + "\n")
    return record


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, default=None)
    parser.add_argument("--hdri-resolution", default="1k", choices=["1k", "2k", "4k"])
    args = parser.parse_args()
    record = fetch(args.root or asset_root(), args.hdri_resolution)
    print(f"assets ready; licences recorded in {record}")


if __name__ == "__main__":
    main()
