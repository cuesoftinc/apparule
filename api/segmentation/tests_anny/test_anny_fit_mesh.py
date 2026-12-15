"""The body .glb fitted to a measurement set: needs torch and anny (requirements-benchmark.txt), so `make benchmark-test`."""

import io
import shutil
import tempfile
from pathlib import Path

import numpy as np
import pytest
import trimesh
from PIL import Image

from anny_fit.mesh import BodyMesher, Look, clean, default_look, tape_girths
from benchmark.synth.anny_body import JOINT_BONES, Body
from body3d.body import build_geometry
from body3d.gltf import read_glb


@pytest.fixture(scope="module")
def mesher() -> BodyMesher:
    return BodyMesher()


def test_a_measurement_set_makes_a_glb_of_the_stated_height_that_is_cached(mesher):
    girths = clean({"bust": 90, "waist": 72, "hip": 98})
    key, data = mesher.glb("women", 168.0, girths)
    scene = trimesh.load(trimesh.util.wrap_as_stream(data), file_type="glb")
    ys = np.concatenate([g.vertices[:, 1] for name, g in scene.geometry.items() if name.startswith("body")])  # the stated height stops at the crown, not at the hair
    assert np.ptp(ys) * 100 == pytest.approx(168.0, abs=0.5)
    assert mesher.glb("women", 168.0, girths, default_look("women")) == (key, data)


def test_a_wider_set_makes_a_wider_body(mesher):
    def girth(waist, hip):
        g = clean({"waist": waist, "hip": hip})
        _, data = mesher.glb("neutral", 178.0, g)
        scene = trimesh.load(trimesh.util.wrap_as_stream(data), file_type="glb")
        v = np.concatenate([m.vertices for m in scene.geometry.values()])
        belt = v[np.abs(v[:, 1] - (v[:, 1].min() + 0.55 * 1.78)) < 0.03]
        return np.ptp(belt[:, 0]) * np.ptp(belt[:, 2])

    assert girth(100, 112) > girth(76, 92)


def test_the_fit_follows_the_customers_sex_and_never_one_body(mesher):
    girths = clean({"bust": 96, "waist": 80, "hip": 98})
    gender = {sex: mesher.fit_shape(sex, 172.0, girths)["gender"] for sex in ("women", "men", "neutral")}
    assert gender["women"] >= 0.9 and gender["men"] <= 0.1  # a clearly female and a clearly male body, not two bodies that meet at 0.5
    assert 0.4 <= gender["neutral"] <= 0.6


def test_a_heavy_build_keeps_its_girths_on_the_exported_body(mesher):
    """N163: a 190 cm man, chest 120, waist 114, hip 115, came out 14 to 24 cm slimmer (weight past 1 clamped by the export, the fit taped a
    mid-height body scaled up, Powell stopped at 30 evaluations). The body the .glb is built from is taped with the fit's own tape."""
    girths = clean({"chest": 120, "waist": 114, "hip": 115})
    params = mesher.params("men", 190.0, girths)
    assert params.weight > 1.0  # a heavy build sits past Anny's weight 1
    geom = build_geometry(params, 190.0)

    def anny(a):  # glTF frame back to Anny's: Z up, front -Y
        return np.stack([a[..., 0], -a[..., 2], a[..., 1]], axis=-1)

    body = Body({}, anny(geom.vertices), {name: anny(geom.bone_heads[bone]) for name, bone in JOINT_BONES.items()})
    got = tape_girths(mesher.builder.bodies, body, geom.height_cm)
    for name, want in girths.items():
        assert got[name] == pytest.approx(want, abs=2.5), f"{name} {got[name]:.1f} cm against {want} cm"


GIRTHS = {"bust": 96, "waist": 80, "hip": 98}


