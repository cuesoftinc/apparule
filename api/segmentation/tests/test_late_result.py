"""A capture whose fit outlasts common's wait still reaches common, through the service's own settle, consumer, producer and wake.

On Cloud Run (K_SERVICE set) the consumer drains only inside POST /internal/settle. common waits 25 s for that answer and then counts
the call as dispatched; a cold start and an Anny fit take longer. These tests run the real lifespan, settle route, Kafka consumer and
producer (over an in-memory broker), envelope and contract, and CommonWaker against a stand-in for common's /internal/settle: the
caller gives up before the fit ends, and the result is still published and common is settled after it, so common reads it while the
phone still polls. A fit that keeps failing ends as a failed result common stores and the app shows. A capture already waiting when a
cold instance starts is measured during the start, before any settle request can reach it.
"""

import asyncio
import json
import threading
import time
from collections import defaultdict
from types import SimpleNamespace

import httpx
import pytest
from aiokafka import TopicPartition
from fastapi import FastAPI

import settle as settle_module
from app import main
from kafka import consumer as consumer_module
from kafka import envelope
from kafka import producer as producer_module
from kafka.topics import BODY_MESH_REQUESTED, BODY_MESH_RESULT, CAPTURE_MEASURED, CAPTURE_READY, TOPIC_REQUESTS, TOPIC_RESULTS
from pipeline import CapturePipeline
from tests.bounded import hard_timeout
from tests.conftest import CONTRACT_DIR, MemoryStore, example
from wake import CommonWaker

SEGMENTATION = "https://apparule-api-segmentation-1.us-central1.run.app"
COMMON = "https://apparule-api-common-1.us-central1.run.app"
COMMON_ACCOUNT = "apparule-common@p.iam.gserviceaccount.com"
# Scaled: common stops waiting after CALLER_WAIT (25 s on Cloud Run); the fit takes FIT_SECONDS (an Anny fit plus a cold start).
CALLER_WAIT = 0.2
FIT_SECONDS = 0.8


class Broker:
    """The topics as lists of decoded values; one partition each."""

    def __init__(self):
        self.topics: dict[str, list] = defaultdict(list)


class FakeConsumer:
    def __init__(self, broker, *topics, value_deserializer=None, **_):
        self.broker, self.topics = broker, topics
        self.position: dict[str, int] = defaultdict(int)
        self.commits: dict[TopicPartition, int] = {}
        self.decode = value_deserializer

    async def start(self):
        pass

    async def stop(self):
        pass

    def partitions_for_topic(self, topic):
        return {0}

    async def end_offsets(self, tps):
        return {tp: len(self.broker.topics[tp.topic]) for tp in tps}

    async def beginning_offsets(self, tps):
        return {tp: 0 for tp in tps}

    async def committed(self, tp):
        return self.commits.get(tp)

    async def getmany(self, timeout_ms=0, max_records=None):
        for topic in self.topics:
            at = self.position[topic]
            if at < len(self.broker.topics[topic]):
                self.position[topic] = at + 1
                raw = json.dumps(self.broker.topics[topic][at]).encode()
                return {TopicPartition(topic, 0): [SimpleNamespace(topic=topic, offset=at, value=self.decode(raw))]}
        await asyncio.sleep(min(timeout_ms, 50) / 1000)
        return {}

    def seek(self, tp, offset):
        self.position[tp.topic] = offset

    async def commit(self, offsets):
        self.commits.update(offsets)


class FakeProducer:
    def __init__(self, broker, value_serializer=None, **_):
        self.broker, self.encode = broker, value_serializer

    async def start(self):
        pass

    async def stop(self):
        pass

    async def send_and_wait(self, topic, value, key=None):
        self.broker.topics[topic].append(json.loads(self.encode(value)))


class Gate:
    def install(self):
        return lambda: None

    async def wait_for_brokers(self, hosts, deadline):
        return True


class Fit(CapturePipeline):
    """The service's pipeline with the fit replaced: slow, then measured; or raising every time."""

    method = "anny_fit_v1"

    def __init__(self, store, broken=False):
        super().__init__(store, None)
        self.broken, self.runs = broken, 0

    async def run(self, msg):
        self.runs += 1
        await asyncio.sleep(FIT_SECONDS)
        if self.broken:
            raise RuntimeError("the fit crashed")
        return {
            **self._base(msg),
            "status": "measured",
            "poses": {"front": "accepted", "side": "accepted"},
            "measurements": [{"name": "bust", "value_cm": 91.2, "confidence": 0.8}],
            "meta": {"height_suspect": False, "ms": round(FIT_SECONDS * 1000)},
        }


