"""body3d photoreal parts (scipy, no Anny): melanin skin model, cellular noise, garment clipping, knit and hair textures, hair shells."""

import numpy as np
import pytest
from scipy.spatial import cKDTree

from body3d.garments import clip_mesh, conform, knit_tile, subdivide
from body3d.hair import STYLES, HeadFrame, Strands
from body3d.hair_shells import ALPHA_CUTOFF, TILE, build_shells, hair_texture
from body3d.noise import worley
from body3d.params import SKIN_TONES
from body3d.skin_model import MELANIN, albedo_linear


def grid(n: int = 12):
    xs = np.linspace(-1, 1, n)
    ys = np.linspace(-1, 1, n)
    vertices = np.array([[x, y, 0.0] for y in ys for x in xs])
    faces = []
    for j in range(n - 1):
        for i in range(n - 1):
            a, b, c, d = j * n + i, j * n + i + 1, (j + 1) * n + i, (j + 1) * n + i + 1
            faces += [[a, b, c], [b, d, c]]
    return vertices, np.array(faces)


def test_every_tone_has_melanin_and_darkens_monotonically() -> None:
    assert set(MELANIN) == set(SKIN_TONES)
    order = ["very_light", "light", "light_medium", "medium", "medium_deep", "deep", "very_deep", "ebony"]
    lum = [float(albedo_linear(MELANIN[t]) @ np.array([0.2126, 0.7152, 0.0722])) for t in order]
    assert all(a > b for a, b in zip(lum, lum[1:], strict=False))


def test_blood_reddens_skin_without_lightening_it() -> None:
    plain = albedo_linear(0.6, 0.0)
    flushed = albedo_linear(0.6, 0.5)
    assert flushed[0] / flushed[1] > plain[0] / plain[1]
    assert flushed.sum() < plain.sum()


def test_worley_is_deterministic_and_bounded() -> None:
    pts = np.random.default_rng(1).random((500, 3)).astype(np.float32) * 0.05
    d1, r1 = worley(pts, 0.004, seed=3)
    d2, r2 = worley(pts, 0.004, seed=3)
    assert np.array_equal(d1, d2) and np.array_equal(r1, r2)
    assert d1.min() >= 0.0 and d1.max() < 1.8
    assert r1.min() >= 0.0 and r1.max() <= 1.0
    assert d1.std() > 0.05


def test_clip_mesh_keeps_only_the_positive_side_and_cuts_on_the_line() -> None:
    vertices, faces = grid()
    f = vertices[:, 1] - 0.13
    verts, out_faces, _, ff = clip_mesh(vertices, faces, f, {})
    used = np.unique(out_faces)
    assert len(out_faces) > 0
    assert verts[used][:, 1].min() >= 0.13 - 1e-6
    assert np.isclose(verts[used][:, 1].min(), 0.13, atol=1e-6)
    tri = verts[out_faces]
    area = 0.5 * np.abs(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])[:, 2]).sum()
    assert np.isclose(area, 2.0 * (1.0 - 0.13), atol=1e-6)
    assert np.allclose(ff[used][np.isclose(verts[used][:, 1], 0.13)], 0.0, atol=1e-6)


def test_clip_mesh_with_nothing_inside_is_empty() -> None:
    vertices, faces = grid()
    _, out_faces, _, _ = clip_mesh(vertices, faces, vertices[:, 1] - 5.0, {})
    assert len(out_faces) == 0


def test_knit_tile_is_seamless_and_has_relief() -> None:
    albedo, normal, orm = knit_tile(128)
    assert albedo.shape == normal.shape == orm.shape == (128, 128, 3)
    n = normal.astype(np.float32) / 255.0 * 2 - 1
    assert n[..., 2].min() > 0.2
    assert np.abs(n[..., :2]).max() > 0.2
    seam = np.abs(albedo[:, 0].astype(int) - albedo[:, -1].astype(int)).mean()
    inner = np.abs(albedo[:, 63].astype(int) - albedo[:, 64].astype(int)).mean()
    assert seam < 3 * inner + 6


