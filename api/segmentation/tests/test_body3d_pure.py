"""body3d modules that need only numpy: glTF writer, ring slicing, proxy fitting, parameters."""

import json
from pathlib import Path

import numpy as np
import pytest

from body3d import PRESETS, BodyParams
from body3d.gltf import GltfBuilder, read_glb
from body3d.params import SKIN_TONES
from body3d.proxies import fit_proxy, load_proxy, parse_mhclo
from body3d.rings import Ring, perimeter, ribbon_mesh, slice_loops


def cylinder(radius: float = 0.1, height: float = 1.0, segments: int = 64):
    angles = np.linspace(0, 2 * np.pi, segments, endpoint=False)
    ring = np.stack([radius * np.cos(angles), np.zeros(segments), radius * np.sin(angles)], axis=1)
    levels = np.linspace(0.0, height, 11)
    vertices = np.concatenate([ring + [0, y, 0] for y in levels])
    faces = []
    for level in range(len(levels) - 1):
        for i in range(segments):
            a = level * segments + i
            b = level * segments + (i + 1) % segments
            c = a + segments
            d = b + segments
            faces += [[a, b, c], [b, d, c]]
    return vertices, np.array(faces)


def test_glb_round_trip(tmp_path: Path) -> None:
    builder = GltfBuilder()
    positions = np.array([[0, 0, 0], [1, 0, 0], [0, 1, 0]], dtype=np.float32)
    normals = np.tile([0.0, 0.0, 1.0], (3, 1))
    uv = np.array([[0, 0], [1, 0], [0, 1]], dtype=np.float32)
    primitive = {
        "attributes": {"POSITION": positions, "NORMAL": normals, "TEXCOORD_0": uv},
        "indices": np.array([0, 1, 2]),
        "material": builder.add_material({"name": "m", "pbrMetallicRoughness": {"metallicFactor": 0.0}}),
    }
    mesh = builder.add_mesh("tri", [primitive])
    node = builder.add_node("tri", mesh=mesh, extras={"label": "x"})
    path = builder.write(tmp_path / "t.glb", [node])
    document, binary = read_glb(path)
    assert document["asset"]["version"] == "2.0"
    assert document["nodes"][0]["extras"] == {"label": "x"}
    accessor = document["accessors"][document["meshes"][0]["primitives"][0]["attributes"]["POSITION"]]
    assert accessor["count"] == 3 and accessor["max"] == [1.0, 1.0, 0.0]
    view = document["bufferViews"][accessor["bufferView"]]
    read = np.frombuffer(binary, dtype=np.float32, count=9, offset=view["byteOffset"]).reshape(3, 3)
    assert np.array_equal(read, positions)
    json.dumps(document)


def test_slice_loops_finds_the_cylinder_circumference() -> None:
    vertices, faces = cylinder(radius=0.1)
    loops = slice_loops(vertices, faces, np.array([0.0, 0.5, 0.0]), np.array([0.0, 1.0, 0.0]))
    assert len(loops) == 1
    expected = 2 * np.pi * 0.1
    assert perimeter(loops[0]) == pytest.approx(expected, rel=0.01)


def test_slice_loops_empty_when_plane_misses_the_mesh() -> None:
    vertices, faces = cylinder()
    assert slice_loops(vertices, faces, np.array([0.0, 5.0, 0.0]), np.array([0.0, 1.0, 0.0])) == []


def test_ribbon_sits_outside_the_loop() -> None:
    vertices, faces = cylinder(radius=0.1)
    loop = slice_loops(vertices, faces, np.array([0.0, 0.5, 0.0]), np.array([0.0, 1.0, 0.0]))[0]
    ring = Ring("waist", loop, np.array([0.0, 1.0, 0.0]), perimeter(loop))
    assert ring.circumference_cm == pytest.approx(62.83, rel=0.01)
    band, triangles = ribbon_mesh(ring)
    radii = np.hypot(band[:, 0], band[:, 2])
    assert radii.min() > 0.1 - 1e-6
    assert len(triangles) == 2 * len(loop)
    assert triangles.max() < len(band)


def write_proxy(directory: Path) -> None:
    (directory / "quad.obj").write_text("v 0 0 0\nv 1 0 0\nv 0 1 0\nvt 0 0\nvt 1 0\nvt 0 1\nf 1/1 2/2 3/3\n")
    (directory / "quad.mhclo").write_text(
        "# test proxy\nname quad\nobj_file quad.obj\n"
        "x_scale 0 1 1.0\ny_scale 0 2 1.0\nz_scale 0 3 1.0\nverts 0\n"
        "0 1 2 1.0 0.0 0.0 0.5 0.0 0.0\n"
        "1\n"
        "0 1 2 0.5 0.5 0.0 0.0 0.1 0.0\n"
    )


def test_proxy_fit_applies_weights_and_scaled_offsets(tmp_path: Path) -> None:
    write_proxy(tmp_path)
    parsed = parse_mhclo(tmp_path / "quad.mhclo")
    assert parsed["ref"].tolist() == [[0, 1, 2], [1, 1, 1], [0, 1, 2]]
    proxy = load_proxy(tmp_path, "quad")
    base = np.array([[0, 0, 0], [2, 0, 0], [0, 4, 0], [0, 0, 6]], dtype=np.float64)
    fitted = fit_proxy(proxy, base)
    # x_scale 2.0, y_scale 4.0: the first vertex is anchored at base[0] plus 0.5 * 2.0 along x.
    assert fitted[0].tolist() == pytest.approx([1.0, 0.0, 0.0])
    assert fitted[1].tolist() == pytest.approx([2.0, 0.0, 0.0])
    assert fitted[2].tolist() == pytest.approx([1.0, 0.4, 0.0])


def test_presets_are_valid_and_distinct() -> None:
    assert set(PRESETS) == {"amara", "chidi", "mei", "tom"}
    for preset in PRESETS.values():
        preset.validate()
    tones = {p.skin_tone for p in PRESETS.values()}
    assert len(tones) >= 3
    assert len({p.gender for p in PRESETS.values()}) == 2


@pytest.mark.parametrize(
    "change",
    [{"height": 1.2}, {"gender": -0.1}, {"skin_tone": "purple"}, {"hair_colour": "green"}, {"eye_colour": "red"}, {"african": -1.0}],
)
def test_validate_rejects_bad_values(change: dict) -> None:
    with pytest.raises(ValueError):
        BodyParams(**change).validate()


def test_skin_tones_cover_light_to_very_dark() -> None:
    luminance = {k: 0.2126 * r + 0.7152 * g + 0.0722 * b for k, (r, g, b) in SKIN_TONES.items()}
    assert luminance["very_light"] > 3 * luminance["ebony"]
    assert len(SKIN_TONES) >= 8