@pytest.fixture
def service(monkeypatch):
    """The lifespan as Cloud Run runs it, its Kafka in memory and common's settle recorded."""
    broker, store = Broker(), MemoryStore()
    calls = []
    started = {}

    def common(request: httpx.Request) -> httpx.Response:
        # What common's drain will find on the results lane when this call arrives.
        calls.append(
            {
                "at": time.monotonic() - started["at"],
                "url": str(request.url),
                "authorization": request.headers.get("authorization"),
                "results": [v["data_ref"]["key"] for v in broker.topics[TOPIC_RESULTS] if v["type"] == CAPTURE_MEASURED],
            }
        )
        return httpx.Response(200, json={"caught_up": True})

    audiences = []

    def token(audience):
        audiences.append(audience)
        return "id-token"

    for name, value in {
        "K_SERVICE": "apparule-api-segmentation",
        "INTERNAL_AUDIENCE": SEGMENTATION,
        "INTERNAL_INVOKERS": COMMON_ACCOUNT,
        "WAKE_COMMON_URL": COMMON,
        "MEASURE_METHOD": "anny_fit_v1",
        "CONTRACT_DIR": str(CONTRACT_DIR),
    }.items():
        monkeypatch.setenv(name, value)
    main.get_settings.cache_clear()
    pipeline = SimpleNamespace(fit=None)

    def build(method, store_, analyzer, threads, loose_clothes_check):
        assert method == "anny_fit_v1"
        return pipeline.fit

    real_router = settle_module.router
    monkeypatch.setattr(settle_module, "router", lambda run, audience, invokers: real_router(run, audience, invokers, verify=verify))
    monkeypatch.setattr(consumer_module, "AIOKafkaConsumer", lambda *topics, **kw: FakeConsumer(broker, *topics, **kw))
    monkeypatch.setattr(producer_module, "AIOKafkaProducer", lambda **kw: FakeProducer(broker, **kw))
    monkeypatch.setattr(main, "BrokerGate", Gate)
    monkeypatch.setattr(main, "PoseAnalyzer", lambda *a: SimpleNamespace(close=lambda: None))
    monkeypatch.setattr(main, "from_settings", lambda settings: store)
    monkeypatch.setattr(main, "build_pipeline", build)
    monkeypatch.setattr(main, "CommonWaker", lambda base, on_cloud_run: CommonWaker(base, on_cloud_run, token=token, transport=httpx.MockTransport(common)))
    yield SimpleNamespace(broker=broker, store=store, calls=calls, audiences=audiences, started=started, pipeline=pipeline)
    main.get_settings.cache_clear()


def verify(token, audience):
    assert (token, audience) == ("common-token", SEGMENTATION)
    return {"email": COMMON_ACCOUNT, "email_verified": True}


async def publish_capture(service) -> dict:
    """common's capture.ready for one session, on the requests lane as common publishes it."""
    data = example("capture.ready")["data"]
    message = await envelope.wrap(CAPTURE_READY, data, main.Contract(str(CONTRACT_DIR)), service.store, "apparule/test", f"{data['session_id']}:1")
    service.broker.topics[TOPIC_REQUESTS].append(message)
    return data


async def settle_after_the_caller_gave_up(service) -> tuple[dict, httpx.Response]:
    """A warm instance: common publishes a capture and settles; it stops waiting after CALLER_WAIT, and the request runs on."""
    app = FastAPI()
    async with main.lifespan(app):
        capture = await publish_capture(service)
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url=SEGMENTATION) as client:
            service.started["at"] = time.monotonic()
            request = asyncio.create_task(client.post("/internal/settle", headers={"Authorization": "Bearer common-token"}))
            done, _ = await asyncio.wait({request}, timeout=CALLER_WAIT)
            assert not done, "the fit must outlast the caller's wait for this test to mean anything"
            assert service.calls == [], "common is settled only once the result exists"
            return capture, await request


async def results(service) -> list[dict]:
    return [json.loads(await service.store.get(v["data_ref"]["key"])) for v in service.broker.topics[TOPIC_RESULTS]]


