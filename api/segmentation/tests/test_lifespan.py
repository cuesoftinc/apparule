"""The lifespan waits for the network before each Kafka client starts."""

from types import SimpleNamespace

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

    async def wait_for_brokers(hosts, deadline):
        log.append(f"probe {','.join(hosts)}")
        return True

    monkeypatch.setattr(main, "wait_for_brokers", wait_for_brokers)
    yield log
    main.get_settings.cache_clear()


async def test_each_client_starts_after_a_probe_of_the_brokers(events):
    async with main.lifespan(main.app):
        pass
    assert events == ["probe b1:9093,b2:9093", "producer.start", "probe b1:9093,b2:9093", "consumer.start"]