@pytest.mark.parametrize("kind", ["afro", "crop", "bob", "side"])
def test_hair_texture_is_a_seamless_mostly_solid_clump_pattern_in_the_hair_colour(kind: str) -> None:
    tile = hair_texture(kind, (30, 20, 10))
    assert tile.dtype == np.uint8 and tile.shape == (TILE, TILE, 4)
    alpha = tile[..., 3].astype(float) / 255.0
    # the frizz is in the tone and never a hole: a hole in a layer at a grazing angle is a ragged shard, and the vertex alpha alone shapes the edge
    assert (alpha > ALPHA_CUTOFF).mean() == 1.0
    assert alpha.min() > 0.6  # alpha-to-coverage and mip levels pinhole a layer that sits near the cut-off, and the pinholes show the sky
    assert tile[..., :3].astype(float).std() > 3.0  # the clumps still read as tone
    assert 0.85 < alpha.mean() < 0.99  # near-solid (8bf9fc585): a see-through layer shows the darker one under it as a plaid, yet the clump pattern still varies
    assert alpha.max() - alpha.min() > 0.1
    rgb = tile[..., :3].astype(float).mean(axis=(0, 1))
    assert rgb[0] >= rgb[2]
    for a, b in ((tile[0], tile[-1]), (tile[:, 0], tile[:, -1])):
        assert np.abs(a.astype(int) - b.astype(int)).mean() < 14.0


def synthetic_strands(radius: float = 0.16, strands: int = 4000, points: int = 6, seed: int = 2) -> tuple[Strands, np.ndarray]:
    """Radial strands over the upper sphere, rooted at 0.09 m: a stand-in for an afro."""
    rng = np.random.default_rng(seed)
    direction = rng.normal(size=(strands, 3))
    direction[:, 1] = np.abs(direction[:, 1]) + 0.2
    direction /= np.linalg.norm(direction, axis=1, keepdims=True)
    reach = np.linspace(0.09, radius, points)[None, :, None]
    pts = (np.array([0.0, 1.6, 0.0]) + direction[:, None, :] * reach).astype(np.float32)
    return Strands(points=pts, radius=np.full(pts.shape[:2], 1e-4, np.float32), clump=np.zeros(strands, np.int32), root_normal=direction.astype(np.float32)), np.array(
        [0.0, 1.6, 0.0]
    )


def synthetic_frame(centre: np.ndarray) -> HeadFrame:
    return HeadFrame(centre=centre, eye_y=1.6, top_y=1.72, brow_y=1.63, chin_y=1.47, nose=centre + [0, -0.03, 0.1], scale=1.0, radii=np.array([0.075, 0.12, 0.09]))


def test_shells_wrap_the_strand_cloud_as_outward_layers_with_a_dark_inward_lining() -> None:
    strands, centre = synthetic_strands()
    shells, lining = build_shells(strands, STYLES["afro01"], synthetic_frame(centre))
    for part in (shells, lining):
        assert len(part["positions"]) == len(part["normals"]) == len(part["uv"]) == len(part["colours"])
        assert part["indices"].max() < len(part["positions"]) and len(part["indices"]) % 3 == 0 and len(part["indices"]) > 3000
        assert part["colours"].dtype == np.uint8 and part["colours"].shape[1] == 4
    radius = np.linalg.norm(shells["positions"] - centre, axis=1)
    seen = shells["colours"][:, 3] > 127
    assert 0.09 < radius[seen].min() and radius.max() < 0.17  # visible hair is between the roots and the tips, never a spike beyond them
    outward = np.einsum("ij,ij->i", shells["normals"], shells["positions"] - centre)
    assert (outward > 0).all()
    tri = shells["positions"][shells["indices"].reshape(-1, 3)]
    winding = np.einsum("ij,ij->i", np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), tri.mean(axis=1) - centre)
    assert (winding > 0).mean() > 0.99  # front faces look outwards, so single-sided materials cull the far side
    inner = lining["positions"][lining["indices"].reshape(-1, 3)]
    inward = np.einsum("ij,ij->i", np.cross(inner[:, 1] - inner[:, 0], inner[:, 2] - inner[:, 0]), inner.mean(axis=1) - centre)
    assert (inward < 0).mean() > 0.99
    assert lining["colours"][:, :3].max() < shells["colours"][:, :3].min()


def test_shells_leave_the_face_open() -> None:
    strands, centre = synthetic_strands()
    shells, _ = build_shells(strands, STYLES["afro01"], synthetic_frame(centre))
    p = shells["positions"]
    face = (np.abs(p[:, 0] - centre[0]) < 0.06) & (p[:, 2] > centre[2] + 0.02) & (p[:, 1] < 1.62)
    assert not face.any()


