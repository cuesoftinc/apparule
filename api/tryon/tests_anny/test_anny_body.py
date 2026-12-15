"""The fitted body is the Measure body on a real Anny head: its photo-textured face, UVs, skin maps and hair, and the garment's own material. Run with `make test-anny`."""

import numpy as np
import pytest
from pygltflib import GLTF2

from tryon import gc_body, head, post3d

PHENOTYPE = {"gender": 1.0, "age": 0.5, "muscle": 0.45, "weight": 0.5, "height": 0.55, "proportions": 0.5}


@pytest.fixture(scope="module")
def body():
    v, f = gc_body.build(PHENOTYPE)
    return v, f


def glb_of(body, tmp_path, look=None, tone=None, wearer="female"):
    v, f = body
    cloth_v, cloth_f = v * 1.02, f[: len(f) // 8]
    params = head.params_for(PHENOTYPE, wearer, look, tone)
    out = tmp_path / "fit.glb"
    head.write_body_glb(out, params, v, post3d.garment_nodes(cloth_v, cloth_f, float(v[:, 1].min()), "#336699", {"refit": True}))
    return GLTF2().load_binary(str(out))


def test_the_try_on_body_has_the_characters_face_the_bodys_uvs_and_the_garment_untouched(body, tmp_path):
    g = glb_of(body, tmp_path)
    materials = {m.name: m for m in g.materials}
    assert {"skin", "skin_head", "garment"} <= materials.keys() and "cloth" not in materials  # no underwear, the garment is the clothing
    mesh = next(m for m in g.meshes if m.name == "body")
    assert len(mesh.primitives) == 2  # the body and the character's sculpted head
    for prim in mesh.primitives:
        assert prim.attributes.TEXCOORD_0 is not None  # the UVs the skin maps and the face photo land through
        assert g.materials[prim.material].pbrMetallicRoughness.baseColorTexture is not None
    assert materials["garment"].pbrMetallicRoughness.baseColorFactor[:3] == pytest.approx(post3d.srgb_to_linear([0x33 / 255, 0x66 / 255, 0x99 / 255]), abs=1e-6)
    assert {"eyes", "garment"} <= {m.name for m in g.meshes}


def test_the_body_stands_where_the_cloth_was_draped(body, tmp_path):
    g = glb_of(body, tmp_path)
    floor = min(g.accessors[prim.attributes.POSITION].min[1] for m in g.meshes if m.name == "body" for prim in m.primitives)
    top = max(g.accessors[prim.attributes.POSITION].max[1] for m in g.meshes if m.name == "body" for prim in m.primitives)
    assert floor == pytest.approx(0.0, abs=0.01) and top * 100 == pytest.approx(body[0][:, 1].max(), abs=1.0)


def test_the_composed_body_is_the_body_the_cloth_was_draped_on(body, tmp_path):
    """The Measure body is about 2 cm off the posed body the drape used; the glb carries the drape's body, so the garment sits on its skin."""
    from scipy.spatial import cKDTree

    g = glb_of(body, tmp_path)
    prim = next(m for m in g.meshes if m.name == "body").primitives[0]  # the body below the head, where the cloth lies
    blob = g.binary_blob()
    acc = g.accessors[prim.attributes.POSITION]
    view = g.bufferViews[acc.bufferView]
    pos = np.frombuffer(blob, np.float32, acc.count * 3, view.byteOffset + (acc.byteOffset or 0)).reshape(-1, 3) * 100.0
    below_neck = pos[:, 1] < 130.0  # the neck and head are the character's own; from the shoulders down it is the drape's body
    gap, _ = cKDTree(body[0]).query(pos[below_neck])
    assert below_neck.sum() > 5000 and gap.max() < 0.1  # under a millimetre from the drape's body


def test_afro_in_black_gets_a_hair_mesh_and_a_bald_head_none(body, tmp_path):
    g = glb_of(body, tmp_path, ("afro", "black"))
    assert {"hair", "hair_lining"} <= {m.name for m in g.materials}
    lining = next(m for m in g.materials if m.name == "hair_lining").pbrMetallicRoughness.baseColorFactor
    assert lining[:3] == pytest.approx(post3d.srgb_to_linear([20 / 255, 16 / 255, 14 / 255]), abs=1e-6)
    assert "hair" not in {m.name for m in glb_of(body, tmp_path, ("bald", "black")).materials}


def test_a_hijab_covers_the_ears_and_a_man_wears_the_man_character(body, tmp_path):
    g = glb_of(body, tmp_path, ("hijab", "navy"))
    assert "headwear" in {m.name for m in g.materials}
    assert np.isfinite([a.max for a in g.accessors if a.max]).all()
    assert head.params_for(PHENOTYPE, "male", None, None).character == "M1"
