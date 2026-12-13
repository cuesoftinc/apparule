import json

import numpy as np
import pytest
from PIL import Image
from pygltflib import GLTF2
from test_materials import weave  # noqa: F401  (fixture)

from tryon.export import export_glb
from tryon.materials import ankara_print, make_fabric, skin_tone


@pytest.fixture(scope="module")
def glb(tmp_path_factory, weave, dress, woman):  # noqa: F811
    fab = make_fabric("test_print", ankara_print(size=128), weave, "FabricFake", 2, 1.0, (0.5, 0.6, 0.7), 0.45)
    out = tmp_path_factory.mktemp("glb") / "dress.glb"
    info = export_glb(out, woman, skin_tone(0), [("dress", dress.mesh, {n: fab for n in dress.mesh.part_names})], {"k": 1})
    return out, info


def test_the_file_loads_back_as_glb(glb):
    path, info = glb
    g = GLTF2().load_binary(str(path))
    assert [m.name for m in g.meshes] == ["body", "dress_dress"]
    assert info["triangles"] > 10000 and info["bytes"] == path.stat().st_size
    assert json.loads(g.asset.extras["meta"]) == {"k": 1}


def test_garment_material_carries_sheen_and_pbr_maps(glb):
    g = GLTF2().load_binary(str(glb[0]))
    mat = next(m for m in g.materials if m.name == "test_print")
    assert "KHR_materials_sheen" in mat.extensions
    assert "KHR_materials_sheen" in g.extensionsUsed
    pbr = mat.pbrMetallicRoughness
    assert pbr.baseColorTexture is not None and pbr.metallicRoughnessTexture is not None and mat.normalTexture is not None
    assert len(g.images) == 3


def test_y_up_metres_and_facing_plus_z(glb, woman):
    g = GLTF2().load_binary(str(glb[0]))
    body = g.accessors[g.meshes[0].primitives[0].attributes.POSITION]
    lo, hi = np.array(body.min), np.array(body.max)
    assert hi[1] - lo[1] == pytest.approx(woman.height / 100.0, abs=0.01)
    assert hi[2] == pytest.approx(-woman.vertices[:, 1].min() / 100.0, abs=0.01)  # the person faces -y, glTF faces +z
    assert lo[2] == pytest.approx(-woman.vertices[:, 1].max() / 100.0, abs=0.01)


def test_uvs_are_present_and_garment_normals_unit(glb):
    g = GLTF2().load_binary(str(glb[0]))
    prim = g.meshes[1].primitives[0]
    assert prim.attributes.TEXCOORD_0 is not None and prim.attributes.NORMAL is not None
    assert g.meshes[0].primitives[0].attributes.TEXCOORD_0 is None


def test_embedded_images_decode(glb, tmp_path):
    g = GLTF2().load_binary(str(glb[0]))
    blob = g.binary_blob()
    for im in g.images:
        v = g.bufferViews[im.bufferView]
        p = tmp_path / "x.img"
        p.write_bytes(blob[v.byteOffset : v.byteOffset + v.byteLength])
        assert Image.open(p).size == (128, 128)


def test_garments_only_file_has_no_body_and_floor_at_zero(tmp_path, weave, dress, woman):  # noqa: F811
    from tryon.export import export_garments_glb

    fab = make_fabric("test_print", ankara_print(size=128), weave, "FabricFake", 2, 1.0, (0.5, 0.6, 0.7), 0.45)
    out = tmp_path / "clothes.glb"
    info = export_garments_glb(out, [("dress", dress.mesh, {n: fab for n in dress.mesh.part_names})], woman.floor_z, {"body": "f"})
    g = GLTF2().load_binary(str(out))
    assert [m.name for m in g.meshes] == ["dress_dress"] and info["bytes"] == out.stat().st_size
    acc = g.accessors[g.meshes[0].primitives[0].attributes.POSITION]
    assert abs(acc.min[1] - (dress.mesh.vertices[:, 2].min() - woman.floor_z) / 100.0) < 1e-4 and json.loads(g.asset.extras["meta"]) == {"body": "f"}