@hard_timeout
async def test_a_fit_that_outlasts_commons_wait_is_published_and_common_is_settled_after_it(service):
    service.pipeline.fit = Fit(service.store)
    capture, response = await settle_after_the_caller_gave_up(service)

    assert response.status_code == 200 and response.json()["caught_up"] is True
    [result] = await results(service)
    assert (result["session_id"], result["attempt"], result["status"], result["method"]) == (capture["session_id"], 1, "measured", "anny_fit_v1")
    assert result["measurements"] == [{"name": "bust", "value_cm": 91.2, "confidence": 0.8}]
    # One settle of common, after the caller gave up and after the result was on the lane, signed for common's URL.
    [call] = service.calls
    assert call["at"] >= FIT_SECONDS > CALLER_WAIT
    assert call["url"] == COMMON + "/internal/settle" and call["authorization"] == "Bearer id-token" and service.audiences == [COMMON]
    assert call["results"] == [service.broker.topics[TOPIC_RESULTS][0]["data_ref"]["key"]]
    assert service.broker.topics[TOPIC_RESULTS][0]["request_id"] == f"{capture['session_id']}:1"


@hard_timeout
async def test_a_fit_that_keeps_failing_ends_as_a_failed_result_and_common_is_settled_after_it(service):
    service.pipeline.fit = Fit(service.store, broken=True)
    capture, response = await settle_after_the_caller_gave_up(service)

    assert response.status_code == 200
    assert service.pipeline.fit.runs == consumer_module.ATTEMPTS
    [result] = await results(service)
    # common stores status failed with this code on the session; the phone stops polling on it (CaptureUnavailableException).
    assert (result["session_id"], result["status"], result["error_code"], result["poses"]) == (capture["session_id"], "failed", "pipeline_error", {})
    [call] = service.calls
    assert call["results"] == [service.broker.topics[TOPIC_RESULTS][0]["data_ref"]["key"]]


@hard_timeout
async def test_a_capture_waiting_for_a_cold_instance_is_measured_before_its_port_opens(service):
    """common's settle started the instance and gave up long before it was ready: no settle request reaches it, and the start itself
    measures the capture, publishes the result and settles common."""
    service.pipeline.fit = Fit(service.store)
    capture = await publish_capture(service)
    service.started["at"] = time.monotonic()
    async with main.lifespan(FastAPI()):
        [result] = await results(service)
        assert (result["session_id"], result["status"], result["method"]) == (capture["session_id"], "measured", "anny_fit_v1")
        [call] = service.calls
        assert call["at"] >= FIT_SECONDS and call["results"] == [service.broker.topics[TOPIC_RESULTS][0]["data_ref"]["key"]]


class SlowMesher:
    """A body build that runs until the test lets it go."""

    def __init__(self):
        self.started, self.release = threading.Event(), threading.Event()

    def glb(self, sex, height_cm, girths, look):
        self.started.set()
        assert self.release.wait(10), "the build was never released"
        return "k", b"glTF"


@hard_timeout
async def test_a_capture_is_measured_while_a_body_build_is_running(service, monkeypatch):
    """A body build holds its own consumer and its settle request; a capture settled meanwhile is measured and answered at once."""
    mesher = SlowMesher()
    monkeypatch.setattr(main, "BodyMesher", lambda: mesher)
    service.pipeline.fit = Fit(service.store)
    contract = main.Contract(str(CONTRACT_DIR))
    body = {
        "customer_id": "1e2f3a4b-5c6d-4e7f-8091-a2b3c4d5e6f7",
        "key": "9f86d081884c7d659a2feaa0c55ad015-3a7bd3e2360a",
        "height_cm": 170,
        "measurements": {"bust": 92, "waist": 74, "hip": 100},
        "sex": "women",
        "hair": "bob",
        "hair_colour": "black",
        "skin_tone": "medium",
    }
    service.broker.topics[TOPIC_REQUESTS].append(await envelope.wrap(BODY_MESH_REQUESTED, body, contract, service.store, "apparule/test", "build-1"))
    headers = {"Authorization": "Bearer common-token"}
    app = FastAPI()
    async with main.lifespan(app), httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url=SEGMENTATION) as client:
        build = asyncio.create_task(client.post("/internal/settle", headers=headers))
        while not mesher.started.is_set():
            await asyncio.sleep(0.01)
        capture = await publish_capture(service)
        service.started["at"] = time.monotonic()
        measured = await client.post("/internal/settle", headers=headers)
        assert measured.status_code == 200 and not build.done(), "the capture's settle must not wait for the build"
        [result] = [r for r in await results(service) if r.get("session_id")]
        assert (result["session_id"], result["status"]) == (capture["session_id"], "measured")
        mesher.release.set()
        assert (await build).status_code == 200
        done = [v for v in service.broker.topics[TOPIC_RESULTS] if v["type"] == BODY_MESH_RESULT]
        assert len(done) == 1
