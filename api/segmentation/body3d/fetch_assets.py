"""Download the CC0 assets the body export uses and record their licences.

    python -m body3d.fetch_assets [--root DIR] [--hdri-resolution 4k]  (1k and 4k are pinned by SHA-256)

Sources (all CC0 1.0):
  MakeHuman system assets  https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html
  Poly Haven studio_small_09 (Sergej Majboroda)  https://polyhaven.com/a/studio_small_09  licence https://polyhaven.com/license
"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import tempfile
import urllib.request
import zipfile
from pathlib import Path

from .assets import asset_root

MAKEHUMAN_ZIP = "https://files.makehumancommunity.org/asset_packs/makehuman_system_assets/makehuman_system_assets_cc0.zip"
MAKEHUMAN_PAGE = "https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html"
MAKEHUMAN_SHA256 = "b542127a8e25547c7c29c19f2d1d2adb9a664c80396ecd694095dbc8028a0107"
HDRI_SHA256 = {
    "1k": "e7cfda5f4e98e623db12b8bfd0184e048488e4855d9c83e2751fb44a32e80c45",
    "4k": "71a876b4315e691cc095e7340228dc9bc48417c26a681b4fc30938161fc85e39",
}
KEEP = ("hair", "eyebrows", "eyelashes", "eyes")
HDRI = {
    "name": "studio_small_09",
    "author": "Sergej Majboroda",
    "page": "https://polyhaven.com/a/studio_small_09",
    "licence": "CC0 1.0",
    "licence_url": "https://polyhaven.com/license",
}


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def _download(url: str, dest: Path, sha256: str) -> None:
    """Fetch `url` to `dest`; a file whose SHA-256 differs from the pinned one is deleted and refused."""
    with urllib.request.urlopen(url, timeout=120) as response, dest.open("wb") as out:
        shutil.copyfileobj(response, out)
    found = _sha256(dest)
    if found != sha256:
        dest.unlink()
        raise RuntimeError(f"{url} has SHA-256 {found}, pinned {sha256}; review the new file and update the pin")


def fetch(root: Path, hdri_resolution: str = "1k") -> Path:
    root.mkdir(parents=True, exist_ok=True)
    licences: dict[str, dict[str, str]] = {}
    with tempfile.TemporaryDirectory() as tmp:
        zip_path = Path(tmp) / "makehuman_system_assets_cc0.zip"
        _download(MAKEHUMAN_ZIP, zip_path, MAKEHUMAN_SHA256)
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
        _download(f"https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/{hdri_resolution}/{HDRI['name']}_{hdri_resolution}.hdr", hdri_file, HDRI_SHA256[hdri_resolution])
    licences[f"hdri/{hdri_file.name}"] = {"licence": HDRI["licence"], "author": HDRI["author"], "source": HDRI["page"], "licence_url": HDRI["licence_url"]}
    record = root / "LICENSES.json"
    existing = json.loads(record.read_text()) if record.exists() else {}
    existing.update(licences)
    record.write_text(json.dumps(existing, indent=2, sort_keys=True) + "\n")
    return record


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, default=None)
    parser.add_argument("--hdri-resolution", default="1k", choices=sorted(HDRI_SHA256))
    args = parser.parse_args()
    record = fetch(args.root or asset_root(), args.hdri_resolution)
    print(f"assets ready; licences recorded in {record}")


if __name__ == "__main__":
    main()