@pytest.mark.parametrize("name", ["afro01", "short02", "bob01", "short01"])
def test_shell_edge_is_a_smooth_alpha_ramp_never_a_staircase_of_cells(name: str) -> None:
    strands, centre = synthetic_strands()
    shells, _ = build_shells(strands, STYLES[name], synthetic_frame(centre))
    alpha = shells["colours"][:, 3] / 255.0
    ramp = ((alpha > 0.1) & (alpha < 0.9)).sum() / (alpha > 0.1).sum()
    assert ramp > 0.04  # a binary alpha is a stair-stepped hairline once the cut-off thresholds it
    assert (alpha[alpha > 0.1] > 0.5).mean() > 0.8  # and most of the hair is still opaque


@pytest.mark.parametrize("name", ["afro01", "short02", "bob01", "short01"])
def test_shell_edges_close_onto_the_lining_so_no_dark_void_opens_between_hair_and_head(name: str) -> None:
    strands, centre = synthetic_strands()
    shells, lining = build_shells(strands, STYLES[name], synthetic_frame(centre))
    alpha = shells["colours"][:, 3] / 255.0
    edge = (alpha > 0.05) & (alpha < 0.5)
    assert edge.sum() > 500
    gap, _ = cKDTree(lining["positions"]).query(shells["positions"][edge])
    assert np.percentile(gap, 95) < 0.012  # the layers sink or roll into the lining at every edge; a flared edge stands 3 cm or more off it


def test_the_hanging_styles_taper_wider_than_the_short_ones() -> None:
    assert STYLES["afro01"].taper_deg > STYLES["bob01"].taper_deg > STYLES["short02"].taper_deg > 0


def test_conform_closes_the_cracks_a_refined_patch_leaves_in_a_coarse_mesh() -> None:
    vertices, faces = grid(8)
    normals = np.tile([0.0, 0.0, 1.0], (len(vertices), 1))
    near = vertices[faces].mean(axis=1)[:, 0] < 0.0
    sv, sf_near, sn = subdivide(vertices, faces[near], normals, rounds=2)

    def open_edges(f: np.ndarray, v: np.ndarray) -> int:
        e = np.sort(np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]), axis=1)
        unique, count = np.unique(e, axis=0, return_counts=True)
        mid = 0.5 * (v[unique[:, 0]] + v[unique[:, 1]])
        inner = (np.abs(mid[:, 0]) < 0.999) & (np.abs(mid[:, 1]) < 0.999)
        return int(((count == 1) & inner).sum())

    assert open_edges(np.concatenate([faces[~near], sf_near]), sv) > 0  # the T-junctions a pinhole shows through
    cv, cf, cn = conform(sv, sn, faces[~near], sf_near, rounds=2)
    assert open_edges(cf, cv) == 0 and len(cn) == len(cv)


def test_subdivide_keeps_the_surface_and_quadruples_the_faces() -> None:
    vertices, faces = grid(6)
    normals = np.tile([0.0, 0.0, 1.0], (len(vertices), 1))
    sv, sf, sn = subdivide(vertices, faces, normals, rounds=2)
    assert len(sf) == 16 * len(faces) and len(sn) == len(sv)
    assert np.allclose(sv[:, 2], 0.0)

    def area(v, f):
        tri = v[f]
        return 0.5 * np.linalg.norm(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), axis=1).sum()

    assert np.isclose(area(sv, sf), area(vertices, faces))
    assert len(np.unique(np.round(sv, 9), axis=0)) == len(sv)  # shared edges share their midpoint


# ---- per-person faces, vellus, welded garments, baked occlusion (real Anny) -----------------------------------------------


def test_face_and_expression_values_are_range_checked() -> None:
    from dataclasses import replace

    from body3d.params import PRESETS

    with pytest.raises(ValueError):
        replace(PRESETS["amara"], face={"nose-flaring-incr": 1.5}).validate()
    with pytest.raises(ValueError):
        replace(PRESETS["amara"], expression={"mouthSmileLeft": -0.1}).validate()
    with pytest.raises(ValueError):
        replace(PRESETS["amara"], clothing="neon").validate()
    faces = [tuple(sorted(p.face.items())) for p in PRESETS.values()]
    assert len(set(faces)) == 4 and all(p.face for p in PRESETS.values())


