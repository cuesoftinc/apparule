"""render_requested -> render_result with the fake provider, every published message validated against the contract schemas.

Needs numpy and Pillow (the tryon venv) and jsonschema: when the venv has none, WORKER_SITE (a site-packages dir with jsonschema, as `make test-worker` sets)
is searched after the venv's own packages."""

from __future__ import annotations

import asyncio
import importlib.util
import io
import json
import logging
import os
import sys
import time
import urllib.error
from pathlib import Path

import pytest

if importlib.util.find_spec("jsonschema") is None and os.environ.get("WORKER_SITE"):
    sys.path.append(os.environ["WORKER_SITE"])
pytest.importorskip("jsonschema")
pytest.importorskip("numpy")
Image = pytest.importorskip("PIL.Image")

from tryon import render  # noqa: E402
from worker.config import Config, ConfigError  # noqa: E402
from worker.contract import Contract  # noqa: E402
from worker.dispatcher import Dispatcher  # noqa: E402
from worker.envelope import EnvelopeProducer  # noqa: E402
from worker.render_handler import CUT_OUT, GENERIC, MISSING, NETWORK, OUT_OF_CREDITS_LOG, TOO_LONG, RenderHandler, make_provider  # noqa: E402
from worker.results import looks_transient  # noqa: E402
from worker.testing import MemoryStore, RecordingSender  # noqa: E402
from worker.topics import RENDER_REQUESTED, RENDER_RESULT, TOPIC_REQUESTS, TOPIC_RESULTS  # noqa: E402

CONTRACT_DIR = Path(__file__).resolve().parents[2] / "common" / "contract"
PREFIX = "apparule/local"
DLQ = "apparule.tryon.dead_letter"
SECRET = "sk-fashn-9f3a /home/svc/key.json"


def example(name: str) -> dict:
    return json.loads((CONTRACT_DIR / "examples" / f"{name}.json").read_text(encoding="utf-8"))


def jpeg(colour=(120, 120, 120), size=(64, 96)) -> bytes:
    b = io.BytesIO()
    Image.new("RGB", size, colour).save(b, format="JPEG")
    return b.getvalue()


class Spy:
    """A provider that records what it was given and answers from a script: "ok", a RenderError message, or an exception."""

    name, cost_usd = "spy", 0.0

    def __init__(self, *script):
        self.script = list(script) or ["ok"]
        self.calls: list[tuple[bytes, bytes, str]] = []
        self.delay = 0.0
        self.categories: list[str] = []
        self.options: list[dict | None] = []
        self.stand_ins: list[tuple[bytes, str]] = []
        self.stand_in_script: list = ["ok"]

    def render(self, person, garment, category="auto", hints=None, options=None):
        self.categories.append(category)
        self.options.append(options)
        step = self.script[min(len(self.calls), len(self.script) - 1)]
        self.calls.append((person, garment, category))
        time.sleep(self.delay)
        if isinstance(step, Exception):
            raise step
        if step != "ok":
            raise render.RenderError(step)
        return jpeg((10, 200, 10))

    def stand_in(self, body, prompt):
        step = self.stand_in_script[min(len(self.stand_ins), len(self.stand_in_script) - 1)]
        self.stand_ins.append((body, prompt))
        if isinstance(step, Exception):
            raise step
        if step != "ok":
            raise render.RenderError(step)
        return STAND_IN


STAND_IN = jpeg((180, 140, 120), (66, 99))


class Rig:
    def __init__(self, tmp_path: Path, provider, **kw):
        self.contract = Contract(CONTRACT_DIR)
        self.store, self.sender, self.provider = MemoryStore(), RecordingSender(), provider
        self.local = tmp_path / "store"
        self.local.mkdir(parents=True, exist_ok=True)
        self.body_calls: list[dict] = []
        producer = EnvelopeProducer(self.sender, self.contract, self.store, PREFIX, DLQ)
        opts = dict(render_timeout=30, transient_wait=0, cancel_grace=1, person_body=self._body, cut_out=lambda picture: png_with_alpha()) | kw
        self.handler = RenderHandler(self.store, producer, provider, self.local, PREFIX, **opts)
        self.dispatcher = Dispatcher({RENDER_REQUESTED: self.handler}, self.contract, self.store, producer, PREFIX, attempts=3, backoff=0)

    def _body(self, job):
        self.body_calls.append(job)
        return jpeg((90, 90, 90))

    def request(self, name="tryon.render_requested") -> dict:
        message = example(name)
        data = message["data"]
        if data["garment_image_key"]:
            self.store.objects[data["garment_image_key"]] = jpeg((200, 40, 40))
        if data["person"]["kind"] == "photo":
            self.store.objects[data["person"]["key"]] = jpeg((60, 60, 200), (96, 128))
        return message

    def deliver(self, message, topic=TOPIC_REQUESTS):
        asyncio.run(self.dispatcher.handle(topic, message))

    def results(self):
        out = []
        for key, message in self.sender.on(TOPIC_RESULTS):
            self.contract.validate_envelope(message)
            assert message["type"] == RENDER_RESULT and "data_ref" in message
            data = json.loads(self.store.objects[message["data_ref"]["key"]])
            self.contract.validate_data(RENDER_RESULT, data)
            out.append((key, message.get("request_id"), data))
        return out

    def dead_letters(self):
        return [v for _, v in self.sender.on(DLQ)]

    def everything_sent(self) -> str:
        return json.dumps([m for _, _, m in self.sender.sent]) + "".join(v.decode(errors="replace") for k, v in self.store.objects.items() if "/compute/" in k)


