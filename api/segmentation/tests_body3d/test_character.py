"""The baseline characters F1 and M1: a sculpted, photo-textured head on a body that still follows the measurements."""

from __future__ import annotations

import io
from dataclasses import replace

import numpy as np
import pytest
from PIL import Image

from body3d import PRESETS
from body3d.body import build_geometry
from body3d.character import head_frame, load, sculpt
from body3d.export import build_glb
from body3d.gltf import read_glb
from body3d.refine import refine_head


def watertight(faces: np.ndarray) -> bool:
    edges = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
    _, counts = np.unique(edges, axis=0, return_counts=True)
    return bool((counts == 2).all())


def local_head(geom, ids: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """The face's vertices in the head's own frame, so two heads of different bodies can be laid over each other."""
    origin, unit = head_frame(geom)
    if ids is None:
        ids = np.unique(geom.faces[geom.head_face & (geom.part == 0)])
        ids = ids[geom.vertices[ids, 2] > origin[2] - 0.01]
    return (geom.vertices[ids] - origin) / unit, ids


def image_widths(doc: dict, binary: bytes) -> dict[str, int]:
    widths = {}
    for image in doc["images"]:
        view = doc["bufferViews"][image["bufferView"]]
        raw = binary[view["byteOffset"] : view["byteOffset"] + view["byteLength"]]
        widths[image["name"]] = Image.open(io.BytesIO(raw)).size[0]
    return widths


@pytest.fixture(scope="module")
def f1_glb(tmp_path_factory):
    path = tmp_path_factory.mktemp("character") / "f1.glb"
    info = build_glb(PRESETS["f1"], path, height_cm=172.0, texture_size=1024, rings=True)
    doc, binary = read_glb(path)
    return info, doc, binary


def test_refining_the_head_keeps_the_mesh_closed_and_adds_faces():
    geom = build_geometry(PRESETS["f1"], 172.0)
    refined = refine_head(geom)
    assert watertight(refined.faces) == watertight(geom.faces)
    assert len(refined.faces) > 1.8 * len(geom.faces)
    assert refined.head_face.sum() > 10_000
    assert np.array_equal(refined.vertices[: len(geom.vertices)], geom.vertices)


@pytest.mark.parametrize("character", ["F1", "M1"])
def test_the_character_head_is_fitted_to_the_photo_landmarks_and_the_neck_stays_the_bodys(character):
    ch = load(character)
    preset = PRESETS[character.lower()]
    height = 178.0 if character == "M1" else 172.0
    base = refine_head(build_geometry(preset, height))
    sculpted = sculpt(build_geometry(preset, height), ch)
    moved = np.linalg.norm(sculpted.vertices - base.vertices, axis=1)
    assert moved.max() > 0.01  # the face is not the stock face
    assert moved.max() < 0.08
    low = base.vertices[:, 1] < base.vertices[:, 1].max() - 0.55
    assert moved[low].max() < 1e-3  # the body below the neck does not move


def test_two_bodies_of_different_build_carry_the_same_face():
    ch = load("F1")
    slim = sculpt(build_geometry(replace(PRESETS["f1"], weight=0.35, height=0.4), 165.0), ch)
    broad = sculpt(build_geometry(replace(PRESETS["f1"], weight=0.9, height=0.7), 178.0), ch)
    a, ids = local_head(slim)
    b, _ = local_head(broad, ids)
    central = np.abs(a[:, 0]) < 0.6
    assert np.abs(a - b)[central].mean() < 0.02  # under 2% of the eyes-to-crown distance, about 2 mm
    waist = lambda g: np.ptp(g.vertices[(g.vertices[:, 1] > 0.9 * 1.0) & (g.vertices[:, 1] < 1.0), 0])  # noqa: E731
    assert abs(waist(slim) - waist(broad)) > 0.01  # the bodies themselves differ


def test_the_glb_carries_a_2048_wide_head_texture_hair_cards_and_the_measurement_rings(f1_glb):
    info, doc, binary = f1_glb
    assert info["measurements"]["height_cm"] == pytest.approx(172.0, abs=1.0)
    assert info["params"]["character"] == "F1"
    body = next(m for m in doc["meshes"] if m["name"] == "body")
    assert len(body["primitives"]) == 2  # the body and the character's head
    widths = image_widths(doc, binary)
    assert widths["skin_head_albedo"] >= 2048
    assert widths["skin_head_normal"] >= 2048
    hair = next(m for m in doc["meshes"] if m["name"] == "hair")
    material = doc["materials"][hair["primitives"][0]["material"]]
    assert material["alphaMode"] == "MASK"
    assert "hair_cards" in widths
    assert sum(1 for n in doc["nodes"] if n["name"].startswith("ring_")) >= 5


def test_a_body_without_a_character_is_unchanged_by_the_character_code(tmp_path):
    path = tmp_path / "amara.glb"
    build_glb(PRESETS["amara"], path, height_cm=172.0, texture_size=512)
    doc, _ = read_glb(path)
    body = next(m for m in doc["meshes"] if m["name"] == "body")
    assert len(body["primitives"]) == 1


def skin_texels(albedo: np.ndarray, hair: np.ndarray) -> np.ndarray:
    """Texels of a head atlas that are skin: not the hair the cards grow from, not the empty atlas outside the head."""
    from scipy import ndimage

    from body3d.textures import LUMA, srgb_to_linear

    lum = srgb_to_linear(albedo.astype(np.float32) / 255.0) @ LUMA
    return ~hair & (ndimage.uniform_filter(lum, albedo.shape[1] // 160) > 0.03)


def test_dark_speckles_are_lifted_and_broad_shadows_and_hair_kept():
    from body3d.textures import lift_dark_speckles, speckle_ratio

    rng = np.random.default_rng(7)
    size = 512
    skin = np.array([120, 72, 50], dtype=np.float32)
    texture = np.clip(skin * (1 + 0.05 * rng.standard_normal((size, size, 1))), 0, 255)
    texture[200:240, 100:400] *= 0.55  # a brow-wide shadow
    dots = rng.integers(20, size - 20, (300, 2))
    texture[dots[:, 0], dots[:, 1]] = [8, 6, 5]  # single near-black texels: the speckles
    texture[:40] = [10, 8, 7]  # hair
    texture = texture.astype(np.uint8)
    hair = np.zeros((size, size), dtype=bool)
    hair[:40] = True
    before = speckle_ratio(texture)
    assert ((before < 0.5) & ~hair).sum() >= 250  # the test texture has its speckles
    out = lift_dark_speckles(texture, keep=hair)
    after = speckle_ratio(out)
    assert ((after < 0.5) & ~hair).sum() == 0  # no dark speckle left on the skin
    assert np.array_equal(out[:40], texture[:40])  # hair untouched
    brow = (slice(205, 235), slice(110, 390))
    assert abs(float(out[brow].mean()) / float(texture[brow].mean()) - 1.0) < 0.05  # a broad shadow stays


def test_the_men_head_shipped_in_the_glb_has_no_dark_speckles(tmp_path):
    from scipy import ndimage

    from body3d.textures import _local_median, speckle_ratio

    path = tmp_path / "m1.glb"
    build_glb(PRESETS["m1"], path, height_cm=180.0, texture_size=1024)  # the served texture size (anny_fit.mesh.TEXTURE_SIZE)
    doc, binary = read_glb(path)

    def image(name):
        entry = next(i for i in doc["images"] if i["name"] == name)
        view = doc["bufferViews"][entry["bufferView"]]
        return np.asarray(Image.open(io.BytesIO(binary[view["byteOffset"] : view["byteOffset"] + view["byteLength"]])).convert("RGB"))

    occ = image("skin_head_occlusion_roughness")[..., 0].astype(np.float32) / 255.0
    head = ndimage.minimum_filter(occ, 21) > 60 / 255  # away from the empty atlas
    assert ((occ < 0.8 * _local_median(occ, 0.005)) & head).sum() < 5  # no occlusion dot either (14 before)
    cover = load("M1").hair["coverage"]
    albedo = image("skin_head_albedo")
    hair = np.asarray(Image.fromarray(cover).resize((albedo.shape[1], albedo.shape[0]), Image.BILINEAR)) > 8
    hair = ndimage.binary_dilation(hair, iterations=4)
    dark = (speckle_ratio(albedo) < 0.45) & skin_texels(albedo, hair)
    # 2048 x 1024 after the resize and the JPEG, which leave a few dozen texels round the lids and nostrils; 1900 before the lift
    assert dark.sum() < 150, f"{int(dark.sum())} dark speckle texels on the M1 head's skin"


def test_a_body_written_for_try_on_has_the_head_texture_no_underwear_and_the_callers_nodes(tmp_path):
    """Try On composes its body here: `clothes=False` leaves the jersey off and `extra` puts the shopper's garment into the same scene."""
    path = tmp_path / "tryon.glb"
    added = {}

    def extra(gltf):
        material = gltf.add_material({"name": "garment", "pbrMetallicRoughness": {"baseColorFactor": [0.2, 0.3, 0.6, 1.0]}})
        tri = np.array([[0, 1, 0], [0.1, 1, 0], [0, 1.1, 0]], np.float32)
        mesh = gltf.add_mesh("garment", [{"attributes": {"POSITION": tri, "NORMAL": np.tile(np.float32([0, 0, 1]), (3, 1))}, "indices": [0, 1, 2], "material": material}])
        added["node"] = gltf.add_node("garment", mesh=mesh)
        return [added["node"]]

    build_glb(replace(PRESETS["f1"], hair=None), path, height_cm=172.0, texture_size=512, clothes=False, extra=extra)
    doc, binary = read_glb(path)
    materials = {m["name"]: m for m in doc["materials"]}
    assert "cloth" not in materials and materials["garment"]["pbrMetallicRoughness"]["baseColorFactor"][:3] == pytest.approx([0.2, 0.3, 0.6])
    assert "garment" in {n["name"] for n in doc["nodes"]}
    body = next(m for m in doc["meshes"] if m["name"] == "body")
    assert len(body["primitives"]) == 2  # the body and the character's head
    for prim in body["primitives"]:
        assert "TEXCOORD_0" in prim["attributes"]  # the body's UVs, so the skin maps land
        assert "baseColorTexture" in doc["materials"][prim["material"]]["pbrMetallicRoughness"]
    assert image_widths(doc, binary)["skin_head_albedo"] >= 512


def test_try_on_wears_only_the_base_pieces_the_garment_leaves_bare(tmp_path):
    """Try On names the base pieces to wear ("tee", "shorts"): a top alone keeps the shorts, close to the skin; the tee ends at the waist under trousers."""
    names = {}
    for label, pieces, waist in (("top", {"shorts"}, False), ("bottom", {"tee"}, True), ("dress", set(), False)):
        path = tmp_path / f"{label}.glb"
        build_glb(replace(PRESETS["f1"], hair=None), path, height_cm=172.0, texture_size=256, clothes=frozenset(pieces), snug_clothes=True, tee_to_waist=waist)
        doc, _ = read_glb(path)
        names[label] = {n["name"] for n in doc["nodes"]} & {"tee", "shorts"}
    assert names == {"top": {"shorts"}, "bottom": {"tee"}, "dress": set()}


def test_conforming_a_body_moves_its_eyes_and_bones_with_it():
    """Try On drapes on a body a little off the rest pose: the eyes, the rest of the full mesh and the bones go with the skin they sit on."""
    from body3d.body import conform_to

    geom = build_geometry(PRESETS["f1"], 172.0)
    shift = np.array([0.0, 0.0, 0.015])
    moved = conform_to(geom, geom.vertices + shift)
    assert np.allclose(moved.vertices, geom.vertices + shift)
    assert np.allclose(moved.full_vertices_native, geom.full_vertices_native + shift * 10.0, atol=1e-6)  # the eyeballs and all
    assert np.allclose(moved.bone_heads["neck01"], geom.bone_heads["neck01"] + shift, atol=1e-6)
    assert moved.height_cm == pytest.approx(geom.height_cm)
    with pytest.raises(ValueError):
        conform_to(geom, geom.vertices[:-1])


def test_holding_the_body_keeps_it_from_the_neck_down_and_leaves_the_head_the_characters():
    """A garment draped on the body must find the skin where it was: the neck placement reaches 2 to 3 cm down the shoulders unless it is held."""
    geom = build_geometry(PRESETS["f1"], 172.0)
    ch = load("F1")
    free = sculpt(geom, ch)
    held = sculpt(geom, ch, hold_to=geom.vertices)
    n = len(geom.vertices)
    below = geom.vertices[:, 1] <= geom.bone_heads["neck01"][1]
    assert np.abs(free.vertices[:n] - geom.vertices)[below].max() > 0.01  # unheld, the shoulders move
    assert np.abs(held.vertices[:n] - geom.vertices)[below].max() < 1e-9
    face, _ = local_head(held)
    other, _ = local_head(free)
    assert np.abs(face - other).max() < 0.05  # the face itself is the same character's
