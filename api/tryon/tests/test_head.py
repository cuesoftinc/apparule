"""The fitted body is the Measure body: the look reaches the fit, names its hash and is handed to body3d, which composes the head, skin and hair.

Here body3d's writer is a recorder (no Anny in CI); tests_anny/test_anny_body.py composes a real Anny body and reads the glb back."""

import json

import numpy as np
import pytest
from pygltflib import GLTF2
from test_post3d import tube

pytest.importorskip("scipy")
from tryon import head, post3d, service  # noqa: E402
from worker.remote import fit_hash, fit_look  # noqa: E402

M = {"height": 170, "bust": 90, "waist": 70, "hips": 96}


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


PH = {"gender": 1.0, "age": 0.5, "muscle": 0.45, "weight": 0.5, "height": 0.55, "proportions": 0.5}


def _store(tmp_path):
    ref, f = tube(15)
    cloth, cf = tube(17)
    np.savez(tmp_path / "p1.cloth.npz", v=cloth, f=cf, ref=ref)
    return f


def _compose(tmp_path, monkeypatch, req, body_for):
    """The fit with body3d's writer replaced by a recorder: what the Measure body would be composed from."""
    seen = {}

    def write_body_glb(path, params, body_v, extra, base=None):
        seen["params"], seen["body_v"], seen["extra"], seen["base"] = params, body_v, extra, base
        path.write_bytes(b"glb")
        return {}

    monkeypatch.setattr(head, "write_body_glb", write_body_glb)
    r = service.fit(tmp_path, {"post_id": "p1", "measures_hash": "abc", "measures": M, **req}, body_for)
    return r, seen


def test_the_try_on_body_is_the_measure_body_of_the_baseline_character(tmp_path, monkeypatch):
    f = _store(tmp_path)
    r, seen = _compose(tmp_path, monkeypatch, {"wearer": "female"}, lambda m, w: (tube(19)[0], f, PH))
    assert r["status"] == "ready" and seen["params"].character == "F1"  # the photo-textured head, not a flat one
    assert seen["params"].height == PH["height"] and seen["params"].gender == PH["gender"]
    r, seen = _compose(tmp_path, monkeypatch, {"wearer": "male", "measures_hash": "man"}, lambda m, w: (tube(19)[0], f, {**PH, "gender": 0.0}))
    assert seen["params"].character == "M1"
    assert seen["base"] is not None and seen["base"].names <= {"tee", "shorts"}  # the base layer the garment leaves bare is decided at the fit


def test_the_look_reaches_the_composed_body(tmp_path, monkeypatch):
    f = _store(tmp_path)
    look = {"hair": "afro", "hair_colour": "black", "skin_tone": "ebony"}
    _, seen = _compose(tmp_path, monkeypatch, {"look": look}, lambda m, w: (tube(19)[0], f, PH))
    p = seen["params"]
    assert (p.hair, p.hair_colour, p.skin_tone) == ("afro", "black", "ebony")
    _, seen = _compose(tmp_path, monkeypatch, {"measures_hash": "bare"}, lambda m, w: (tube(19)[0], f, PH))
    p = seen["params"]
    assert p.hair is None and p.character == "F1"  # no look: the character's own hair and skin


def test_the_default_fitted_body_hands_over_its_phenotype(monkeypatch):
    f = tube(19)[1]
    monkeypatch.setattr(post3d, "fit_phenotype", lambda measures, build, wearer, exclude: (PH, tube(19)[0]))
    fake = type("GC", (), {"build": staticmethod(lambda ph: (tube(19)[0], f)), "arm_mask": staticmethod(lambda: None)})
    monkeypatch.setattr("tryon.gc_body.build", fake.build, raising=False)
    monkeypatch.setattr("tryon.gc_body.arm_mask", fake.arm_mask, raising=False)
    v, faces, ph = service.default_fitted_body(M, "female")
    assert ph == PH  # without it the fit falls back to a flat body with no head


def test_a_body_the_model_did_not_make_stays_plain(tmp_path):
    f = _store(tmp_path)
    r = service.fit(tmp_path, {"post_id": "p1", "measures_hash": "abc", "measures": M}, lambda m, w: (tube(19)[0], f))
    assert {m.name for m in GLTF2().load_binary(r["glb_key"]).meshes} == {"body", "garment"}


def test_the_garment_is_added_to_the_scene_with_its_own_material():
    head._body3d()
    from body3d.gltf import GltfBuilder

    cloth, cf = tube(17)
    g = GltfBuilder()
    nodes = post3d.garment_nodes(cloth, cf, 0.0, "#336699", {"refit": True})(g)
    assert len(nodes) == 1 and g.meshes[0]["name"] == "garment"
    material = g.materials[0]
    assert material["name"] == "garment" and material["doubleSided"] and "baseColorTexture" not in material["pbrMetallicRoughness"]
    assert material["pbrMetallicRoughness"]["baseColorFactor"][:3] == pytest.approx(post3d.srgb_to_linear([0x33 / 255, 0x66 / 255, 0x99 / 255]), abs=1e-6)
    assert json.loads(g.asset_extras["meta"]) == {"refit": True}


def test_a_bad_look_fails_the_fit_with_a_reason(tmp_path):
    f = _store(tmp_path)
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


def test_the_skin_tone_is_one_of_the_measure_palette(tmp_path):
    assert head.read_skin({"skin_tone": "ebony"}) == "ebony" and head.read_skin({"hair": "afro"}) is None
    f = _store(tmp_path)
    look = {"hair": "afro", "hair_colour": "black", "skin_tone": "purple"}
    r = service.fit(tmp_path, {"post_id": "p1", "measures_hash": "abc", "measures": M, "look": look}, lambda m, w: (tube(19)[0], f))
    assert r["status"] == "failed" and "skin" in r["reason"]


def test_fits_made_before_the_face_are_not_reused(monkeypatch):
    """A fit is named by its body and look; a version in the name leaves every flat-bodied fit behind."""
    before = fit_hash(M, "female")
    monkeypatch.setattr("worker.remote.FIT_VERSION", "flat")
    assert fit_hash(M, "female") != before