def test_a_photo_try_on_becomes_a_ready_result_with_the_picture_in_the_store(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request()
    data = message["data"]
    rig.deliver(message)
    [(key, request_id, result)] = rig.results()
    image_key = f"{PREFIX}/media/tryon-render/{data['account_id']}/{data['job_id']}.jpg"
    assert (key, request_id) == (data["job_id"], message["request_id"])
    assert result == {"job_id": data["job_id"], "post_id": data["post_id"], "account_id": data["account_id"], "status": "ready", "image_key": image_key, "reason": None}
    assert rig.store.objects[image_key][:3] == b"\xff\xd8\xff" and rig.store.types[image_key] == "image/jpeg"
    [(person, garment, category)] = rig.provider.calls
    assert person == rig.store.objects[data["person"]["key"]] and category == "auto" and garment != rig.store.objects[data["garment_image_key"]]  # recoloured
    assert not any(p.is_file() for p in rig.local.rglob("*"))  # nothing of the shopper on disk


def test_the_garment_is_the_post_photo_recoloured_for_a_colour_switch(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request()
    rig.deliver(message)
    raw = rig.store.objects[message["data"]["garment_image_key"]]
    assert rig.provider.calls[0][1] == render.garment_picture(Image.open(io.BytesIO(raw)), None, "#8E9AB5")
    plain = rig.request()
    plain["data"].update(job_id="99999999-9999-4999-8999-999999999999", colour_hex=None)
    rig.deliver(plain)
    assert rig.provider.calls[1][1] == render.garment_picture(Image.open(io.BytesIO(raw)), None, None)


def test_the_one_wearer_picture_beside_the_glb_in_the_store_wins_over_the_group_photo(tmp_path):
    # A group photo's garment keeps the one wearer cut out of it beside its glb (worker/isolate.py); the provider must get that, never the group:
    # five bridesmaids sent as they were came back as a bodysuit under an open robe with skin blotches. The render worker's own disk is not where it is.
    rig = Rig(tmp_path, Spy())
    message = rig.request()
    message["data"]["colour_hex"] = None
    alone = jpeg((10, 10, 250))
    glb = message["data"]["garment_glb_key"]
    rig.store.objects[glb.removesuffix(".glb") + ".garment.jpg"] = alone
    (rig.local / "garment.garment.jpg").write_bytes(jpeg((250, 10, 10)))  # a file on the worker's disk is not the garment's
    rig.deliver(message)
    assert rig.provider.calls[0][1] == render.garment_picture(Image.open(io.BytesIO(alone)), Image.open(io.BytesIO(alone)), None)
    assert [r[2]["status"] for r in rig.results()] == ["ready"]


def test_a_couples_cloth_is_the_one_cut_out_for_the_shoppers_own_body(tmp_path):
    # Staging a602b93e, a kente cloth for two: the one picture beside the glb was the man's open cloth, and a woman's try-on was given it. Each sex's own
    # cut-out sits beside the glb, and the render takes the shopper's.
    mans, womans = jpeg((10, 10, 250)), jpeg((250, 10, 10))
    for shopper, expected in (("female", womans), ("male", mans), ("unisex", mans)):
        rig = Rig(tmp_path / shopper, Spy())
        message = rig.request()
        message["data"].update(colour_hex=None, wearer=shopper)
        stem = message["data"]["garment_glb_key"].removesuffix(".glb")
        rig.store.objects[stem + ".garment.jpg"] = mans  # the one the reading drives the 3D garment with
        rig.store.objects[stem + ".garment.female.jpg"] = womans
        rig.deliver(message)
        assert rig.provider.calls[0][1] == render.garment_picture(Image.open(io.BytesIO(expected)), Image.open(io.BytesIO(expected)), None), shopper
        assert [r[2]["status"] for r in rig.results()] == ["ready"]


def _reading(**changes) -> bytes:
    return json.dumps({"design": {"pieces": []}, "wearer": "female", "base_colour": "#d2b887", "summary": "A woven set", "sells": "outfit", **changes}).encode()


def test_the_provider_is_told_what_kind_of_garment_it_draws_and_a_set_is_drawn_piece_by_piece(tmp_path):
    # Staging 3418d664 (a top and a long skirt came back as one long robe) and Kemi's mermaid gown (flared trousers under a bodice): left to "auto" the
    # provider guessed. A set is a top then a bottom, each on the picture the last made; a gown is one piece.
    set_of_two = {"pieces": [{"role": "bottom", "settings": {}}, {"role": "top", "settings": {}}]}
    for reading, expected in (
        (_reading(design=set_of_two), ["tops", "bottoms"]),
        (_reading(summary="An ivory mermaid gown with a lace bodice"), ["one-pieces"]),
        # Staging a602b93e: a kente cloth over a wrapped skirt came back as a cloth over grey shorts when drawn as a top then a bottom.
        (_reading(design=set_of_two, summary="A traditional West African two-piece set consisting of a wrapped skirt and a shoulder-draped cloth."), ["one-pieces"]),
        # Staging a602b93e, a couple: the main wearer's reading came back as "a long sleeveless open-front top" (sells top), and the woman got a vest over her own
        # grey shorts. A post with a picture of the other sex is a couple's outfit, whatever the one reading says.
        (_reading(sells="top", summary="A long sleeveless open-front top", wearer_pictures=["female"]), ["one-pieces"]),
        (_reading(sells="outfit", summary="A cream suit of a blazer and wide trousers", wearer_pictures=["male"]), ["one-pieces"]),
        # ...but a head-tie or a short sash beside a blouse and skirt leaves a set a top then a bottom (3418d664 and the gele-and-ipele aso-oke sets).
        (
            _reading(design=set_of_two, summary="A two-piece set consisting of a short-sleeved blouse and a long pencil skirt made from Sanyan and etu aso-oke fabric."),
            ["tops", "bottoms"],
        ),
        (_reading(design=set_of_two, summary="An aso-oke set of a blouse and wrapper skirt with a gele head wrap and an ipele draped over the shoulder"), ["tops", "bottoms"]),
        (_reading(sells="top"), ["tops"]),
        (_reading(sells="bottom"), ["bottoms"]),
        (_reading(summary="A cream suit of a blazer and wide trousers"), ["tops", "bottoms"]),
        (b"not json", ["auto"]),
    ):
        rig = Rig(tmp_path / str(expected) / reading[:12].decode(errors="ignore"), Spy())
        message = rig.request()
        message["data"]["colour_hex"] = None
        rig.store.objects[message["data"]["garment_glb_key"].removesuffix(".glb") + ".design.json"] = reading
        rig.deliver(message)
        assert [c[2] for c in rig.provider.calls] == expected, reading
        assert [r[2]["status"] for r in rig.results()] == ["ready"]
        # a cloth over the torso takes the shopper's own clothes off first; a gown and the other kinds are drawn as before (staging Kemi lost her flare)
        clears = "shoulder-draped" in str(reading) or "wearer_pictures" in str(reading)
        assert rig.provider.options == [{"segmentation_free": False} if clears else None] * len(expected)
        if len(expected) == 2:
            assert rig.provider.calls[1][0] != rig.provider.calls[0][0]  # the second piece is drawn on what the first made, not on the shopper's own picture


def test_a_garment_with_no_reading_beside_it_is_drawn_with_auto_as_before(tmp_path):
    rig = Rig(tmp_path, Spy())
    rig.deliver(rig.request())
    assert [c[2] for c in rig.provider.calls] == ["auto"]


def test_a_garment_of_one_wearer_sends_the_post_photo_unchanged(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request()
    message["data"]["colour_hex"] = None
    (rig.local / "garment.garment.jpg").write_bytes(jpeg((250, 10, 10)))
    rig.deliver(message)
    raw = rig.store.objects[message["data"]["garment_image_key"]]
    assert rig.provider.calls[0][1] == render.garment_picture(Image.open(io.BytesIO(raw)), None, None)


def test_a_body_render_dresses_a_photographed_stand_in_of_the_body_never_the_drawn_body(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request("tryon.render_requested.body")
    rig.deliver(message)
    assert [r[2]["status"] for r in rig.results()] == ["ready"]
    assert [j["measures"] for j in rig.body_calls] == [message["data"]["measures"]]
    [(body, prompt)] = rig.provider.stand_ins
    assert body == jpeg((90, 90, 90)) and "real deep-skinned woman with black bob hair" in prompt
    assert rig.provider.calls[0][0] == STAND_IN  # the try-on is drawn on the photographed person, not on the drawn body
    assert ("get", message["data"]["person"]["key"]) not in rig.store.calls
    key = RenderHandler.stand_in_key(message["data"], PREFIX)
    assert key.startswith(f"{PREFIX}/media/tryon-render/{message['data']['account_id']}/standin-") and rig.store.objects[key] == STAND_IN


def test_a_stand_in_is_photographed_once_per_body_and_look(tmp_path):
    rig = Rig(tmp_path, Spy())
    first = rig.request("tryon.render_requested.body")
    rig.deliver(first)
    again = json.loads(json.dumps(first))
    again["id"], again["data"]["job_id"] = "00000000-0000-4000-8000-0000000a0299", "9b9cadeb-f014-4293-a4b5-c6d7e8f90199"
    again["data"]["post_id"] = "1d1e2f3a-4b5c-4d6e-8f70-81a2b3c4d5e6"
    rig.deliver(again)
    assert [r[2]["status"] for r in rig.results()] == ["ready", "ready"]
    assert len(rig.provider.stand_ins) == 1 and len(rig.body_calls) == 1 and [c[0] for c in rig.provider.calls] == [STAND_IN, STAND_IN]
    other = json.loads(json.dumps(again))
    other["id"], other["data"]["job_id"] = "00000000-0000-4000-8000-0000000a0298", "ab9cadeb-f014-4293-a4b5-c6d7e8f90198"
    other["data"]["look"]["hair"] = "crop"
    rig.deliver(other)
    assert len(rig.provider.stand_ins) == 2  # a changed look is another person


def test_a_stand_in_the_provider_cannot_make_fails_the_render_without_a_try_on(tmp_path):
    spy = Spy()
    spy.stand_in_script = ["provider could not render this look"]
    rig = Rig(tmp_path, spy)
    rig.deliver(rig.request("tryon.render_requested.body"))
    [(_, _, result)] = rig.results()
    assert result["status"] == "failed" and result["reason"] == "provider could not render this look" and not spy.calls
    assert not [k for k in rig.store.objects if "/media/tryon-render/" in k]


def test_a_provider_that_cannot_render_answers_failed_with_its_message_and_no_picture(tmp_path):
    rig = Rig(tmp_path, render.FakeProvider(fail="provider could not render this look"))
    rig.deliver(rig.request())
    [(_, _, result)] = rig.results()
    assert result["status"] == "failed" and result["reason"] == "provider could not render this look" and result["image_key"] is None
    assert not [k for k in rig.store.objects if "/media/tryon-render/" in k]


def test_an_unexpected_exception_is_answered_with_a_fixed_sentence_and_never_leaked(tmp_path, caplog):
    rig = Rig(tmp_path, Spy(RuntimeError(f"bad {SECRET}")))
    with caplog.at_level(logging.DEBUG):
        rig.deliver(rig.request())
    [(_, _, result)] = rig.results()
    assert result["reason"] == GENERIC and "sk-fashn" not in rig.everything_sent() and "sk-fashn" not in caplog.text
    assert [r.error for r in caplog.records if r.getMessage() == "render step raised"] == ["RuntimeError"]


def test_the_provider_key_never_reaches_a_result_or_a_log(tmp_path, caplog):
    def http(method, path, body=None):
        raise urllib.error.URLError(f"https://api.fashn.ai/v1{path} Bearer sk-fashn-9f3a refused")

    rig = Rig(tmp_path, render.FashnProvider("sk-fashn-9f3a", http=http, sleep=lambda s: None))
    with caplog.at_level(logging.DEBUG):
        rig.deliver(rig.request())
    [(_, _, result)] = rig.results()
    assert result["reason"] == NETWORK and len(rig.sender.on(TOPIC_RESULTS)) == 1
    assert "sk-fashn" not in rig.everything_sent() and "sk-fashn" not in caplog.text and "sk-fashn" not in json.dumps([r.__dict__ for r in caplog.records], default=str)


def test_a_look_the_provider_refuses_is_not_retried(tmp_path):
    rig = Rig(tmp_path, Spy("provider could not render this look"))
    rig.deliver(rig.request())
    assert len(rig.provider.calls) == 1


def test_a_flaky_store_never_pays_the_provider_twice(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request()
    rig.store.failures = {"put": 1}
    rig.deliver(message)
    assert [r[2]["status"] for r in rig.results()] == ["ready"] and len(rig.provider.calls) == 1 and rig.dead_letters() == []


def test_a_store_that_keeps_failing_is_dead_lettered_and_the_job_answered_failed(tmp_path, caplog):
    rig = Rig(tmp_path, Spy())
    rig.store.error = ConnectionError(f"boom {SECRET}")
    rig.store.down_for = "/media/tryon-render/"
    message = rig.request()
    with caplog.at_level(logging.DEBUG):
        rig.deliver(message)
    [record] = rig.dead_letters()
    assert record["original"] == message and record["error_type"] == "ConnectionError" and record["attempts"] == 3
    [(_, request_id, result)] = rig.results()
    assert result["status"] == "failed" and "try again later" in result["reason"] and request_id == message["request_id"]
    assert "sk-fashn" not in rig.everything_sent() and "sk-fashn" not in caplog.text


def test_keys_outside_the_environment_or_missing_are_failed_without_a_provider_call(tmp_path):
    rig = Rig(tmp_path, Spy())
    outside = rig.request()
    outside["data"]["person"]["key"] = "apparule/stg/captures/x/front.jpg"
    rig.deliver(outside)
    garment = rig.request()
    garment["data"].update(job_id="99999999-9999-4999-8999-999999999991", garment_image_key="apparule/stg/media/p/0.jpg")
    rig.deliver(garment)
    missing = rig.request()
    missing["data"]["job_id"] = "99999999-9999-4999-8999-999999999992"
    del rig.store.objects[missing["data"]["person"]["key"]]
    rig.deliver(missing)
    reasons = [r[2]["reason"] for r in rig.results()]
    assert reasons == ["The picture is outside this environment.", "The pictures are outside this environment.", MISSING] and rig.provider.calls == []


def test_a_render_past_its_limit_is_answered_failed(tmp_path):
    provider = Spy()
    provider.delay = 1.5
    rig = Rig(tmp_path, provider, render_timeout=0.3, cancel_grace=0.1)
    rig.deliver(rig.request())
    assert rig.results()[0][2]["reason"] == TOO_LONG and rig.dead_letters() == []


def test_the_provider_comes_from_the_environment_and_the_key_stays_out_of_the_config_text():
    base = {"KAFKA_BROKERS": "k:9092", "STORAGE_BUCKET": "b", "STORAGE_PREFIX": "p"}
    assert isinstance(make_provider(Config.from_env({**base, "TRYON_RENDER_PROVIDER": "fake"})), render.FakeProvider)
    with pytest.raises(ConfigError, match="FASHN_API_KEY"):
        make_provider(Config.from_env(base))
    config = Config.from_env({**base, "FASHN_API_KEY": "sk-fashn-9f3a", "KAFKA_PASSWORD": "pw-777", "STORAGE_SECRET_KEY": "sec-888"})
    assert isinstance(make_provider(config), render.FashnProvider)
    assert not any(s in repr(config) for s in ("sk-fashn", "pw-777", "sec-888")) and config.max_data_bytes == 1 << 20
    with pytest.raises(ConfigError, match="TRYON_RENDER_PROVIDER"):
        Config.from_env({**base, "TRYON_RENDER_PROVIDER": "openai"})
    assert Config.from_env({**base, "TRYON_MAX_DATA_BYTES": "4096"}).max_data_bytes == 4096


# -- purpose portrait: the shopper's own photo in the stock fitted base clothing

STOCK = Path(__file__).resolve().parents[1] / "assets" / "base-clothing"


def stock_garment(wearer: str) -> bytes:
    return render.garment_picture(Image.open(STOCK / f"{wearer}.jpg"), None, None)


def test_a_portrait_puts_the_stock_clothing_on_the_customers_photo_and_stores_it_under_the_accounts_prefix(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request("tryon.render_requested.portrait")
    data = message["data"]
    rig.deliver(message)
    [(key, request_id, result)] = rig.results()
    image_key = f"{PREFIX}/media/tryon-render/{data['account_id']}/{data['job_id']}.png"
    assert (key, request_id) == (data["job_id"], message["request_id"])
    assert result == {"job_id": data["job_id"], "post_id": None, "account_id": data["account_id"], "status": "ready", "image_key": image_key, "reason": None}
    assert rig.store.objects[image_key][:4] == b"\x89PNG" and rig.store.types[image_key] == "image/png"
    [(person, garment, category)] = rig.provider.calls
    assert person == rig.store.objects[data["person"]["key"]] and garment == stock_garment("male") and category == "one-pieces"
    assert rig.provider.options == [{"segmentation_free": False}]
    assert rig.body_calls == [] and not any(p.is_file() for p in rig.local.rglob("*"))


def png_with_alpha() -> bytes:
    b = io.BytesIO()
    Image.new("RGBA", (64, 96), (10, 200, 10, 255)).save(b, format="PNG")
    return b.getvalue()


def test_a_portrait_cut_out_of_its_backdrop_is_stored_as_a_png_under_the_same_stem(tmp_path):
    rig = Rig(tmp_path, Spy(), cut_out=lambda picture: png_with_alpha())
    message = rig.request("tryon.render_requested.portrait")
    data = message["data"]
    rig.deliver(message)
    [(_, _, result)] = rig.results()
    image_key = f"{PREFIX}/media/tryon-render/{data['account_id']}/{data['job_id']}.png"
    assert result["status"] == "ready" and result["image_key"] == image_key
    assert rig.store.objects[image_key][:4] == b"\x89PNG" and rig.store.types[image_key] == "image/png"
    rig.deliver(message)  # sent again: the stored PNG answers it, the provider is not paid twice
    assert len(rig.provider.calls) == 1 and rig.results()[-1][2]["image_key"] == image_key


def test_a_portrait_cut_out_that_fails_once_is_tried_again_on_the_same_picture(tmp_path):
    seen = []

    def flaky(picture):
        seen.append(picture)
        return None if len(seen) == 1 else png_with_alpha()

    rig = Rig(tmp_path, Spy(), cut_out=flaky)
    rig.deliver(rig.request("tryon.render_requested.portrait"))
    [(_, _, result)] = rig.results()
    assert result["status"] == "ready" and result["image_key"].endswith(".png")
    assert len(seen) == 2 and seen[0] == seen[1] and len(rig.provider.calls) == 1  # the cut-out is retried, the paid render is not


def test_a_portrait_that_cannot_be_cut_out_fails_for_a_retry_and_never_stores_the_opaque_picture(tmp_path, caplog):
    tries = []
    rig = Rig(tmp_path, Spy(), cut_out=lambda picture: tries.append(picture))
    message = rig.request("tryon.render_requested.portrait")
    data = message["data"]
    with caplog.at_level(logging.WARNING, logger="tryon.worker"):
        rig.deliver(message)
    [(_, _, result)] = rig.results()
    assert result == {"job_id": data["job_id"], "post_id": None, "account_id": data["account_id"], "status": "failed", "image_key": None, "reason": CUT_OUT}
    assert not looks_transient(CUT_OUT) and len(tries) == 2 and len(rig.provider.calls) == 1
    stem = f"{PREFIX}/media/tryon-render/{data['account_id']}/{data['job_id']}"
    assert f"{stem}.png" not in rig.store.objects and f"{stem}.jpg" not in rig.store.objects
    [error] = [r for r in caplog.records if r.levelno == logging.ERROR]
    assert error.job_id == data["job_id"]
    rig.deliver(message)  # sent again: answered failed from memory, the provider is not paid again
    assert rig.results()[-1][2]["status"] == "failed" and len(rig.provider.calls) == 1


def test_a_cut_out_that_is_not_a_png_is_not_taken_for_one(tmp_path):
    rig = Rig(tmp_path, Spy(), cut_out=lambda picture: picture)
    rig.deliver(rig.request("tryon.render_requested.portrait"))
    assert rig.results()[0][2]["status"] == "failed"


def test_a_try_on_picture_is_never_cut_out(tmp_path):
    rig = Rig(tmp_path, Spy(), cut_out=lambda picture: png_with_alpha())
    rig.deliver(rig.request())
    assert rig.results()[0][2]["image_key"].endswith(".jpg")


def test_a_female_portrait_asks_the_provider_for_a_one_piece(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request("tryon.render_requested.portrait")
    message["data"]["wearer"] = "female"
    rig.deliver(message)
    assert rig.provider.categories == ["one-pieces"] and rig.provider.calls[0][1] == stock_garment("female")
    try_on = rig.request()
    try_on["data"]["job_id"] = "99999999-9999-4999-8999-999999999999"
    rig.deliver(try_on)
    assert rig.provider.categories == ["one-pieces", "auto"]


def test_a_mans_portrait_is_dressed_in_the_mens_set_and_never_the_womens(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request("tryon.render_requested.portrait")
    message["data"]["wearer"] = "male"
    rig.deliver(message)
    [(_, garment, category)] = rig.provider.calls
    assert garment == stock_garment("male") and garment != stock_garment("female")
    assert category == "one-pieces" and rig.provider.options == [{"segmentation_free": False}]  # his own trousers come off first


def test_a_portrait_for_a_wearer_with_no_base_clothing_is_refused_without_paying_the_provider(tmp_path):
    from worker import render_handler

    rig = Rig(tmp_path, Spy())
    message = rig.request("tryon.render_requested.portrait")
    message["data"]["wearer"] = "neutral"
    asyncio.run(rig.handler.handle(message["data"], message["request_id"]))  # past the schema, which already forbids it
    assert rig.provider.calls == [] and rig.results()[-1][2]["status"] == "failed"
    schema = json.loads((CONTRACT_DIR / "tryon.render_requested.schema.json").read_text(encoding="utf-8"))
    assert set(render_handler.PORTRAIT_WEARERS) == set(schema["properties"]["wearer"]["enum"])  # every wearer the API may send is handled


def test_a_unisex_portrait_is_the_customers_own_photo_cut_out_with_no_set_swapped_in(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request("tryon.render_requested.portrait")
    message["data"]["wearer"] = "unisex"
    data = message["data"]
    rig.deliver(message)
    [(_, _, result)] = rig.results()
    image_key = f"{PREFIX}/media/tryon-render/{data['account_id']}/{data['job_id']}.png"
    assert result["status"] == "ready" and result["image_key"] == image_key
    assert rig.provider.calls == []  # neither the women's nor the men's set, and no paid render
    assert rig.store.objects[image_key] == png_with_alpha()


def test_fashn_is_asked_for_each_wearers_own_set_with_its_settings(tmp_path):
    sent = []

    def http(method, path, body=None):
        if method == "POST":
            sent.append(body["inputs"])
            return {"id": "j"}
        return {"status": "completed", "output": ["https://cdn.example/x.png"]}

    for i, wearer in enumerate(("male", "female")):
        rig = Rig(tmp_path / wearer, render.FashnProvider("k", http=http, fetch=lambda u: jpeg((10, 200, 10)), sleep=lambda s: None))
        message = rig.request("tryon.render_requested.portrait")
        message["data"]["wearer"] = wearer
        rig.deliver(message)
        assert rig.results()[-1][2]["status"] == "ready"
        inputs = sent[i]
        assert inputs["category"] == "one-pieces" and inputs["garment_image"] == render._data_uri(stock_garment(wearer))
    assert sent[0]["segmentation_free"] is False  # the man's own trousers are taken off before the shorts go on
    assert "segmentation_free" not in sent[1]  # FASHN's default for the women's set


# Each stock picture and its settings are pinned to the clothing version api/common hashes into the portrait: changing one without
# bumping `portraitClothing` there would leave every old portrait of that wearer on screen in the old clothing.
STOCK_PINS = {
    "female": ("2", "5c156d688a5e85815172cd6e7fe494985ca63e0362dcabf4af74a429dfe83106"),
    "male": ("2", "814f710cf44bb617ade8011d1ba66ab226a30f292f2f0b2c98ec95b8a0d37a8e"),
}


def test_each_stock_picture_is_pinned_to_the_clothing_version_the_api_hashes():
    import hashlib
    import re

    go = (Path(__file__).resolve().parents[2] / "common" / "internal" / "service" / "try_on_render.go").read_text(encoding="utf-8")
    versions = dict(re.findall(r'"(\w+)": "(\w+)"', re.search(r"var portraitClothing = map\[string\]string\{([^}]*)\}", go).group(1)))
    for wearer, (version, sha) in STOCK_PINS.items():
        assert hashlib.sha256((STOCK / f"{wearer}.jpg").read_bytes()).hexdigest() == sha, f"{wearer}.jpg changed: bump portraitClothing and the pin"
        assert versions.get(wearer, "") == version, f"portraitClothing[{wearer}] is not the pinned version"


def test_a_portrait_never_takes_the_body_path_even_when_the_job_says_body(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request("tryon.render_requested.portrait")
    message["data"]["person"]["kind"] = "body"
    rig.deliver(message)  # the schema forbids it: dead-lettered
    assert rig.body_calls == [] and [r["error_type"] for r in rig.dead_letters()] == ["InvalidMessage"]
    asyncio.run(rig.handler.handle(message["data"], None))  # and the handler refuses it on its own
    assert rig.body_calls == [] and rig.provider.calls == [] and rig.results()[-1][2]["status"] == "failed"


def test_the_base_clothing_dir_can_be_overridden(tmp_path):
    other = tmp_path / "clothes"
    other.mkdir()
    (other / "male.jpg").write_bytes(jpeg((1, 2, 3)))
    rig = Rig(tmp_path, Spy(), base_clothing_dir=other)
    rig.deliver(rig.request("tryon.render_requested.portrait"))
    assert rig.provider.calls[0][1] == render.garment_picture(Image.open(io.BytesIO(jpeg((1, 2, 3)))), None, None)


def test_a_portrait_the_provider_refuses_is_failed_with_its_safe_reason(tmp_path):
    rig = Rig(tmp_path, render.FakeProvider(fail="provider could not render this look"))
    rig.deliver(rig.request("tryon.render_requested.portrait"))
    [(_, _, result)] = rig.results()
    assert result["status"] == "failed" and result["post_id"] is None and result["reason"] == "provider could not render this look" and result["image_key"] is None
    assert not [k for k in rig.store.objects if "/media/tryon-render/" in k]


def test_a_portrait_failure_with_an_unexpected_exception_is_generic(tmp_path, caplog):
    rig = Rig(tmp_path, Spy(RuntimeError(f"bad {SECRET}")))
    with caplog.at_level(logging.DEBUG):
        rig.deliver(rig.request("tryon.render_requested.portrait"))
    assert rig.results()[0][2]["reason"] == GENERIC and "sk-fashn" not in rig.everything_sent() and "sk-fashn" not in caplog.text


def test_a_portrait_without_its_stock_picture_or_with_a_foreign_photo_fails_plainly(tmp_path):
    empty = tmp_path / "none"
    empty.mkdir()
    rig = Rig(tmp_path, Spy(), base_clothing_dir=empty)
    rig.deliver(rig.request("tryon.render_requested.portrait"))
    foreign = rig.request("tryon.render_requested.portrait")
    foreign["data"].update(job_id="99999999-9999-4999-8999-999999999999")
    foreign["data"]["person"]["key"] = "apparule/stg/captures/x/front.jpg"
    rig.deliver(foreign)
    assert [r[2]["reason"] for r in rig.results()] == [GENERIC, "The picture is outside this environment."] and rig.provider.calls == []


# What FASHN really answers to POST /v1/run on an empty balance (captured 16 Dec 2026 from the staging key): HTTP 429, the status of a rate limit.
OUT_OF_CREDITS_BODY = b'{"error":"OutOfCredits","message":"You are out of credits. Please visit your account to purchase more."}'


def refuse_with(monkeypatch, status: int, body: bytes) -> list[str]:
    """urlopen answers every FASHN call with an HTTP error carrying `body`; the list holds the urls asked."""
    asked: list[str] = []

    def urlopen(req, timeout=None):
        asked.append(req.full_url)
        raise urllib.error.HTTPError(req.full_url, status, "refused", {}, io.BytesIO(body))

    monkeypatch.setattr("urllib.request.urlopen", urlopen)
    return asked


def test_an_empty_fashn_balance_is_told_apart_from_a_rate_limit_and_not_retried(tmp_path, monkeypatch, caplog):
    asked = refuse_with(monkeypatch, 429, OUT_OF_CREDITS_BODY)
    rig = Rig(tmp_path, render.FashnProvider("sk-fashn-9f3a", sleep=lambda s: None))
    with caplog.at_level(logging.DEBUG):
        rig.deliver(rig.request())
    [(_, _, result)] = rig.results()
    assert result["status"] == "failed" and result["reason"] == render.OUT_OF_CREDITS == "render_provider_out_of_credits"
    assert len(asked) == 1  # one POST /run: no backoff retry, the balance does not mend itself
    errors = [r for r in caplog.records if r.levelno == logging.ERROR and r.getMessage() == OUT_OF_CREDITS_LOG]
    assert len(errors) == 1 and errors[0].job_id and errors[0].trigger == "render"
    assert not looks_transient(result["reason"]) and "sk-fashn" not in caplog.text and "sk-fashn" not in rig.everything_sent()


def test_a_real_rate_limit_is_still_the_retried_network_failure(tmp_path, monkeypatch, caplog):
    asked = refuse_with(monkeypatch, 429, b'{"error":"RateLimitExceeded","message":"Too many requests"}')
    rig = Rig(tmp_path, render.FashnProvider("k", sleep=lambda s: None))
    with caplog.at_level(logging.DEBUG):
        rig.deliver(rig.request())
    [(_, _, result)] = rig.results()
    assert result["reason"] == NETWORK and len(asked) == 2
    assert not [r for r in caplog.records if r.getMessage() == OUT_OF_CREDITS_LOG]


def test_an_out_of_credits_body_in_any_other_shape_is_not_taken_for_one(tmp_path, monkeypatch):
    for body in (b"not json", b"[]", b'{"error":"BadRequest"}', b""):
        refuse_with(monkeypatch, 429, body)
        with pytest.raises(urllib.error.HTTPError):
            render.FashnProvider("k")._call("POST", "/run", {})
