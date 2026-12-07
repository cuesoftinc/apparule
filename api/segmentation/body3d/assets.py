"""Where the CC0 asset files live and how to fetch them.

Large third-party assets are not committed. `python -m body3d.fetch_assets` downloads the
official MakeHuman system asset pack (CC0) and the Poly Haven HDRI (CC0) into the asset
root and writes `LICENSES.json` beside them, one entry per asset with its source and licence.
"""

from __future__ import annotations

import os
from pathlib import Path

ENV_VAR = "APPARULE_BODY3D_ASSETS"
DEFAULT_ROOT = Path.home() / ".cache" / "apparule" / "body3d-assets"


def asset_root() -> Path:
    return Path(os.environ.get(ENV_VAR, DEFAULT_ROOT)).expanduser()


def makehuman_dir(kind: str, name: str) -> Path:
    path = asset_root() / "makehuman" / kind / name
    if not path.is_dir():
        raise FileNotFoundError(f"asset {kind}/{name} not found at {path}; run `python -m body3d.fetch_assets`")
    return path


def eye_material_dir() -> Path:
    path = asset_root() / "makehuman" / "eyes" / "materials"
    if not path.is_dir():
        raise FileNotFoundError(f"eye materials not found at {path}; run `python -m body3d.fetch_assets`")
    return path


def hdri_path(name: str = "studio_small_09", resolution: str = "1k") -> Path:
    return asset_root() / "hdri" / f"{name}_{resolution}.hdr"


def anny_data_dir() -> Path:
    from anny.paths import get_anny_root_dir

    return Path(get_anny_root_dir()) / "data"
