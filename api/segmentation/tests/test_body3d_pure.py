"""body3d modules that need only numpy: glTF writer, ring slicing, proxy fitting, parameters."""

import json
from pathlib import Path

import numpy as np
import pytest

from body3d import PRESETS, BodyParams
from body3d.__main__ import resolve_params
from body3d.gltf import GltfBuilder, read_glb
from body3d.params import HAIR_COLOURS, SKIN_TONES, WRAP_COLOURS, WRAPS, hair_styles
from body3d.proxies import fit_proxy, load_proxy, parse_mhclo
from body3d.rings import Ring, perimeter, ribbon_mesh, slice_loops, tape_loop, torso_rings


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


def test_torso_rings_sit_at_the_mesh_landmarks_and_measure_its_girth() -> None:
    # A torso of elliptical sections: widest at the seat (0.85 m), narrowest at the waist (1.08 m), fullest in front at the bust (1.25 m).
    levels = np.linspace(0.7, 1.5, 81)
    half_width = np.interp(levels, [0.7, 0.85, 1.08, 1.25, 1.4, 1.5], [0.18, 0.20, 0.13, 0.16, 0.15, 0.12])
    half_depth = np.interp(levels, [0.7, 0.85, 1.08, 1.25, 1.4, 1.5], [0.11, 0.12, 0.09, 0.12, 0.10, 0.08])
    angles = np.linspace(0, 2 * np.pi, 96, endpoint=False)
    vertices = np.concatenate([np.stack([a * np.cos(angles), np.full(96, y), b * np.sin(angles)], axis=1) for y, a, b in zip(levels, half_width, half_depth, strict=True)])
    faces = []
    for r in range(80):
        for i in range(96):
            j = (i + 1) % 96
            faces += [[r * 96 + i, r * 96 + j, (r + 1) * 96 + i], [r * 96 + j, (r + 1) * 96 + j, (r + 1) * 96 + i]]
    faces = np.array(faces)
    rings = torso_rings(vertices, faces, 1.7, 0.0, 0.75)
    for name, level in (("chest", 1.25), ("waist", 1.08), ("hip", 0.85)):
        y = float(rings[name].loop[:, 1].mean())
        a, b = np.interp(y, levels, half_width), np.interp(y, levels, half_depth)
        h = ((a - b) / (a + b)) ** 2
        ellipse_cm = np.pi * (a + b) * (1 + 3 * h / (10 + np.sqrt(4 - 3 * h))) * 100
        assert y == pytest.approx(level, abs=0.03)
        assert rings[name].circumference_cm == pytest.approx(ellipse_cm, rel=0.01)


def test_tape_bridges_hollows_like_a_tape_measure() -> None:
    # A 20 cm square with a 5 cm deep notch in one side: the tape spans the notch.
    square = [[0.0, 0.0, 0.0], [0.08, 0.0, 0.0], [0.1, 0.0, 0.05], [0.12, 0.0, 0.0], [0.2, 0.0, 0.0], [0.2, 0.0, 0.2], [0.0, 0.0, 0.2]]
    loop = np.array(square)
    assert perimeter(loop) > 0.8
    tape = tape_loop(loop, np.array([0.0, 1.0, 0.0]))
    assert perimeter(tape) == pytest.approx(0.8, abs=1e-9)
    assert np.abs(tape[:, 1]).max() == 0.0


