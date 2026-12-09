"""The worker end to end without Kafka, GPU, network or storage: dispatcher -> handler -> fake processor, every published message checked against the contract schemas.

Run with the media venv (aiokafka-free here, but it carries jsonschema): `make test-worker`.
"""

from __future__ import annotations

import asyncio
import copy
import json
import logging
from pathlib import Path

import pytest

pytest.importorskip("jsonschema")

from worker import envelope  # noqa: E402
from worker.contract import Contract  # noqa: E402
from worker.dispatcher import Dispatcher  # noqa: E402
from worker.envelope import EnvelopeProducer  # noqa: E402
from worker.handler import GarmentHandler, media_prefix  # noqa: E402
from worker.testing import FakeProcessor, MemoryStore, RecordingSender  # noqa: E402
from worker.topics import GARMENT_REQUESTED, GARMENT_RESULT, TOPIC_REQUESTS, TOPIC_RESULTS  # noqa: E402

CONTRACT_DIR = Path(__file__).resolve().parents[2] / "common" / "contract"
DLQ = "apparule.tryon.dead_letter"
PREFIX = "apparule/local"


def run(coro):
    return asyncio.run(coro)


def example(name: str) -> dict:
    return json.loads((CONTRACT_DIR / "examples" / f"{name}.json").read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def contract() -> Contract:
    return Contract(CONTRACT_DIR)


class Rig:
    def __init__(self, contract: Contract, tmp_path: Path, processor: FakeProcessor, **handler_kw):
        self.contract = contract
        self.store = MemoryStore()
        self.sender = RecordingSender()
        self.processor = processor
        self.local = tmp_path / "store"
        producer = EnvelopeProducer(self.sender, contract, self.store, PREFIX, DLQ)
        kw = dict(job_timeout=30, transient_wait=0, cancel_grace=2) | handler_kw
        self.handler = GarmentHandler(self.store, producer, processor, self.local, PREFIX, **kw)
        self.dispatcher = Dispatcher(self.handler, contract, self.store, producer, attempts=3, backoff=0)

    def request(self, name: str = "tryon.garment_requested") -> dict:
        message = example(name)
        for i, key in enumerate(message["data"]["images"]):
            self.store.objects[key] = f"picture-{i}".encode()
        return message

    def deliver(self, message: object, topic: str = TOPIC_REQUESTS) -> None:
        run(self.dispatcher.handle(topic, message))

    def results(self) -> list[tuple[str, str | None, dict]]:
        """(bus key, request_id, data) of every result sent; each envelope and payload is validated on the way."""
        out = []
        for key, message in self.sender.on(TOPIC_RESULTS):
            self.contract.validate_envelope(message)
            assert message["type"] == GARMENT_RESULT and message["version"] == "1.0" and "data_ref" in message
            data = json.loads(self.store.objects[message["data_ref"]["key"]])
            self.contract.validate_data(GARMENT_RESULT, data)
            out.append((key, message.get("request_id"), data))
        return out

    def dead_letters(self) -> list[dict]:
        return [value for _, value in self.sender.on(DLQ)]


@pytest.fixture
def rig(contract, tmp_path):
    return Rig(contract, tmp_path, FakeProcessor("ok"))


def test_a_post_becomes_a_ready_result_under_the_environment_prefix(rig):
    message = rig.request()
    data = message["data"]
    rig.deliver(message)
    [(key, request_id, result)] = rig.results()
    base = f"{PREFIX}/media/garment3d/{data['post_id']}/{data['job_id']}"
    assert (key, request_id) == (data["job_id"], message["request_id"])
    assert result == {
        "job_id": data["job_id"],
        "post_id": data["post_id"],
        "sketch_id": None,
        "status": "ready",
        "glb_key": f"{base}.glb",
        "preview_key": f"{base}.preview.png",
        "design_key": f"{base}.design.json",
        "wearer": "female",
        "base_colour": "#3b4f7a",
        "reason": None,
    }
    assert rig.store.objects[f"{base}.glb"].startswith(b"glTF-")
    assert rig.store.types[f"{base}.glb"] == "model/gltf-binary" and rig.store.types[f"{base}.preview.png"] == "image/png"
    assert json.loads(rig.store.objects[f"{base}.design.json"])["wearer"] == "female"
    assert rig.processor.images == [[b"picture-0", b"picture-1"]]


def test_the_glb_is_uploaded_last_and_the_cloth_stays_local(rig):
    message = rig.request()
    job = message["data"]["job_id"]
    rig.deliver(message)
    puts = [key for op, key in rig.store.calls if op == "put" and "/media/garment3d/" in key]
    assert [k.rsplit(".", 2)[-1] if k.endswith(".png") else k.rsplit(".", 1)[-1] for k in puts] == ["png", "json", "glb"]
    assert sorted(p.name for p in rig.local.iterdir() if p.is_file()) == [f"{job}.cloth.npz", f"{job}.design.json", f"{job}.glb", f"{job}.preview.png"]
    assert not any(k.endswith("cloth.npz") for k in rig.store.objects)
    assert list((rig.local / ".work").iterdir()) == []


def test_a_sketch_answers_with_its_sketch_id_and_the_hinted_wearer(rig):
    message = rig.request("tryon.garment_requested.sketch")
    data = message["data"]
    rig.deliver(message)
    [(key, request_id, result)] = rig.results()
    assert (key, request_id) == (data["job_id"], message["request_id"])
    assert result["sketch_id"] == data["sketch_id"] and result["post_id"] is None and result["wearer"] == "female"
    assert result["glb_key"] == f"{PREFIX}/media/garment3d/{data['sketch_id']}/{data['job_id']}.glb"


def test_a_request_may_arrive_as_a_claim_check(rig):
    message = rig.request()
    data = message.pop("data")
    sent = run(envelope.wrap(GARMENT_REQUESTED, data, rig.contract, rig.store, PREFIX, message["request_id"]))
    message.update(data_ref=sent["data_ref"])
    rig.deliver(message)
    assert [r[2]["status"] for r in rig.results()] == ["ready"]


def test_a_failed_processing_answers_failed_with_a_plain_reason_and_no_files(rig):
    rig.processor.script = [("failed", "DesignError: No garment found in the picture.")]
    message = rig.request()
    rig.deliver(message)
    [(_, request_id, result)] = rig.results()
    assert request_id == message["request_id"]
    assert result["status"] == "failed" and result["reason"] == "No garment found in the picture."
    assert result["glb_key"] is None and result["wearer"] is None
    assert len(rig.processor.calls) == 1
    assert not [k for k in rig.store.objects if "/media/garment3d/" in k]


def test_a_long_reason_is_cut_to_200_characters(rig):
    rig.processor.script = [("failed", "ValueError: " + "x " * 400)]
    rig.deliver(rig.request())
    [(_, _, result)] = rig.results()
    assert 0 < len(result["reason"]) <= 200 and not result["reason"].startswith("ValueError")


def test_a_processor_that_raises_answers_failed(rig):
    rig.processor.script = ["raise"]
    rig.deliver(rig.request())
    [(_, _, result)] = rig.results()
    assert result["status"] == "failed" and result["reason"] == "boom"


def test_a_transient_failure_is_tried_once_more_then_succeeds(rig):
    rig.processor.script = [("failed", "StageError: The cloth drape timed out"), "ok"]
    rig.deliver(rig.request())
    assert [r[2]["status"] for r in rig.results()] == ["ready"] and len(rig.processor.calls) == 2


def test_a_transient_failure_twice_is_answered_failed_after_one_retry(rig):
    rig.processor.script = [("failed", "StageError: Sending the garment lost its connection (exit 255)")]
    rig.deliver(rig.request())
    [(_, _, result)] = rig.results()
    assert result["status"] == "failed" and "lost its connection" in result["reason"] and len(rig.processor.calls) == 2


def test_a_picture_problem_is_never_retried(rig):
    rig.processor.script = [("failed", "DesignError: The garment reading was not usable: shirt.length=9 outside [0.5, 3.5]")]
    rig.deliver(rig.request())
    assert len(rig.processor.calls) == 1


def test_an_incomplete_processor_answer_is_failed(rig):
    class NoFiles(FakeProcessor):
        def process(self, job, image_paths, out_dir):
            return {"job_id": job["job_id"], "status": "ready", "wearer": "female", "base_colour": "#112233"}

    rig.handler._processor = NoFiles()
    rig.deliver(rig.request())
    [(_, _, result)] = rig.results()
    assert result["status"] == "failed" and result["reason"] == "The garment design was incomplete."


def test_a_flaky_store_is_retried_with_backoff_and_the_garment_is_built_once(rig):
    rig.store.failures = {"put": 2}
    message = rig.request()
    rig.deliver(message)
    [(_, _, result)] = rig.results()
    assert result["status"] == "ready"
    assert len(rig.processor.calls) == 1  # the retry reused what was built
    assert not rig.dead_letters()


def test_a_flaky_picture_download_is_retried(rig):
    message = rig.request()
    rig.store.failures = {"get": 1}
    rig.deliver(message)
    assert [r[2]["status"] for r in rig.results()] == ["ready"]


def test_a_flaky_bus_is_retried_without_rebuilding(rig):
    rig.sender.failures = 1
    rig.deliver(rig.request())
    assert [r[2]["status"] for r in rig.results()] == ["ready"] and len(rig.processor.calls) == 1


def test_a_schema_invalid_message_is_dead_lettered_at_once_without_retry(rig, caplog):
    message = rig.request()
    message["data"]["images"] = []
    message["data"]["title"] = "SECRET-VALUE-9f3"
    with caplog.at_level(logging.DEBUG):
        rig.deliver(message)
    [record] = rig.dead_letters()
    assert record["original"] == message and record["error_type"] == "InvalidMessage" and record["attempts"] == 1
    assert record["at"].endswith("Z")
    assert rig.processor.calls == [] and not [c for c in rig.store.calls if c[0] != "put" or "/media/" in c[1]]
    assert "SECRET-VALUE-9f3" not in caplog.text
    # the job is still answered, so common's row does not stay queued
    [(_, request_id, result)] = rig.results()
    assert result["status"] == "failed" and result["job_id"] == message["data"]["job_id"] and request_id == message["request_id"]
    assert [key for key, _ in rig.sender.on(DLQ)] == [message["data"]["job_id"]]


def test_an_unsupported_major_and_a_wrong_lane_are_dead_lettered(rig):
    major = rig.request()
    major["version"] = "2.0"
    rig.deliver(major)
    lane = rig.request()
    rig.deliver(lane, topic=TOPIC_RESULTS)
    assert [r["error_type"] for r in rig.dead_letters()] == ["InvalidMessage", "InvalidMessage"]
    assert rig.processor.calls == []


def test_a_message_that_keeps_failing_is_dead_lettered_and_answered_failed(rig):
    rig.store.down_for = ".preview.png"
    message = rig.request()
    rig.deliver(message)
    [record] = rig.dead_letters()
    assert record["original"] == message and record["error_type"] == "ConnectionError" and record["attempts"] == 3
    [(_, request_id, result)] = rig.results()
    assert result["status"] == "failed" and request_id == message["request_id"] and "try again later" in result["reason"]
    assert len(rig.processor.calls) == 1


def test_a_dead_letter_that_cannot_be_sent_never_stalls_the_lane(rig):
    rig.store.down_for = ".preview.png"
    rig.sender.failures = 1  # the dead letter goes first and is lost
    rig.deliver(rig.request())
    assert rig.dead_letters() == [] and [r[2]["status"] for r in rig.results()] == ["failed"]


def test_a_redelivered_job_republishes_its_result_without_rebuilding(rig):
    message = rig.request()
    rig.deliver(message)
    rig.deliver(message)
    first, second = rig.results()
    assert first == second and len(rig.processor.calls) == 1


def test_a_redelivered_failure_is_republished_without_rebuilding(rig):
    rig.processor.script = [("failed", "DesignError: No garment found in the picture.")]
    message = rig.request()
    rig.deliver(message)
    rig.deliver(message)
    first, second = rig.results()
    assert first == second and len(rig.processor.calls) == 1


def test_a_glb_already_in_the_store_is_republished_on_a_host_that_never_built_it(rig, tmp_path):
    message = rig.request()
    rig.deliver(message)
    other = Rig(rig.contract, tmp_path / "other", FakeProcessor("ok"))
    other.store.objects = rig.store.objects
    other.deliver(message)
    assert other.processor.calls == [] and other.results()[0][2] == rig.results()[0][2]


def test_other_products_events_are_skipped_silently(rig, caplog):
    own_result = {"type": GARMENT_RESULT, "version": "1.0", "id": "x", "produced_at": "2026-12-09T10:00:00Z", "data": {}}
    values = [
        {"type": "expendit.import.ready", "version": "1.0"},
        {"type": "apparule.media.transcode_requested", "version": "1.0"},
        own_result,
        None,
        "text",
        7,
        [],
        {"no": "type"},
    ]
    with caplog.at_level(logging.DEBUG):
        for value in values:
            rig.deliver(value)
    assert rig.processor.calls == [] and rig.sender.sent == [] and rig.store.calls == [] and [r for r in caplog.records if r.name.startswith("tryon")] == []


def test_a_job_past_its_wall_clock_limit_is_cancelled_and_answered_failed(contract, tmp_path):
    rig = Rig(contract, tmp_path, FakeProcessor("block"), job_timeout=0.3, cancel_grace=5)
    message = rig.request()
    rig.deliver(message)
    [(_, request_id, result)] = rig.results()
    assert result["status"] == "failed" and result["reason"] == "The garment took too long to build." and request_id == message["request_id"]
    assert rig.processor.cancelled.is_set() and len(rig.processor.calls) == 1
    assert not [k for k in rig.store.objects if "/media/garment3d/" in k] and rig.dead_letters() == []


def test_the_limit_covers_the_transient_retry_too(contract, tmp_path):
    processor = FakeProcessor(("failed", "StageError: The cloth drape timed out"))
    rig = Rig(contract, tmp_path, processor, job_timeout=0.3, transient_wait=5)
    rig.deliver(rig.request())
    assert rig.results()[0][2]["reason"] == "The garment took too long to build." and len(processor.calls) == 1


def test_pictures_outside_the_media_area_or_the_environment_are_refused(rig):
    for images in (
        ["apparule/local/tmp/x.jpg"],
        ["apparule/stg/media/p/0.jpg"],
        ["apparule/local/media/p/0.jpg", "apparule/stg/media/p/1.jpg"],
        ["apparule/local/media/../tmp/0.jpg"],
    ):
        message = rig.request()
        message["data"]["images"] = images
        rig.deliver(message)
    results = [r[2] for r in rig.results()]
    assert [r["status"] for r in results] == ["failed"] * 4 and rig.processor.calls == []
    assert results[0]["reason"] == "The pictures are not in the media area." and results[1]["reason"] == "The pictures are outside this environment."


def test_media_prefix_is_everything_before_media():
    assert media_prefix(["apparule/stg/media/abc/0.jpg"]) == "apparule/stg"
    assert media_prefix(["a/b/c/media/sketch/x/source.jpg", "a/b/c/media/sketch/x/other.jpg"], "a/b/c") == "a/b/c"
    for bad in (["media/x.jpg"], ["/media/x.jpg"], ["x/y.jpg"]):
        with pytest.raises(Exception, match="media area"):
            media_prefix(bad)


def test_the_published_results_match_the_contract_examples_in_shape(rig):
    rig.deliver(rig.request())
    [(_, _, ready)] = rig.results()
    assert set(ready) == set(example("tryon.garment_result")["data"])
    rig.processor.script = [("failed", "nothing")]
    rig.deliver(rig.request("tryon.garment_requested.sketch"))
    assert set(rig.results()[1][2]) == set(example("tryon.garment_result.failed")["data"])


def test_every_request_example_is_valid_for_the_dispatcher(rig):
    for name in ("tryon.garment_requested", "tryon.garment_requested.sketch"):
        rig.contract.validate_data(GARMENT_REQUESTED, copy.deepcopy(example(name))["data"])
