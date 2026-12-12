"""The fitted body grows the Measure body's own hair on a real Anny head. Run with `make test-anny`."""

import numpy as np
import pytest
from pygltflib import GLTF2

from tryon import gc_body, head, post3d

PHENOTYPE = {"gender": 1.0, "age": 0.5, "muscle": 0.45, "weight": 0.5, "height": 0.55, "proportions": 0.5}


@pytest.fixture(scope="module")
def body():
    v, f = gc_body.build(PHENOTYPE)
    return v, f, gc_body.bone_head(PHENOTYPE, "neck01")


def glb_of(body, look, tmp_path):
    v, f, neck = body
    worn = head.wear(v, f, neck, look)
    cloth_f = f[: len(f) // 8]
    out = tmp_path / "fit.glb"
    post3d.write_glb(out, v * 1.02, cloth_f, v, f, "#336699", worn=worn)
    return worn, GLTF2().load_binary(str(out))


def test_afro_in_black_gets_a_hair_mesh_in_that_colour(body, tmp_path):
    worn, g = glb_of(body, ("afro", "black"), tmp_path)
    assert {"hair", "hair_lining"} <= {m.name for m in g.meshes}
    assert worn.cover.colour == (20, 16, 14)
    lining = next(m for m in g.materials if m.name == "hair_lining").pbrMetallicRoughness.baseColorFactor
    assert lining[:3] == pytest.approx(post3d.srgb_to_linear([20 / 255, 16 / 255, 14 / 255]), abs=1e-6)
    top = body[0][:, 1].max() / 100.0
    hair = next(m for m in g.meshes if m.name == "hair")
    pos = g.accessors[hair.primitives[0].attributes.POSITION]
    assert len(worn.cover.shells["positions"]) > 1000 and pos.max[1] > top - 0.05  # shells over the head


def test_a_bald_head_has_no_hair_and_a_hijab_covers_the_ears(body, tmp_path):
    worn, g = glb_of(body, ("bald", "black"), tmp_path)
    assert worn is None and "hair" not in {m.name for m in g.meshes}
    worn, g = glb_of(body, ("hijab", "navy"), tmp_path)
    assert "headwear" in {m.name for m in g.meshes} and len(worn.body_faces) < len(body[1])
    assert np.isfinite(worn.cover.piece.positions).all()