def write_proxy(directory: Path) -> None:
    (directory / "quad.obj").write_text("v 0 0 0\nv 1 0 0\nv 0 1 0\nvt 0 0\nvt 1 0\nvt 0 1\nf 1/1 2/2 3/3\n")
    (directory / "quad.mhclo").write_text(
        "# test proxy\nname quad\nobj_file quad.obj\nx_scale 0 1 1.0\ny_scale 0 2 1.0\nz_scale 0 3 1.0\nverts 0\n0 1 2 1.0 0.0 0.0 0.5 0.0 0.0\n1\n0 1 2 0.5 0.5 0.0 0.0 0.1 0.0\n"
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


@pytest.mark.parametrize(
    "change",
    [{"height": 1.2}, {"gender": -0.1}, {"skin_tone": "purple"}, {"hair_colour": "green"}, {"eye_colour": "red"}, {"african": -1.0}],
)
def test_validate_rejects_bad_values(change: dict) -> None:
    with pytest.raises(ValueError):
        BodyParams(**change).validate()


def test_cli_params_override_the_preset(tmp_path: Path) -> None:
    params = resolve_params("tom", '{"weight": 0.3, "skin_tone": "deep", "name": "custom"}')
    assert (params.weight, params.skin_tone, params.name, params.height) == (0.3, "deep", "custom", PRESETS["tom"].height)
    file = tmp_path / "body.json"
    file.write_text(json.dumps({"gender": 0.2, "african": 0.5, "asian": 0.5, "caucasian": 0.0}))
    assert resolve_params("amara", str(file)).gender == 0.2
    assert resolve_params("mei", None) is PRESETS["mei"]


@pytest.mark.parametrize("overrides", ['{"wingspan": 1.0}', '{"weight": 3.5}', "[1, 2]"])
def test_cli_params_reject_unknown_or_bad_values(overrides: str) -> None:
    with pytest.raises(ValueError):
        resolve_params("amara", overrides)


def test_asset_download_refuses_a_file_that_differs_from_its_pin(tmp_path) -> None:
    import hashlib

    from body3d.fetch_assets import HDRI_SHA256, MAKEHUMAN_SHA256, _download

    source = tmp_path / "source.bin"
    source.write_bytes(b"asset bytes")
    url = source.as_uri()

    good = tmp_path / "good.bin"
    _download(url, good, hashlib.sha256(b"asset bytes").hexdigest())
    assert good.read_bytes() == b"asset bytes"

    bad = tmp_path / "bad.bin"
    with pytest.raises(RuntimeError, match="pinned"):
        _download(url, bad, MAKEHUMAN_SHA256)
    assert not bad.exists()  # a refused file is not left behind
    assert set(HDRI_SHA256) == {"1k", "4k"} and all(len(h) == 64 for h in HDRI_SHA256.values())


# The ids api/common stores and validates (migration 0099, docs/api.md): every one of them is a style body3d can build.
API_HAIR_STYLES = {"afro", "twists", "locs", "braids", "low_cut", "fade", "bald", "straight", "wavy", "bob", "side_part", "crop", "hijab", "head_wrap"}
API_HAIR_COLOURS = {"black", "dark_brown", "brown", "auburn", "burgundy", "blonde", "grey", "white"}
API_SKIN_TONES = {"very_light", "light", "light_medium", "medium", "medium_deep", "deep", "very_deep", "ebony"}


def test_body3d_builds_every_style_colour_and_tone_the_api_offers() -> None:
    assert API_HAIR_STYLES <= set(hair_styles())
    assert set(HAIR_COLOURS) == API_HAIR_COLOURS
    assert set(SKIN_TONES) == API_SKIN_TONES
    assert set(WRAP_COLOURS) == {"ivory", "black", "navy", "sage", "terracotta", "dusty_rose"}
    for style in API_HAIR_STYLES:
        colour = WRAP_COLOURS[0] if style in WRAPS else "black"
        BodyParams(hair=style, hair_colour=colour).validate()


def test_a_wrap_takes_a_fabric_and_a_style_takes_a_hair_colour() -> None:
    with pytest.raises(ValueError):
        BodyParams(hair="hijab", hair_colour="auburn").validate()
    with pytest.raises(ValueError):
        BodyParams(hair="fade", hair_colour="navy").validate()
    with pytest.raises(ValueError):
        BodyParams(hair="mohawk").validate()


def test_the_weight_axis_runs_past_one_and_the_cup_size_reaches_the_phenotype() -> None:
    params = BodyParams(weight=2.4, cupsize=0.8)
    params.validate()
    assert params.phenotype()["weight"] == 2.4 and params.phenotype()["cupsize"] == 0.8
    with pytest.raises(ValueError):
        BodyParams(weight=3.2).validate()
    with pytest.raises(ValueError):
        BodyParams(cupsize=1.3).validate()


def test_pale_hair_has_a_shallower_clump_contrast_than_dark_hair() -> None:
    from body3d.hair_shells import hair_texture

    def spread(colour: tuple[int, int, int]) -> float:
        rgb = hair_texture("bob", colour)[..., :3].astype(np.float64)
        return float(np.mean(np.std(rgb, axis=(0, 1)) / (np.mean(rgb, axis=(0, 1)) + 1e-9)))

    assert spread((176, 136, 82)) < 0.9 * spread((78, 52, 34))


def test_straight_hair_has_a_shallower_clump_contrast_than_an_afro_so_layers_do_not_read_as_plaid() -> None:
    from body3d.hair_shells import hair_texture

    def spread(kind: str) -> float:
        rgb = hair_texture(kind, (104, 48, 28))[..., :3].astype(np.float64)
        return float(np.mean(np.std(rgb, axis=(0, 1)) / (np.mean(rgb, axis=(0, 1)) + 1e-9)))

    assert spread("side") < 0.75 * spread("afro")
    straight = hair_texture("side", (104, 48, 28))[..., :3].astype(np.float64).mean(axis=(1, 2))  # brightness by row
    assert straight.std() / straight.mean() < 0.05  # no bands across the strands, which cross the clumps as a plaid
    assert hair_texture("side", (104, 48, 28))[..., 3].min() >= 0.85 * 255  # a see-through layer would show the darker one under it
