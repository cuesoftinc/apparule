"""End to end: Anny parameters in, a metric A-pose glTF with PBR skin and measurement rings out."""

from __future__ import annotations

import io

import numpy as np
import pytest
from PIL import Image
from scipy.spatial import ConvexHull

from body3d.rings import RING_LABELS

NAMES = ("amara", "chidi", "mei", "tom")
HEIGHTS = {"amara": 172.0, "chidi": 186.0, "mei": 158.0, "tom": 178.0}


def accessor_array(doc: dict, binary: bytes, index: int) -> np.ndarray:
    accessor = doc["accessors"][index]
    view = doc["bufferViews"][accessor["bufferView"]]
    dtype = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[accessor["componentType"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[accessor["type"]]
    data = np.frombuffer(binary, dtype=dtype, count=accessor["count"] * width, offset=view["byteOffset"])
    return data.reshape(accessor["count"], width) if width > 1 else data


def mesh_named(doc: dict, name: str) -> dict:
    return next(m for m in doc["meshes"] if m["name"] == name)


def decode_image(doc: dict, binary: bytes, name: str) -> np.ndarray:
    image = next(i for i in doc["images"] if i["name"] == name)
    view = doc["bufferViews"][image["bufferView"]]
    raw = binary[view["byteOffset"] : view["byteOffset"] + view["byteLength"]]
    return np.asarray(Image.open(io.BytesIO(raw)).convert("RGB"))


@pytest.mark.parametrize("name", NAMES)
def test_stature_is_metric(exported, name):
    doc, binary = exported[name]["doc"], exported[name]["bin"]
    body = mesh_named(doc, "body")["primitives"][0]
    positions = accessor_array(doc, binary, body["attributes"]["POSITION"])
    stature_cm = (positions[:, 1].max() - positions[:, 1].min()) * 100.0
    assert stature_cm == pytest.approx(exported[name]["info"]["measurements"]["height_cm"], abs=1.0)
    assert positions[:, 1].min() == pytest.approx(0.0, abs=0.01)
    assert exported[name]["info"]["units"] == "m"
    assert exported[name]["info"]["measurements"]["height_cm"] > 100


@pytest.mark.parametrize("name", NAMES)
def test_standard_a_pose(exported, name):
    assert 35.0 <= exported[name]["info"]["arm_angle_deg"] <= 55.0
    assert exported[name]["info"]["pose"] == "A"


@pytest.mark.parametrize("name", NAMES)
def test_body_has_uvs_normals_and_tangents(exported, name):
    doc, binary = exported[name]["doc"], exported[name]["bin"]
    attrs = mesh_named(doc, "body")["primitives"][0]["attributes"]
    uv = accessor_array(doc, binary, attrs["TEXCOORD_0"])
    normals = accessor_array(doc, binary, attrs["NORMAL"])
    tangents = accessor_array(doc, binary, attrs["TANGENT"])
    assert uv.min() >= -1e-6 and uv.max() <= 1.0 + 1e-6
    assert np.abs(np.linalg.norm(normals, axis=1) - 1.0).max() < 1e-3
    assert set(np.unique(tangents[:, 3])) <= {-1.0, 1.0}
    assert len(uv) == len(normals) == len(tangents)


@pytest.mark.parametrize("name", NAMES)
def test_skin_material_is_pbr(exported, name):
    doc = exported[name]["doc"]
    skin = next(m for m in doc["materials"] if m["name"] == "skin")
    assert {"KHR_materials_clearcoat", "KHR_materials_sheen", "KHR_materials_ior"} <= set(skin["extensions"])
    assert skin["pbrMetallicRoughness"]["metallicFactor"] == 0.0
    for key in ("baseColorTexture", "metallicRoughnessTexture"):
        assert key in skin["pbrMetallicRoughness"]
    assert "normalTexture" in skin and "occlusionTexture" in skin
    names = {m["name"] for m in doc["materials"]}
    assert {"eyes", "hair", "eyebrows"} <= names
    assert ("eyelashes" in names) == bool(exported[name]["info"]["params"]["eyelashes"])


@pytest.mark.parametrize("name", NAMES)
def test_normal_map_is_tangent_space_and_roughness_in_range(exported, name):
    doc, binary = exported[name]["doc"], exported[name]["bin"]
    normal = decode_image(doc, binary, "skin_normal").astype(np.float32)
    assert normal[..., 2].mean() > 235  # mostly pointing out of the surface
    assert abs(normal[..., 0].mean() - 128) < 6 and abs(normal[..., 1].mean() - 128) < 6
    orm = decode_image(doc, binary, "skin_occlusion_roughness")
    roughness = orm[..., 1].astype(np.float32) / 255.0
    assert 0.3 < roughness.mean() < 0.8


@pytest.mark.parametrize("name", NAMES)
def test_rings_carry_the_measurements(exported, name):
    doc, info = exported[name]["doc"], exported[name]["info"]
    rings = {n["extras"]["measure"]: n["extras"] for n in doc["nodes"] if n["name"].startswith("ring_")}
    assert set(rings) == set(RING_LABELS)
    for measure, extras in rings.items():
        assert extras["label"] == RING_LABELS[measure]
        key = f"{measure}_cm"
        if key in info["measurements"]:
            assert extras["circumference_cm"] == pytest.approx(info["measurements"][key], abs=0.2)
    assert 55 < info["measurements"]["waist_cm"] < 120
    assert 70 < info["measurements"]["hip_cm"] < 140


def body_mesh_arrays(entry: dict) -> tuple[np.ndarray, np.ndarray]:
    doc, binary = entry["doc"], entry["bin"]
    primitive = mesh_named(doc, "body")["primitives"][0]
    positions = accessor_array(doc, binary, primitive["attributes"]["POSITION"]).astype(np.float64)
    indices = accessor_array(doc, binary, primitive["indices"]).astype(np.int64).reshape(-1, 3)
    return positions, indices


def tape_girth_cm(positions: np.ndarray, triangles: np.ndarray, y: float, half_width: float = 0.3) -> float:
    """Independent tape reading: every edge crossing of the plane y, torso only, wrapped by a convex hull."""
    points = []
    for a, b in ((0, 1), (1, 2), (2, 0)):
        pa, pb = positions[triangles[:, a]], positions[triangles[:, b]]
        crosses = (pa[:, 1] - y) * (pb[:, 1] - y) < 0
        t = (y - pa[crosses, 1]) / (pb[crosses, 1] - pa[crosses, 1])
        points.append(pa[crosses] + t[:, None] * (pb[crosses] - pa[crosses]))
    cut = np.concatenate(points)
    torso = cut[np.abs(cut[:, 0]) < half_width][:, [0, 2]]
    return float(ConvexHull(torso).area * 100.0)  # in 2D, `area` is the hull's perimeter


def ring_positions(entry: dict, measure: str) -> np.ndarray:
    doc, binary = entry["doc"], entry["bin"]
    mesh = mesh_named(doc, f"ring_{measure}")
    return accessor_array(doc, binary, mesh["primitives"][0]["attributes"]["POSITION"])


@pytest.mark.parametrize("name", NAMES)
def test_hip_ring_is_the_fullest_seat_girth(exported, name):
    entry = exported[name]
    positions, triangles = body_mesh_arrays(entry)
    height = positions[:, 1].max()
    midline = (np.abs(positions[:, 0]) < 0.003) & (positions[:, 1] > 0.3 * height) & (positions[:, 1] < 0.6 * height)
    crotch = positions[midline, 1].min()
    waist_bottom = ring_positions(entry, "waist")[:, 1].min()
    levels = np.arange(crotch + 0.02, waist_bottom, 0.0025)
    girths = np.array([tape_girth_cm(positions, triangles, float(y)) for y in levels])
    hip_cm = entry["info"]["measurements"]["hip_cm"]
    hip_y = float(ring_positions(entry, "hip")[:, 1].mean())
    assert len(levels) > 40
    assert hip_cm == pytest.approx(girths.max(), abs=0.3)
    assert crotch + 0.02 - 0.003 <= hip_y <= waist_bottom
    assert tape_girth_cm(positions, triangles, hip_y) == pytest.approx(hip_cm, abs=0.3)


@pytest.mark.parametrize("name", NAMES)
def test_waist_is_annys_waist_circumference(exported, name):
    info = exported[name]["info"]
    assert info["measurements"]["waist_cm"] == pytest.approx(info["anthropometry"]["waist_circumference"] * 100.0, abs=0.2)


def test_bodies_differ(exported):
    stature = {n: exported[n]["info"]["measurements"]["height_cm"] for n in NAMES}
    assert stature["chidi"] > stature["tom"] > stature["amara"] > stature["mei"]
    waist = {n: exported[n]["info"]["measurements"]["waist_cm"] for n in NAMES}
    assert len(set(waist.values())) == 4


def test_skin_tone_range_from_very_light_to_ebony(tone_pair):
    def luminance(entry):
        rgb = decode_image(entry["doc"], entry["bin"], "skin_albedo").astype(np.float32) / 255.0
        covered = rgb.sum(axis=2) > 0.05
        return float((rgb[covered] @ np.array([0.2126, 0.7152, 0.0722])).mean())

    light, dark = luminance(tone_pair["very_light"]), luminance(tone_pair["ebony"])
    assert light > 2.5 * dark
    assert dark > 0.05  # dark skin keeps visible detail, never a black silhouette


def test_glb_structure_is_consistent(exported):
    doc, binary = exported["amara"]["doc"], exported["amara"]["bin"]
    for accessor in doc["accessors"]:
        view = doc["bufferViews"][accessor["bufferView"]]
        assert view["byteOffset"] + view["byteLength"] <= len(binary)
    for mesh in doc["meshes"]:
        for primitive in mesh["primitives"]:
            vertex_count = doc["accessors"][primitive["attributes"]["POSITION"]]["count"]
            indices = accessor_array(doc, binary, primitive["indices"])
            assert indices.max() < vertex_count
            assert len(indices) % 3 == 0
    assert doc["asset"]["version"] == "2.0"


@pytest.mark.parametrize("name", NAMES)
def test_clothes_are_knit_garments_that_follow_the_body(exported, name):
    from scipy.spatial import cKDTree

    doc, binary = exported[name]["doc"], exported[name]["bin"]
    meshes = {m["name"] for m in doc["meshes"]}
    assert {"tee", "shorts"} <= meshes and not {"briefs", "bandeau"} & meshes  # every body, men included, wears both
    cloth = next(m for m in doc["materials"] if m["name"] == "cloth")
    assert "KHR_materials_sheen" in cloth["extensions"] and cloth["doubleSided"]
    assert {"fabric_albedo", "fabric_normal", "fabric_occlusion_roughness"} <= {i["name"] for i in doc["images"]}
    body_prim = mesh_named(doc, "body")["primitives"][0]
    body = accessor_array(doc, binary, body_prim["attributes"]["POSITION"])
    tri = body[accessor_array(doc, binary, body_prim["indices"]).reshape(-1, 3)]
    # vertices, face centres and edge midpoints: a point cloud dense enough to stand in for the surface
    tree = cKDTree(np.concatenate([body, tri.mean(axis=1), tri[:, [0, 1]].mean(axis=1), tri[:, [1, 2]].mean(axis=1), tri[:, [2, 0]].mean(axis=1)]))
    distance_to_body = {}
    for garment in ("tee", "shorts"):
        pts = accessor_array(doc, binary, mesh_named(doc, garment)["primitives"][0]["attributes"]["POSITION"])
        distance, _ = tree.query(pts)
        assert np.percentile(distance, 95) < 0.02  # a fitted cut that bridges hollows by a centimetre, never floating
        assert distance.max() < 0.04
        assert distance.mean() > 0.003  # and never buried in the skin
        distance_to_body[garment] = distance.mean()
    assert distance_to_body["tee"] > distance_to_body["shorts"] + 0.001  # the tee rides above the shorts where they overlap


@pytest.mark.parametrize(("name", "kind"), [("amara", "afro"), ("chidi", "crop"), ("mei", "bob"), ("tom", "side")])
def test_strand_hair_grows_from_the_scalp_in_each_style(tmp_path, name, kind):
    from body3d import PRESETS
    from body3d import hair as hair_mod
    from body3d.export import build_glb

    npz = tmp_path / "hair.npz"
    build_glb(PRESETS[name], tmp_path / "b.glb", height_cm=HEIGHTS[name], texture_size=256, hair_npz=npz)
    data = np.load(npz)
    points, radius = data["points"], data["radius"]
    style = hair_mod.STYLES[PRESETS[name].hair]
    assert style.kind == kind
    assert points.shape == (style.strands, style.points, 3) and radius.shape == points.shape[:2]
    assert np.isfinite(points).all() and (radius > 0).all()
    length = np.linalg.norm(np.diff(points, axis=1), axis=2).sum(axis=1)
    assert 0.003 < np.median(length) < 0.25
    roots = points[:, 0]
    tips = points[:, -1]
    top = float(roots[:, 1].max())
    assert (roots[:, 1] > top - 0.25).all()  # every root sits on the head or nape, none on the shoulders
    assert (np.linalg.norm(tips - roots, axis=1) > 0.002).mean() > 0.95
    if kind == "afro":
        assert float(np.abs(tips[:, 0]).max()) > 0.12  # the afro stands well clear of the skull
    if kind == "bob":
        assert float(tips[:, 1].min()) < top - 0.15  # the bob falls to the jaw


@pytest.mark.parametrize("name", NAMES)
def test_clothes_cover_the_trunk_and_thighs_and_leave_the_limbs_bare(exported, name):
    doc, binary = exported[name]["doc"], exported[name]["bin"]
    body = accessor_array(doc, binary, mesh_named(doc, "body")["primitives"][0]["attributes"]["POSITION"])
    stature = float(body[:, 1].max())
    reach = float(np.abs(body[:, 0]).max())  # the A-pose hands are the widest part of the body
    hip_half_width = exported[name]["info"]["measurements"]["hip_cm"] / 100 / 4  # a loose bound on the pelvis half width
    tee = accessor_array(doc, binary, mesh_named(doc, "tee")["primitives"][0]["attributes"]["POSITION"])
    shorts = accessor_array(doc, binary, mesh_named(doc, "shorts")["primitives"][0]["attributes"]["POSITION"])
    assert np.abs(tee[:, 0]).max() < 0.6 * reach  # short sleeves: the forearms and hands stay bare
    assert tee[:, 1].max() < 0.9 * stature  # the head and neck stay bare
    assert 0.38 * stature < tee[:, 1].min() < 0.56 * stature  # the hem sits at the hips
    assert np.abs(shorts[:, 0]).max() < hip_half_width + 0.08
    assert shorts[:, 1].max() < 0.62 * stature  # and nothing climbs above the waist
    assert 0.3 * stature < shorts[:, 1].min() < 0.42 * stature  # mid-thigh: the knees and shins stay bare


@pytest.mark.parametrize("name", NAMES)
def test_hair_lining_is_a_solid_dark_surface_without_the_strand_texture(exported, name):
    doc = exported[name]["doc"]
    materials = {m["name"]: m for m in doc["materials"]}
    assert "baseColorTexture" in materials["hair"]["pbrMetallicRoughness"]
    lining = materials["hair_lining"]["pbrMetallicRoughness"]
    assert "baseColorTexture" not in lining and len(lining["baseColorFactor"]) == 4  # gaps in the shells show hair, never the sky


def test_skin_luminance_is_exported_and_splits_deep_from_light_skin_at_the_viewers_threshold(exported):
    lum = {n: exported[n]["info"]["skin_luminance"] for n in NAMES}
    assert all(0.0 < v < 1.0 for v in lum.values())  # the viewer picks its backdrop from this number
    assert lum["amara"] < lum["chidi"] < 0.2 < lum["mei"] < lum["tom"]  # 0.2 is the viewer's deep-skin threshold
