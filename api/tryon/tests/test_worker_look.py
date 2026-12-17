"""A render with no photo must be the shopper, not a default person: the look reaches the provider and tints the body picture it is given.

Needs numpy, Pillow and jsonschema (see test_worker_render.py for how the tryon venv gets the last)."""

from __future__ import annotations

import asyncio
import importlib.util
import io
import json
import os
import sys

import pytest

if importlib.util.find_spec("jsonschema") is None and os.environ.get("WORKER_SITE"):
    sys.path.append(os.environ["WORKER_SITE"])
pytest.importorskip("jsonschema")
np = pytest.importorskip("numpy")
Image = pytest.importorskip("PIL.Image")
pytest.importorskip("scipy")
pytest.importorskip("pygltflib")

from test_post3d import tube  # noqa: E402
from test_worker_render import Rig, Spy  # noqa: E402

from tryon import render  # noqa: E402
from worker.render_handler import NO_LOOK, look_hints  # noqa: E402

BACKGROUND = np.array([236, 236, 238])


def body_pixels(png: bytes):
    im = np.asarray(Image.open(io.BytesIO(png)).convert("RGB"), float)
    return im, np.abs(im - BACKGROUND).max(2) > 14


def portrait(**kw) -> bytes:
    v, f = tube(15, rows=60, h=170)
    return render.body_portrait(v, f, (192, 288), **kw)


def rgb(hex_colour: str) -> np.ndarray:
    return np.array([int(hex_colour[i : i + 2], 16) for i in (1, 3, 5)], float)


def test_the_body_picture_is_drawn_in_the_shoppers_skin_tone():
    means = {}
    for tone, hex_colour in render.SKIN_HEX.items():
        im, body = body_pixels(portrait(skin_hex=hex_colour))
        mean, target = im[body].mean(0), rgb(hex_colour)
        assert (mean / target).min() > 0.6 and (mean / target).max() < 1.05, tone  # the tone, shaded
        assert abs(mean[0] / mean[2] - target[0] / target[2]) / (target[0] / target[2]) < 0.12, tone  # and its hue
        means[tone] = mean.mean()
    ordered = list(render.SKIN_HEX)
    assert all(means[a] > means[b] for a, b in zip(ordered, ordered[1:], strict=False))  # very light down to ebony
    neutral, body = body_pixels(portrait())
    assert abs(neutral[body].mean(0) - np.array([196, 160, 136]) * 0.8).max() < 30  # no tone given: the old studio tone


def test_the_hair_colour_is_marked_on_the_head_and_a_bald_head_has_none():
    skin = render.SKIN_HEX["medium"]
    top, mid = (96, 288 * 0.06), (96, 288 * 0.25)
    dark = np.asarray(Image.open(io.BytesIO(portrait(skin_hex=skin, hair_hex=render.HAIR_HEX["black"], hair_style="bob"))).convert("RGB"), int)
    blonde = np.asarray(Image.open(io.BytesIO(portrait(skin_hex=skin, hair_hex=render.HAIR_HEX["blonde"], hair_style="bob"))).convert("RGB"), int)
    bald = np.asarray(Image.open(io.BytesIO(portrait(skin_hex=skin, hair_hex=render.HAIR_HEX["black"], hair_style="bald"))).convert("RGB"), int)
    at = lambda im, p: im[int(p[1]), int(p[0])]  # noqa: E731
    assert at(dark, top).max() < 40 and at(blonde, top)[0] > 150 and at(blonde, top)[0] > at(blonde, top)[2]
    assert at(bald, top)[0] > 90 and abs(at(bald, top) - at(dark, mid)).max() < 40  # skin up there; and the body below the cap is skin in every picture
    assert at(dark, mid)[0] > 90


def test_a_wrap_is_drawn_in_its_fabric_colour_and_wider_than_hair():
    im = np.asarray(Image.open(io.BytesIO(portrait(skin_hex=render.SKIN_HEX["deep"], hair_hex=render.WRAP_HEX["ivory"], hair_style="hijab"))).convert("RGB"), int)
    assert im[int(288 * 0.06), 96].min() > 150


