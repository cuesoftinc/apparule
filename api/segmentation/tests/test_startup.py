import asyncio
import time

import pytest
from aiokafka.errors import KafkaConnectionError

from kafka.startup import connect_with_retry, wait_for_brokers


class Flaky:
    def __init__(self, failures: int, error: Exception | None = None):
        self.failures = failures
        self.error = error or KafkaConnectionError("away")
        self.calls = 0

    async def start(self) -> None:
        self.calls += 1
        if self.calls <= self.failures:
            raise self.error


async def test_it_retries_until_kafka_answers():
    flaky = Flaky(failures=2)
    await connect_with_retry("producer", flaky.start, time.monotonic() + 60, interval=0)
    assert flaky.calls == 3


async def test_it_gives_up_once_the_deadline_passes():
    flaky = Flaky(failures=100)
    with pytest.raises(KafkaConnectionError):
        await connect_with_retry("producer", flaky.start, time.monotonic() + 0.05, interval=0.02)
    assert 1 <= flaky.calls < 100


async def test_other_errors_are_not_retried():
    flaky = Flaky(failures=1, error=ValueError("bad config"))
    with pytest.raises(ValueError):
        await connect_with_retry("producer", flaky.start, time.monotonic() + 60, interval=0)
    assert flaky.calls == 1


class DroppedSyns:
    """A broker whose SYNs are dropped until `ready_after` seconds: a connect hangs, then times out."""

    def __init__(self, ready_after: float, unreachable: tuple[str, ...] = ()):
        self.opens_at = time.monotonic() + ready_after
        self.unreachable = unreachable
        self.dials: list[tuple[str, int]] = []

    async def dial(self, host: str, port: int) -> None:
        self.dials.append((host, port))
        if host in self.unreachable or time.monotonic() < self.opens_at:
            await asyncio.sleep(3600)


async def test_the_probe_answers_at_once_when_the_network_is_up():
    net = DroppedSyns(0)
    assert await wait_for_brokers(["b1:9093"], time.monotonic() + 5, net.dial, timeout=0.05, interval=0.01)
    assert net.dials == [("b1", 9093)]


async def test_the_probe_lands_just_after_the_network_is_ready_not_on_a_retransmit():
    net = DroppedSyns(0.3)
    started = time.monotonic()
    async with asyncio.timeout(5):
        assert await wait_for_brokers(["b1:9093"], started + 5, net.dial, timeout=0.05, interval=0.02)
    assert 0.3 <= time.monotonic() - started < 0.3 + 0.05 + 0.02 + 0.15
    assert len(net.dials) >= 4


async def test_the_probe_is_satisfied_by_any_one_broker():
    net = DroppedSyns(0, unreachable=("b1",))
    assert await wait_for_brokers(["b1:9093", "b2:9093"], time.monotonic() + 5, net.dial, timeout=0.05, interval=0.01)
    assert ("b2", 9093) in net.dials


async def test_the_probe_gives_up_at_the_deadline_without_raising():
    net = DroppedSyns(3600)
    started = time.monotonic()
    assert not await wait_for_brokers(["b1:9093"], started + 0.2, net.dial, timeout=0.05, interval=0.02)
    assert time.monotonic() - started < 0.5


async def test_a_broker_without_a_port_gets_the_kafka_port():
    net = DroppedSyns(0)
    await wait_for_brokers(["b1"], time.monotonic() + 5, net.dial, timeout=0.05, interval=0.01)
    assert net.dials == [("b1", 9092)]


async def test_every_connect_attempt_waits_for_the_network_first():
    events: list[str] = []

    async def ready(deadline: float) -> bool:
        events.append("ready")
        return True

    async def start() -> None:
        events.append("start")
        if events.count("start") < 3:
            raise KafkaConnectionError("away")

    await connect_with_retry("producer", start, time.monotonic() + 60, interval=0, ready=ready)
    assert events == ["ready", "start"] * 3
