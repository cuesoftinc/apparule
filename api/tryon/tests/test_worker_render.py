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
from worker.render_handler import GENERIC, MISSING, NETWORK, TOO_LONG, RenderHandler, make_provider  # noqa: E402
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

    def render(self, person, garment, category="auto", hints=None):
        self.categories.append(category)
        step = self.script[min(len(self.calls), len(self.script) - 1)]
        self.calls.append((person, garment, category))
        time.sleep(self.delay)
        if isinstance(step, Exception):
            raise step
        if step != "ok":
            raise render.RenderError(step)
        return jpeg((10, 200, 10))


class Rig:
    def __init__(self, tmp_path: Path, provider, **kw):
        self.contract = Contract(CONTRACT_DIR)
        self.store, self.sender, self.provider = MemoryStore(), RecordingSender(), provider
        self.local = tmp_path / "store"
        self.local.mkdir(parents=True, exist_ok=True)
        self.body_calls: list[dict] = []
        producer = EnvelopeProducer(self.sender, self.contract, self.store, PREFIX, DLQ)
        opts = dict(render_timeout=30, transient_wait=0, cancel_grace=1, person_body=self._body) | kw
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


def test_the_cleaned_garment_picture_in_the_store_dir_wins_over_the_post_photo(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request()
    message["data"]["colour_hex"] = None
    cleaned = jpeg((10, 10, 250))
    (rig.local / "garment.garment.jpg").write_bytes(cleaned)  # the stem of garment_glb_key's file name
    rig.deliver(message)
    assert rig.provider.calls[0][1] == render.garment_picture(Image.open(io.BytesIO(cleaned)), Image.open(io.BytesIO(cleaned)), None)
    assert [r[2]["status"] for r in rig.results()] == ["ready"]


def test_a_body_render_draws_the_body_from_the_measures_and_reads_no_person_key(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request("tryon.render_requested.body")
    rig.deliver(message)
    assert [r[2]["status"] for r in rig.results()] == ["ready"]
    assert [j["measures"] for j in rig.body_calls] == [message["data"]["measures"]] and rig.provider.calls[0][0] == jpeg((90, 90, 90))
    assert ("get", message["data"]["person"]["key"]) not in rig.store.calls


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


def test_a_transient_provider_failure_is_tried_once_more(tmp_path):
    rig = Rig(tmp_path, Spy("provider timed out", "ok"))
    rig.deliver(rig.request())
    assert [r[2]["status"] for r in rig.results()] == ["ready"] and len(rig.provider.calls) == 2
    twice = Rig(tmp_path / "t", Spy("provider timed out"))
    twice.deliver(twice.request())
    assert twice.results()[0][2]["reason"] == "provider timed out" and len(twice.provider.calls) == 2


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


def test_a_redelivered_job_republishes_without_rendering_again(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request()
    rig.deliver(message)
    rig.deliver(message)
    first, second = rig.results()
    assert first == second and len(rig.provider.calls) == 1
    failing = Rig(tmp_path / "f", Spy("provider could not render this look"))
    failing.deliver(failing.request())
    failing.deliver(failing.request())
    assert len(failing.provider.calls) == 1 and [r[2]["status"] for r in failing.results()] == ["failed", "failed"]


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


def test_a_schema_invalid_request_is_dead_lettered_and_answered(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request()
    message["data"]["person"]["kind"] = "video"
    rig.deliver(message)
    assert [r["error_type"] for r in rig.dead_letters()] == ["InvalidMessage"] and rig.provider.calls == []
    [(_, _, result)] = rig.results()
    assert result["status"] == "failed" and result["job_id"] == message["data"]["job_id"]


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
    image_key = f"{PREFIX}/media/tryon-render/{data['account_id']}/{data['job_id']}.jpg"
    assert (key, request_id) == (data["job_id"], message["request_id"])
    assert result == {"job_id": data["job_id"], "post_id": None, "account_id": data["account_id"], "status": "ready", "image_key": image_key, "reason": None}
    assert rig.store.objects[image_key][:3] == b"\xff\xd8\xff" and rig.store.types[image_key] == "image/jpeg"
    [(person, garment, category)] = rig.provider.calls
    assert person == rig.store.objects[data["person"]["key"]] and garment == stock_garment("male") and category == "auto"
    assert rig.body_calls == [] and not any(p.is_file() for p in rig.local.rglob("*"))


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


def test_a_portrait_is_idempotent_and_a_schema_invalid_one_is_dead_lettered_and_answered(tmp_path):
    rig = Rig(tmp_path, Spy())
    message = rig.request("tryon.render_requested.portrait")
    rig.deliver(message)
    rig.deliver(message)
    first, second = rig.results()
    assert first == second and len(rig.provider.calls) == 1
    bad = rig.request("tryon.render_requested.portrait")
    bad["data"].update(job_id="99999999-9999-4999-8999-999999999998", post_id="0d1e2f3a-4b5c-4d6e-8f70-81a2b3c4d5e6")  # a portrait carries no post
    rig.deliver(bad)
    assert [r["error_type"] for r in rig.dead_letters()] == ["InvalidMessage"]
    last = rig.results()[-1][2]
    assert last["status"] == "failed" and last["job_id"] == bad["data"]["job_id"]
