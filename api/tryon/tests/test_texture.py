import numpy as np
from PIL import Image
from pygltflib import GLTF2
from test_post3d import tube

from tryon import post3d, texture

BODY = {
    "shoulder_l": np.array([20.0, 140.0, 0]),
    "shoulder_r": np.array([-20.0, 140.0, 0]),
    "hip_l": np.array([12.0, 90.0, 0]),
    "hip_r": np.array([-12.0, 90.0, 0]),
    "knee_l": np.array([10.0, 50.0, 0]),
    "knee_r": np.array([-10.0, 50.0, 0]),
    "ankle_l": np.array([9.0, 8.0, 0]),
    "ankle_r": np.array([-9.0, 8.0, 0]),
}


def marks(scale=5.0, flip=1.0, cx=300.0, cy=900.0):
    return {k: (cx + flip * scale * b[0], cy - scale * b[1], 0.99) for k, b in BODY.items()}


def view(facing="front", flip=1.0):
    img = Image.new("RGB", (600, 1000), (200, 40, 40))
    return texture.View(img, marks(flip=flip), facing)


def test_fit_recovers_the_scale_and_origin():
    sx, cx, sy, cy = texture.fit_view(marks(), BODY, "front")
    assert abs(sx - 5.0) < 1e-6 and abs(sy - 5.0) < 1e-6 and abs(cx - 300) < 1e-6 and abs(cy - 900) < 1e-6


def test_back_view_mirrors_x():
    sx, cx, _, _ = texture.fit_view(marks(flip=-1.0), BODY, "back")
    assert sx < 0 and abs(cx - 300) < 1e-6


def test_fit_needs_enough_visible_landmarks():
    m = {k: (x, y, 0.1) for k, (x, y, _) in marks().items()}
    assert texture.fit_view(m, BODY, "front") is None


def test_facing_from_shoulders():
    assert texture.facing_of(marks()) == "front"
    assert texture.facing_of(marks(flip=-1.0)) == "back"


def test_split_by_facing_gives_each_face_its_own_vertices():
    v, f = tube(15, rows=60)
    v2, f2, front = texture.split_by_facing(v, f)
    assert len(v2) == len(f) * 3 and len(f2) == len(f)
    assert 0.3 < front.mean() < 0.7


def test_texture_mesh_uvs_in_range_and_jpeg_readable():
    v, f = tube(15, rows=60, h=160)
    res = texture.texture_mesh(v, f, BODY, [view()])
    assert res is not None
    v2, f2, uv, jpeg = res
    assert uv.shape == (len(v2), 2) and uv.min() >= 0 and uv.max() <= 1
    assert Image.open(__import__("io").BytesIO(jpeg)).height == texture.TEX_H


def test_texture_mesh_none_without_a_usable_photo():
    v, f = tube(15, rows=30)
    bad = texture.View(Image.new("RGB", (10, 10)), {k: (0, 0, 0.0) for k in texture.LM}, "front")
    assert texture.texture_mesh(v, f, BODY, [bad]) is None


def test_textured_glb_keeps_the_garment_material_and_has_uvs(tmp_path):
    bv, bf = tube(15, rows=60, h=160)
    gv, gf = tube(17, rows=60, h=130)
    v2, f2, uv, jpeg = texture.texture_mesh(gv, gf, BODY, [view()])
    p = tmp_path / "t.glb"
    post3d.write_glb(p, v2, f2, bv, bf, "#c82828", texture=(uv, jpeg))
    g = GLTF2().load_binary(str(p))
    mat = next(m for m in g.materials if m.name == "garment")
    assert mat.pbrMetallicRoughness.baseColorTexture is not None
    assert next(m for m in g.meshes if m.name == "garment").primitives[0].attributes.TEXCOORD_0 is not None
