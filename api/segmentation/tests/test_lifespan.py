"""The lifespan waits for the network before each Kafka client starts."""

import asyncio
from types import SimpleNamespace

import aiokafka.client
import pytest

from app import main


class FakeClient:
    def __init__(self, name, events):
        self.name, self.events = name, events

    async def start(self):
        self.events.append(f"{self.name}.start")

    async def stop(self):
        pass


@pytest.fixture
def events(monkeypatch):
    log: list[str] = []
    monkeypatch.setenv("KAFKA_BROKERS", "b1:9093,b2:9093")
    main.get_settings.cache_clear()
    monkeypatch.setattr(main, "Contract", lambda path: object())
    monkeypatch.setattr(main, "from_settings", lambda settings: object())
    monkeypatch.setattr(main, "PoseAnalyzer", lambda *a, **k: SimpleNamespace(close=lambda: None))
    monkeypatch.setattr(main, "CapturePipeline", lambda *a, **k: object())
    monkeypatch.setattr(main, "Producer", lambda *a, **k: FakeClient("producer", log))
    monkeypatch.setattr(main, "Consumer", lambda *a, **k: FakeClient("consumer", log))

    class FakeGate:
        def install(self):
            log.append("install")
            return lambda: log.append("restore")

        async def wait_for_brokers(self, hosts, deadline):
            log.append(f"probe {','.join(hosts)}")
            return True

    monkeypatch.setattr(main, "BrokerGate", FakeGate)
    yield log
    main.get_settings.cache_clear()


async def test_each_client_starts_after_a_probe_of_the_brokers(events):
    async with main.lifespan(main.app):
        pass
    assert events == ["install", "probe b1:9093,b2:9093", "producer.start", "probe b1:9093,b2:9093", "consumer.start", "restore"]


async def test_the_connect_gate_is_removed_when_startup_fails(events, monkeypatch):
    async def broken(self):
        raise ValueError("bad config")

    monkeypatch.setattr(FakeClient, "start", broken)
    with pytest.raises(ValueError):
        async with main.lifespan(main.app):
            pass
    assert events == ["install", "probe b1:9093,b2:9093", "restore"]


async def test_the_real_gate_sits_in_front_of_aiokafka_while_the_app_runs(events, monkeypatch):
    monkeypatch.undo()  # the fixture's fakes go; only the broker is local
    server = await asyncio.start_server(lambda r, w: w.close(), "127.0.0.1", 0)
    port = server.sockets[0].getsockname()[1]
    monkeypatch.setenv("KAFKA_BROKERS", f"127.0.0.1:{port}")
    main.get_settings.cache_clear()
    monkeypatch.setattr(main, "Contract", lambda path: object())
    monkeypatch.setattr(main, "from_settings", lambda settings: object())
    during = []

    class Spy(FakeClient):
        async def start(self):
            during.append(aiokafka.client.create_conn.__name__)

    monkeypatch.setattr(main, "Producer", lambda *a, **k: Spy("producer", events))
    monkeypatch.setattr(main, "Consumer", lambda *a, **k: Spy("consumer", events))
    monkeypatch.setattr(main, "PoseAnalyzer", lambda *a, **k: SimpleNamespace(close=lambda: None))
    monkeypatch.setattr(main, "CapturePipeline", lambda *a, **k: object())
    original = aiokafka.client.create_conn
    try:
        async with main.lifespan(main.app):
            pass
    finally:
        server.close()
    assert during == ["gated", "gated"]
    assert aiokafka.client.create_conn is original