def built(mesher, sex, look):
    """The glb's document, its binary and a reader for one named image (RGBA floats) in it."""
    _, data = mesher.glb(sex, 168.0, clean(GIRTHS), look)
    path = Path(tempfile.mkdtemp(prefix="glb-")) / "body.glb"
    path.write_bytes(data)
    document, binary = read_glb(path)
    shutil.rmtree(path.parent)

    def image(name):
        entry = next((i for i in document["images"] if i.get("name") == name), None)
        if entry is None:
            return None
        view = document["bufferViews"][entry["bufferView"]]
        return np.asarray(Image.open(io.BytesIO(binary[view["byteOffset"] : view["byteOffset"] + view["byteLength"]])).convert("RGBA")).astype(np.float32) / 255.0

    return document, document["nodes"][-1]["extras"]["apparule"]["params"], image


def luma(image, opaque=True):
    rgb, alpha = image[..., :3], image[..., 3]
    keep = (alpha > 0.5) & (rgb.sum(axis=2) > 0.06) if opaque else slice(None)
    return float((rgb[keep] @ np.array([0.2126, 0.7152, 0.0722])).mean())


def test_a_body_with_no_choices_wears_the_baseline_characters_head_and_hair(mesher):
    for sex, character in (("women", "F1"), ("men", "M1"), ("neutral", "F1")):
        document, params, image = built(mesher, sex, default_look(sex))
        assert {"skin", "skin_head", "hair", "eyes"} <= {m["name"] for m in document["materials"]}
        assert (params["character"], params["hair"], params["skin_tone"]) == (character, None, "deep")
        assert image("hair_cards") is not None  # the character's own hair cards


def linear(image):
    rgb = image[..., :3]
    return np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)


def test_the_customers_skin_tone_moves_the_head_and_the_body_together(mesher):
    lumas = {}
    for tone in ("very_light", "medium", "ebony"):
        _, params, image = built(mesher, "women", Look("bob", "black", tone, tone_picked=True))
        assert params["skin_tone"] == tone and params["character"] == "F1"
        head, body = linear(image("skin_head_albedo")), linear(image("skin_albedo"))
        h, w = head.shape[:2]
        neck = np.median(head[int(0.70 * h) : int(0.84 * h), int(0.30 * w) : int(0.70 * w)].reshape(-1, 3), axis=0)  # the head texture's neck strip, where it meets the body
        skin = np.median(body.reshape(-1, 3)[body.reshape(-1, 3).sum(axis=1) > 0.06], axis=0)
        weights = np.array([0.2126, 0.7152, 0.0722])
        assert abs(float(neck @ weights) / float(skin @ weights) - 1.0) < 0.05  # the same value within 5% where head and body meet
        assert np.abs(neck / neck.sum() - skin / skin.sum()).max() < 0.01  # and the same hue
        lumas[tone] = float(neck @ weights)
    assert lumas["very_light"] > lumas["medium"] > lumas["ebony"]


def test_the_customers_hair_colour_recolours_the_character_hair(mesher):
    _, params, image = built(mesher, "women", Look("bob", "blonde", "medium", colour_picked=True))
    assert params["hair"] is None and params["hair_colour"] == "blonde"
    blonde = luma(image("hair_cards"))
    _, _, plain = built(mesher, "women", default_look("women"))
    assert blonde > 2.0 * luma(plain("hair_cards"))  # the cards' strands carry the new colour, not the character's black


def test_the_customers_hair_style_is_grown_on_the_character_head(mesher):
    document, params, image = built(mesher, "women", Look("locs", "burgundy", "medium", hair_picked=True, colour_picked=True))
    assert (params["character"], params["hair"], params["hair_colour"]) == ("F1", "locs", "burgundy")
    assert image("hair_cards") is None and "hair" in {m["name"] for m in document["materials"]}  # the hair system's own style, not the character's cards
    assert image("skin_head_albedo") is not None


def test_a_wrap_or_hijab_stays_over_the_character_head(mesher):
    document, params, image = built(mesher, "women", Look("hijab", "ivory", "medium", hair_picked=True, colour_picked=True))
    assert (params["character"], params["hair"], params["hair_colour"]) == ("F1", "hijab", "ivory")
    assert image("hair_cards") is None