def test_local_changes_move_the_face_and_leave_the_stature() -> None:
    from dataclasses import replace

    from body3d.body import build_geometry
    from body3d.params import PRESETS

    base = replace(PRESETS["tom"], face={}, expression={})
    changed = replace(base, face={"nose-width1-incr": 0.8, "mouth-lowerlip-volume-incr": 0.8})
    a, b = build_geometry(base, 178.0), build_geometry(changed, 178.0)
    moved = np.linalg.norm(a.vertices - b.vertices, axis=1)
    assert moved.max() > 0.002  # millimetres in the nose and lip
    assert a.height_cm == pytest.approx(b.height_cm, abs=0.5)
    assert moved[a.vertices[:, 1] < 1.2].max() < 1e-4  # the legs do not change


def test_expression_closes_the_mouth_gap() -> None:
    from dataclasses import replace

    from body3d.body import build_geometry
    from body3d.params import PRESETS

    base = replace(PRESETS["mei"], expression={})
    pressed = replace(base, expression={"mouthPressLeft": 0.6, "mouthPressRight": 0.6})
    a, b = build_geometry(base, 158.0), build_geometry(pressed, 158.0)
    assert np.linalg.norm(a.vertices - b.vertices, axis=1).max() > 0.0005


def test_vellus_lies_on_the_skin_and_men_carry_more_body_hair() -> None:
    from body3d.body import build_geometry
    from body3d.params import PRESETS
    from body3d.vellus import build_vellus

    out = {}
    for name, height in (("chidi", 186.0), ("amara", 172.0)):
        geom = build_geometry(PRESETS[name], height)
        out[name] = (geom, build_vellus(geom, geom.params))
    for geom, data in out.values():
        pts = data["fuzz_points"]
        assert pts.shape[1:] == (3, 3) and len(pts) > 100000
        from scipy.spatial import cKDTree

        faces = geom.faces[geom.part == 0]
        surface = np.concatenate([geom.vertices, geom.vertices[faces].mean(axis=1)])
        gap, _ = cKDTree(surface).query(pts[::50, 0])
        assert gap.max() < 0.02  # roots sit on the surface (nearest vertex or face centre within the mesh spacing)
        length = np.linalg.norm(pts[:, -1] - pts[:, 0], axis=1)
        assert 0.0005 < length.min() and length.max() < 0.005
        assert (data["fuzz_radius"] < 5e-5).all()
    assert len(out["chidi"][1]["body_points"]) > 3 * len(out["amara"][1]["body_points"])
    body = out["chidi"][1]["body_points"]
    assert np.linalg.norm(body[:, -1] - body[:, 0], axis=1).max() < 0.014


def test_welded_garments_have_no_duplicate_vertices_and_carry_a_hem_shade() -> None:
    from body3d.body import build_geometry
    from body3d.garments import build_garments
    from body3d.params import PRESETS
    from body3d.rings import measure_rings

    geom = build_geometry(PRESETS["amara"], 172.0)
    ring_map = measure_rings(geom.vertices, geom.faces[geom.part != 1], geom.bone_heads, geom.waist_loop)
    pieces = build_garments(geom, ring_map, geom.params)
    assert {g.name for g in pieces} == {"tee", "shorts"}
    for g in pieces:
        key = np.round(np.concatenate([g.positions, g.uv * 1e3], axis=1), 5)
        assert len(np.unique(key, axis=0)) == len(key)
        shade = 0.78 if g.name == "shorts" else 1.0  # the shorts are a deeper shade of the same dye
        assert g.hem is not None and 0.79 * shade <= g.hem.min() < 0.9 * shade and g.hem.max() == pytest.approx(shade, abs=1e-4)
        assert g.faces.max() < len(g.positions)


def test_exported_vertex_colours_are_8_bit_normalised_and_the_baked_ao_reaches_the_skin_map(tmp_path) -> None:
    from PIL import Image

    from body3d.export import build_glb
    from body3d.gltf import read_glb
    from body3d.params import PRESETS

    flat = np.full((64, 64), 128, dtype=np.uint8)
    ao_path = tmp_path / "ao.png"
    Image.fromarray(flat).save(ao_path)
    info = build_glb(PRESETS["mei"], tmp_path / "m.glb", height_cm=158.0, texture_size=256, ao_image=ao_path)
    assert info["ao_baked"] is True
    doc, _ = read_glb(tmp_path / "m.glb")
    colours = [a for a in doc["accessors"] if a.get("normalized")]
    assert colours and all(a["componentType"] == 5121 and a["type"] == "VEC4" for a in colours)
    plain = build_glb(PRESETS["mei"], tmp_path / "n.glb", height_cm=158.0, texture_size=256)
    assert plain["ao_baked"] is False
