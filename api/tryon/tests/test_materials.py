import numpy as np
import pytest
from PIL import Image

from tryon.materials import Fabric, ankara_print, make_fabric


@pytest.fixture(scope="module")
def weave(tmp_path_factory):
    d = tmp_path_factory.mktemp("assets") / "ambientcg" / "FabricFake"
    d.mkdir(parents=True)
    rng = np.random.default_rng(0)
    for suffix, mode in (("Color", "RGB"), ("Roughness", "L"), ("NormalGL", "RGB"), ("AmbientOcclusion", "L")):
        shape = (64, 64, 3) if mode == "RGB" else (64, 64)
        Image.fromarray(rng.integers(90, 200, shape).astype(np.uint8), mode).save(d / f"FabricFake_1K-JPG_{suffix}.jpg")
    return d.parent


def test_ankara_print_is_deterministic_and_busy():
    a, b = ankara_print(seed=1, size=256), ankara_print(seed=1, size=256)
    assert a.size == (256, 256) and np.array_equal(np.asarray(a), np.asarray(b))
    assert np.asarray(a).std() > 40.0
    assert not np.array_equal(np.asarray(a), np.asarray(ankara_print(seed=2, size=256)))


def test_fabric_has_pbr_maps_sheen_and_licences(weave):
    f = make_fabric("t", ankara_print(size=128), weave, "FabricFake", 2, 1.0, (0.5, 0.6, 0.7), 0.45)
    assert isinstance(f, Fabric)
    assert f.base_color.size == f.normal.size == f.orm.size == (128, 128)
    orm = np.asarray(f.orm)
    assert orm[..., 2].max() == 0  # cloth is not metallic
    assert 0 < orm[..., 1].mean() < 255
    assert f.sheen_roughness > 0 and max(f.sheen_color) > 0
    assert any("CC0" in line for line in f.licences)
    assert any("no third-party licence" in line for line in f.licences)


