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
