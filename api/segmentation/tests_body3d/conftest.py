"""Fixtures for the Anny-backed body3d tests (run with `make verify-body3d`)."""

from __future__ import annotations

import sys
from dataclasses import replace
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from body3d import PRESETS  # noqa: E402
from body3d.assets import makehuman_dir  # noqa: E402
from body3d.export import build_glb  # noqa: E402
from body3d.gltf import read_glb  # noqa: E402

HEIGHTS = {"amara": 172.0, "chidi": 186.0, "mei": 158.0, "tom": 178.0}


@pytest.fixture(scope="session", autouse=True)
def assets_present() -> None:
    # Fails loudly: the suite never skips for missing assets (`make body3d-assets` fetches them).
    makehuman_dir("hair", "short02")


@pytest.fixture(scope="session")
def exported(tmp_path_factory: pytest.TempPathFactory) -> dict[str, dict]:
    out = tmp_path_factory.mktemp("glb")
    result = {}
    for name, height in HEIGHTS.items():
        path = out / f"{name}.glb"
        info = build_glb(PRESETS[name], path, height_cm=height, texture_size=512, rings=True)
        document, binary = read_glb(path)
        result[name] = {"info": info, "doc": document, "bin": binary, "path": path}
    return result


@pytest.fixture(scope="session")
def tone_pair(tmp_path_factory: pytest.TempPathFactory) -> dict[str, dict]:
    out = tmp_path_factory.mktemp("tones")
    result = {}
    for tone in ("very_light", "ebony"):
        params = replace(PRESETS["tom"], skin_tone=tone, name=tone)
        path = out / f"{tone}.glb"
        build_glb(params, path, height_cm=178.0, texture_size=512)
        document, binary = read_glb(path)
        result[tone] = {"doc": document, "bin": binary}
    return result
