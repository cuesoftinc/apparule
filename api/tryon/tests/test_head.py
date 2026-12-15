"""The fitted body wears the shopper's hair: the look reaches the fit, names its hash and lands in the glb as the Measure body's own hair meshes.

The hair itself is body3d's (api/segmentation); here a hand-made cover stands in for it, and tests_anny/test_anny_hair.py grows the real one on an Anny body."""

import numpy as np
import pytest
from pygltflib import GLTF2
from test_post3d import tube

pytest.importorskip("scipy")
from tryon import head, post3d, service  # noqa: E402
from worker.remote import fit_hash, fit_look  # noqa: E402

M = {"height": 170, "bust": 90, "waist": 70, "hips": 96}


def cover(colour=(20, 16, 14)):
    """A body3d Hair with one shell triangle and one lining triangle."""
    head._body3d()
    from body3d.headcover import Hair

    def part():
        return {
            "positions": np.array([[0, 1.6, 0], [0.1, 1.6, 0], [0, 1.7, 0]], np.float32),
            "normals": np.tile(np.array([0, 0, 1], np.float32), (3, 1)),
            "uv": np.array([[0, 0], [1, 0], [0, 1]], np.float32),
            "colours": np.full((3, 4), 255, np.uint8),
            "indices": np.array([0, 1, 2], np.uint32),
        }

    return Hair(strands=None, shells=part(), lining=part(), atlas=np.full((4, 4, 4), 200, np.uint8), colour=colour)


def test_the_hash_changes_with_the_hair():
    afro, twists = {"hair": "afro", "hair_colour": "black"}, {"hair": "twists", "hair_colour": "black"}
    assert fit_hash(M, "female", afro) != fit_hash(M, "female", twists)
    assert fit_hash(M, "female", afro) != fit_hash(M, "female", {"hair": "afro", "hair_colour": "brown"})
    assert fit_hash(M, "female", afro) != fit_hash(M, "female")
    assert fit_hash(M, "female", afro) == fit_hash(M, "female", dict(afro))


def test_a_malformed_look_is_refused():
    assert fit_look(None) is None and fit_look({"hair": "afro", "hair_colour": "black"}) == {"hair": "afro", "hair_colour": "black"}
    for bad in ({"hair": "afro"}, {"hair": "../x", "hair_colour": "black"}, "afro", {"hair": 1, "hair_colour": "black"}):
        with pytest.raises(ValueError):
            fit_look(bad)
        with pytest.raises(ValueError):
            head.read_look(bad)


def test_a_fit_with_hair_writes_the_hair_meshes_and_its_colour(tmp_path, monkeypatch):
    ref, f = tube(15)
    cloth, cf = tube(17)
    np.savez(tmp_path / "p1.cloth.npz", v=cloth, f=cf, ref=ref)
    seen = {}

    def wear(v, faces, neck, look):
        seen["look"] = look
        return head.Worn(cover(), faces)

    monkeypatch.setattr(head, "wear", wear)
    r = service.fit(tmp_path, {"post_id": "p1", "measures_hash": "abc", "measures": M, "look": {"hair": "afro", "hair_colour": "black"}}, lambda m, w: (tube(19)[0], f))
    assert r["status"] == "ready" and seen["look"] == ("afro", "black")
    g = GLTF2().load_binary(r["glb_key"])
    meshes = {m.name for m in g.meshes}
    assert {"body", "garment", "hair", "hair_lining"} <= meshes
    materials = {m.name: m for m in g.materials}
    assert materials["hair"].alphaMode == "MASK" and materials["hair"].pbrMetallicRoughness.baseColorTexture is not None
    linear = materials["hair_lining"].pbrMetallicRoughness.baseColorFactor
    assert linear[:3] == pytest.approx(post3d.srgb_to_linear([20 / 255, 16 / 255, 14 / 255]), abs=1e-6)  # the lining is the hair colour, black


def test_a_fit_without_a_look_stays_bare_headed(tmp_path):
    ref, f = tube(15)
    cloth, cf = tube(17)
    np.savez(tmp_path / "p1.cloth.npz", v=cloth, f=cf, ref=ref)
    r = service.fit(tmp_path, {"post_id": "p1", "measures_hash": "abc", "measures": M}, lambda m, w: (tube(19)[0], f))
    assert {m.name for m in GLTF2().load_binary(r["glb_key"]).meshes} == {"body", "garment"}


def test_a_bad_look_fails_the_fit_with_a_reason(tmp_path):
    ref, f = tube(15)
    cloth, cf = tube(17)
    np.savez(tmp_path / "p1.cloth.npz", v=cloth, f=cf, ref=ref)
    r = service.fit(tmp_path, {"post_id": "p1", "measures_hash": "abc", "measures": M, "look": {"hair": "x"}}, lambda m, w: (tube(19)[0], f))
    assert r["status"] == "failed" and "look" in r["reason"]


def test_the_hash_and_look_carry_the_skin_tone():
    afro = {"hair": "afro", "hair_colour": "black"}
    deep, light = {**afro, "skin_tone": "deep"}, {**afro, "skin_tone": "light"}
    assert fit_hash(M, "female", deep) != fit_hash(M, "female", light) != fit_hash(M, "female", afro)
    assert fit_look(deep) == deep and fit_look(afro) == afro
    with pytest.raises(ValueError):
        fit_look({**afro, "skin_tone": "../x"})
    with pytest.raises(ValueError):
        fit_look({**afro, "skin_tone": 3})


def _fit(tmp_path, look, h="abc"):
    ref, f = tube(15)
    cloth, cf = tube(17)
    np.savez(tmp_path / "p1.cloth.npz", v=cloth, f=cf, ref=ref)
    return service.fit(tmp_path, {"post_id": "p1", "measures_hash": h, "measures": M, "look": look}, lambda m, w: (tube(19)[0], f))


def _skin(r):
    return {m.name: m for m in GLTF2().load_binary(r["glb_key"]).materials}["skin"].pbrMetallicRoughness.baseColorFactor[:3]


def test_a_fit_body_is_in_the_shoppers_skin_tone_from_the_measure_palette(tmp_path, monkeypatch):
    monkeypatch.setattr(head, "wear", lambda v, f, neck, look: None)
    head._body3d()
    from body3d.params import SKIN_TONES

    for tone in ("ebony", "very_light"):
        r = _fit(tmp_path, {"hair": "afro", "hair_colour": "black", "skin_tone": tone}, h=tone)
        assert _skin(r) == pytest.approx(post3d.srgb_to_linear([c / 255.0 for c in SKIN_TONES[tone]]), abs=1e-6)
    assert _skin(_fit(tmp_path, {"hair": "afro", "hair_colour": "black"}, h="none")) == post3d.DEFAULT_SKIN


def test_an_unknown_skin_tone_fails_the_fit_with_a_reason(tmp_path):
    r = _fit(tmp_path, {"hair": "afro", "hair_colour": "black", "skin_tone": "purple"})
    assert r["status"] == "failed" and "skin" in r["reason"]
