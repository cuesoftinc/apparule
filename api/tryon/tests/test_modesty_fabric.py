"""The base layer a garment leaves bare, and the material read from the seller's photo."""

import base64
import io
from pathlib import Path

import numpy as np
from PIL import Image

from tryon import fabric, modesty, post3d


def _body() -> np.ndarray:
    v = np.zeros((10, 3))
    v[:, 1] = np.linspace(0, 170, 10)
    return v


def _cloth(low: float, high: float) -> np.ndarray:
    v = np.zeros((4, 3))
    v[:, 1] = [low, high, low, high]
    return v


def test_a_top_alone_keeps_the_shorts():
    pieces = modesty.base_pieces(_cloth(88.0, 148.0), _body())  # a jacket, hip to neck
    assert pieces.names == frozenset({"shorts"})


def test_trousers_alone_keep_the_tee_to_the_waist():
    pieces = modesty.base_pieces(_cloth(5.0, 105.0), _body())
    assert pieces.names == frozenset({"tee"}) and pieces.tee_to_waist


def test_a_long_dress_needs_no_base_piece():
    assert modesty.base_pieces(_cloth(5.0, 150.0), _body()).names == frozenset()


def test_a_short_dress_keeps_the_shorts():
    assert modesty.base_pieces(_cloth(75.0, 150.0), _body()).names == frozenset({"shorts"})


def _photo(print_: bool) -> Image.Image:
    img = np.full((240, 160, 3), 235, np.uint8)  # a light backdrop
    img[40:200, 30:130] = (24, 26, 28)  # a black jacket
    if print_:
        rows = np.arange(40, 200)
        img[rows[rows % 10 < 4], 30:130] = (220, 60, 40)
    return Image.fromarray(img)


def test_a_plain_black_nylon_item_is_black_with_a_crisp_sheen_and_no_swatch():
    m = fabric.derive_material(_photo(False), "ripstop nylon", None, "top")
    r, g, b = (int(m["colour"][i : i + 2], 16) for i in (1, 3, 5))
    assert max(r, g, b) < 60
    assert m["fabric"] == "nylon" and not m["printed"] and m["swatch"] is None
    assert m["roughness"] < fabric.SURFACES["cotton"][0] and m["sheen"] > fabric.SURFACES["cotton"][1]


