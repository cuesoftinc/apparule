"""body3d photoreal parts that need only numpy: melanin skin model, cellular noise, garment clipping, fibre and knit textures."""

import numpy as np
import pytest

from body3d.garments import clip_mesh, knit_tile, subdivide
from body3d.hair_cards import fibre_atlas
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
def test_fibre_atlas_has_alpha_fibres_in_the_requested_colour(kind: str) -> None:
    atlas = fibre_atlas(kind, (30, 20, 10))
    assert atlas.dtype == np.uint8 and atlas.shape[-1] == 4
    alpha = atlas[..., 3]
    assert 0.1 < (alpha > 0).mean() < 0.95
    rgb = atlas[..., :3][alpha > 200].astype(float).mean(axis=0)
    assert rgb[0] >= rgb[2]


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