def test_the_look_reaches_the_provider_in_the_stand_in_prompt(tmp_path):
    provider = render.FakeProvider()
    rig = Rig(tmp_path, provider)
    message = rig.request("tryon.render_requested.body")
    look = message["data"]["look"]
    rig.deliver(message)
    assert [r[2]["status"] for r in rig.results()] == ["ready"]
    [prompt] = provider.stand_ins
    assert "real deep-skinned woman with black bob hair" in prompt  # the photographed person is the shopper's own look
    assert provider.hints == [None] and provider.prompts == [None]  # and is then dressed as a photo is
    assert rig.body_calls[0]["look"] == look  # the body it stands as is drawn from it


def test_a_photo_try_on_sends_no_hints(tmp_path):
    provider = render.FakeProvider()
    rig = Rig(tmp_path, provider)
    rig.deliver(rig.request())
    assert provider.hints == [None] and provider.prompts == [None]


def test_the_prompt_names_the_skin_tone_the_gender_and_the_hair():
    prompt = render.PromptProvider.prompt
    assert (
        prompt({"sex": "man", "skin_tone": "ebony", "hair": "low_cut", "hair_colour": "black"})
        == "an ebony-skinned man with black low cut hair, keep this person's skin tone, gender and build"
    )
    assert "very light-skinned woman" in prompt({"sex": "woman", "skin_tone": "very_light", "hair": "afro", "hair_colour": "grey"})
    assert "wearing an ivory hijab" in prompt({"sex": "woman", "skin_tone": "light", "hair": "hijab", "hair_colour": "ivory"})
    assert "wearing a black head wrap" in prompt({"sex": "woman", "skin_tone": "light", "hair": "head_wrap", "hair_colour": "black"})
    assert "shaved head" in prompt({"sex": "man", "skin_tone": "deep", "hair": "bald", "hair_colour": "black"})
    assert prompt(None) is None and prompt({}) is None


def test_a_prompt_provider_is_given_the_text_and_fashn_ignores_it():
    seen = {}

    class Editor(render.PromptProvider):
        def generate(self, person, garment, category, prompt):
            seen.update(prompt=prompt, category=category)
            return b"JPEG"

    hints = {"sex": "woman", "skin_tone": "deep", "hair": "bob", "hair_colour": "black"}
    assert Editor().render(b"p", b"g", "tops", hints) == b"JPEG" and "deep-skinned woman" in seen["prompt"] and seen["category"] == "tops"
    bodies = []

    def http(method, path, body=None):
        bodies.append(body)
        return {"id": "a"} if method == "POST" else {"status": "completed", "output": ["https://x/y.png"]}

    buf = io.BytesIO()
    Image.new("RGB", (8, 8)).save(buf, format="JPEG")
    render.FashnProvider("k", http=http, fetch=lambda u: b"PIC", sleep=lambda s: None).render(buf.getvalue(), buf.getvalue(), "auto", hints)
    posted = json.dumps(bodies[0]).lower()
    assert "deep" not in posted and "woman" not in posted and "prompt" not in posted


def test_the_hints_of_a_look():
    assert look_hints({"look": {"sex": "male", "skin_tone": "light", "hair": "fade", "hair_colour": "brown"}}) == {
        "sex": "man",
        "skin_tone": "light",
        "hair": "fade",
        "hair_colour": "brown",
    }
    assert look_hints({"look": None}) is None and look_hints({}) is None


@pytest.mark.parametrize(
    "change",
    [
        {"look": None},
        {"look": {"sex": "female", "hair": "bob", "hair_colour": "black", "skin_tone": "mauve"}},
        {"look": {"sex": "other", "hair": "bob", "hair_colour": "black", "skin_tone": "deep"}},
    ],
)
def test_a_body_job_without_a_usable_look_is_refused_and_never_rendered(tmp_path, change):
    provider = Spy()
    rig = Rig(tmp_path, provider)
    message = rig.request("tryon.render_requested.body")
    data = {**message["data"], **change}
    asyncio.run(rig.handler.handle(data, message["request_id"]))  # the schema would dead-letter some of these first; the handler holds on its own
    [(_, request_id, result)] = rig.results()
    assert result["status"] == "failed" and result["reason"] == NO_LOOK and result["image_key"] is None and request_id == message["request_id"]
    assert provider.calls == [] and rig.body_calls == []
    assert not [k for k in rig.store.objects if "/media/tryon-render/" in k]


def test_the_schema_itself_dead_letters_a_body_job_without_a_look(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request("tryon.render_requested.body")
    message["data"]["look"] = None
    rig.deliver(message)
    assert [r["error_type"] for r in rig.dead_letters()] == ["InvalidMessage"] and rig.provider.calls == []