def test_a_printed_item_gets_a_swatch_cut_from_its_own_cloth():
    m = fabric.derive_material(_photo(True), "wax", None, "top")
    assert m["printed"] and m["fabric"] == "wax"
    tile = Image.open(io.BytesIO(base64.b64decode(m["swatch"])))
    assert tile.size == (2 * fabric.SWATCH_PX, 2 * fabric.SWATCH_PX)
    assert len({tuple(p) for p in np.asarray(tile)[::16, ::16].reshape(-1, 3) // 40}) > 2  # more than one colour


def test_the_readings_plain_overrules_folds_in_the_photo():
    assert fabric.derive_material(_photo(True), "cotton", False, "top")["swatch"] is None


def test_fabric_words_map_to_presets():
    assert [fabric.fabric_word(w) for w in ("Ankara print", "polyester", "", "3-layer nylon")] == ["wax", "nylon", "cotton", "nylon"]


def test_garment_nodes_carry_the_print_and_sheen():
    m = fabric.derive_material(_photo(True), "satin", True, "top")

    class G:
        asset_extras: dict = {}
        mats: list = []
        meshes: list = []

        def add_image(self, data, mime, name):
            return 0

        def add_texture(self, image):
            return 0

        def add_material(self, spec):
            self.mats.append(spec)
            return 0

        def add_mesh(self, name, prims):
            self.meshes.append(prims)
            return 0

        def add_node(self, name, mesh):
            return 0

    g = G()
    v = np.array([[0.0, 100, 10], [10, 100, 10], [0, 110, 10]])
    post3d.garment_nodes(v, np.array([[0, 1, 2]]), 0.0, "#112233", {}, m)(g)
    assert g.mats[0]["pbrMetallicRoughness"]["baseColorTexture"] and "KHR_materials_sheen" in g.mats[0]["extensions"]
    assert "TEXCOORD_0" in g.meshes[0][0]["attributes"] and g.mats[0]["name"] == "garment"


def test_a_plain_items_colour_is_held_to_the_readings_when_the_photo_sample_disagrees():
    img = np.full((240, 160, 3), 235, np.uint8)
    img[40:200, 30:130] = (176, 137, 125)  # a wood table the garment lies on
    img[100:200, 50:110] = (61, 61, 61)  # dark grey wool, the smaller part of the sample
    m = fabric.derive_material(Image.fromarray(img), "wool", False, "bottom", "#3d3d3d")
    assert max(abs(int(m["colour"][i : i + 2], 16) - 0x3D) for i in (1, 3, 5)) < 30


def test_the_print_swatch_leaves_skin_and_backdrop_out():
    img = np.full((240, 160, 3), 235, np.uint8)
    img[40:200, 30:130] = (30, 90, 160)
    img[40:200:8, 30:130] = (200, 40, 70)  # the print
    img[80:200, 70:90] = (224, 172, 105)  # a limb in the middle of the cloth
    tile = np.asarray(Image.open(io.BytesIO(base64.b64decode(fabric.derive_material(Image.fromarray(img), "wax", True, "top")["swatch"]))))
    skin = fabric._skin(tile)
    assert skin.mean() < 0.02
    assert (np.abs(tile.astype(int) - 235).sum(-1) < 12).mean() < 0.02  # no backdrop


def test_a_print_in_skin_hues_is_not_taken_for_skin_and_keeps_its_colours():
    img = np.full((300, 160, 3), 235, np.uint8)
    img[10:60, 60:100] = (110, 72, 55)  # the wearer's head, deep brown and smooth
    img[60:260, 30:130] = (205, 135, 70)  # a kente in tan and orange
    img[60:260:6, 30:130] = (60, 38, 28)  # its dark bands
    tile = np.asarray(Image.open(io.BytesIO(base64.b64decode(fabric.derive_material(Image.fromarray(img), "wax", True, "top", "#cd8746")["swatch"]))))
    assert (np.linalg.norm(tile.astype(int) - (205, 135, 70), axis=-1) < 40).mean() > 0.3  # the orange survived
    assert (tile.sum(-1) < 220).mean() > 0.05  # and its dark bands


def test_a_dark_items_colour_is_not_lifted_to_a_lighter_reading():
    m = fabric.derive_material(_photo(False), "nylon", False, "top", "#585e54")
    assert max(int(m["colour"][i : i + 2], 16) for i in (1, 3, 5)) < 60


def test_hands_and_head_beside_a_cloth_in_skin_hues_stay_out_of_the_swatch():
    # Staging 3418d664 (its cut-out, kept as it was): a tan aso-oke set on a woman standing with her hands at her sides. The tan is in the skin range, so the
    # skin filter took the cloth out in patches and left her hands and neck in; the densest window had them in it, and the 2 x 2 mirror ran a stripe of hands
    # down the 3D garment.
    path = Path(__file__).parent / "data" / "aso-oke-set-cutout.jpg"
    material = fabric.derive_material(Image.open(path), "silk", True, "outfit", "#d2b887")
    tile = np.asarray(Image.open(io.BytesIO(base64.b64decode(material["swatch"])))).astype(int)
    flesh = np.min([np.linalg.norm(tile - ref, axis=-1) for ref in ((137, 85, 70), (99, 60, 46), (144, 88, 59))], axis=0) < 45  # hands and neck
    assert flesh.mean() < 0.05  # 12% of the swatch before
    assert np.linalg.norm(tile.reshape(-1, 3).mean(0) - (207, 178, 145)) < 30  # the tan of the cloth, not dragged to brown
