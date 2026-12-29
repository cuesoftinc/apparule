"""The service builds the estimator its MEASURE_METHOD names and loads it before it takes a capture."""

from types import SimpleNamespace

import pytest

from app import main


class Started:
    def __init__(self, *args, **kwargs):
        self.running = True

    async def start(self):
        pass

    async def stop(self):
        pass

    def close(self):
        pass


class Gate:
    def install(self):
        return lambda: None

    async def wait_for_brokers(self, hosts, deadline):
        return True


@pytest.mark.parametrize("method", ["mediapipe_2d_v2", "anny_fit_v1"])
async def test_lifespan_builds_the_named_estimator_and_warms_it(monkeypatch, method):
    settings = SimpleNamespace(
        bus_driver="kafka",
        measure_method=method,
        log_level="INFO",
        pose_model_path="p",
        segmentation_model_path="s",
        contract_dir="c",
        storage_prefix="apparule/test",
        kafka_group="g",
        on_cloud_run=False,
        internal_audience="",
        internal_invoker_list=[],
        kafka_broker_list=["broker:9093"],
        wake_common_url="",
        model_threads=3,
        loose_clothes_check=False,
    )
    built, warmed = [], []

    def build(name, store, analyzer, threads, loose_clothes_check):
        assert threads == 3 and not loose_clothes_check
        built.append(name)
        return SimpleNamespace(warm=lambda: warmed.append(name))

    for name in ("Contract", "Producer", "Consumer", "PoseAnalyzer"):
        monkeypatch.setattr(main, name, Started)
    monkeypatch.setattr(main, "BrokerGate", Gate)
    monkeypatch.setattr(main, "get_settings", lambda: settings)
    monkeypatch.setattr(main, "configure_logging", lambda level, service=None: None)
    monkeypatch.setattr(main, "from_settings", lambda s: object())
    monkeypatch.setattr(main, "build_pipeline", build)
    async with main.lifespan(main.app):
        assert built == warmed == [method]


async def test_every_result_sent_settles_common_after_it_is_sent(monkeypatch):
    settings = SimpleNamespace(
        bus_driver="kafka",
        measure_method="mediapipe_2d_v2",
        log_level="INFO",
        pose_model_path="p",
        segmentation_model_path="s",
        contract_dir="c",
        storage_prefix="apparule/test",
        kafka_group="g",
        on_cloud_run=True,
        internal_audience="",
        internal_invoker_list=[],
        kafka_broker_list=["broker:9093"],
        wake_common_url="https://common.example",
        model_threads=0,
        loose_clothes_check=True,
    )
    order, handlers = [], {}
    msg = {"session_id": "s1", "attempt": 1, "template": "women"}

    class Producer(Started):
        async def send(self, event, key, data, request_id):
            order.append(("send", data["status"]))

    class Consumer(Started):
        def __init__(self, group, on, *args, **kwargs):
            super().__init__()
            if "apparule.capture.ready" in on:
                handlers["ready"], handlers["failure"] = on["apparule.capture.ready"], args[-1]

        async def drain(self, budget):
            order.append(("drained at start", budget))
            return True

    class Waker:
        def __init__(self, base, on_cloud_run):
            assert (base, on_cloud_run) == ("https://common.example", True)

        async def settle(self, reason):
            order.append(("settle", reason))
            return "settled"

    async def run(m):
        return {"status": "measured", "measurements": []}

    pipeline = SimpleNamespace(warm=lambda: None, run=run, failed=lambda m: {"status": "failed"})
    for name in ("Contract", "PoseAnalyzer"):
        monkeypatch.setattr(main, name, Started)
    monkeypatch.setattr(main, "Producer", Producer)
    monkeypatch.setattr(main, "Consumer", Consumer)
    monkeypatch.setattr(main, "CommonWaker", Waker)
    monkeypatch.setattr(main, "BrokerGate", Gate)
    monkeypatch.setattr(main, "get_settings", lambda: settings)
    monkeypatch.setattr(main, "configure_logging", lambda level, service=None: None)
    monkeypatch.setattr(main, "from_settings", lambda s: object())
    monkeypatch.setattr(main, "build_pipeline", lambda name, store, analyzer, threads, loose_clothes_check: pipeline)
    async with main.lifespan(main.app):
        await handlers["ready"](msg, "s1:1")
        await handlers["failure"]("apparule.capture.ready", msg, "s1:1")
    assert order == [
        ("drained at start", main.START_DRAIN_SECONDS),
        ("send", "measured"),
        ("settle", "apparule.capture.measured"),
        ("send", "failed"),
        ("settle", "apparule.capture.measured"),
    ]
