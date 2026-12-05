import asyncio
import time

import aiokafka.client
import pytest
from aiokafka import AIOKafkaClient
from aiokafka.errors import KafkaConnectionError

from kafka import startup
from kafka.startup import BrokerGate, connect_with_retry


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
        self.started: list[float] = []
        self.open = 0
        self.peak = 0

    async def dial(self, host: str, port: int) -> None:
        self.dials.append((host, port))
        self.started.append(time.monotonic())
        self.open += 1
        self.peak = max(self.peak, self.open)
        try:
            if host in self.unreachable or time.monotonic() < self.opens_at:
                await asyncio.sleep(3600)
        finally:
            self.open -= 1


def gate(net: DroppedSyns, timeout: float = 0.05, backoff=(0.01, 0.02, 0.04)) -> BrokerGate:
    return BrokerGate(net.dial, timeout, backoff)


def test_the_defaults_are_pinned():
    assert startup.RETRY_SECONDS == 2.0
    assert startup.BUDGET_SECONDS == 150.0
    assert startup.PROBE_TIMEOUT_SECONDS == 1.0
    assert startup.PROBE_BACKOFF_SECONDS == (0.5, 1.0, 2.0, 4.0)
    assert BrokerGate()._timeout == startup.PROBE_TIMEOUT_SECONDS
    assert BrokerGate()._backoff == startup.PROBE_BACKOFF_SECONDS


async def test_the_probe_answers_at_once_when_the_network_is_up():
    net = DroppedSyns(0)
    assert await gate(net).wait_for_brokers(["b1:9093"], time.monotonic() + 5)
    assert net.dials == [("b1", 9093)]


async def test_the_probe_lands_just_after_the_network_is_ready_not_on_a_retransmit():
    net = DroppedSyns(0.3)
    started = time.monotonic()
    async with asyncio.timeout(5):
        assert await gate(net).wait_for_brokers(["b1:9093"], started + 5)
    assert 0.3 <= time.monotonic() - started < 0.3 + 0.05 + 0.04 + 0.15
    assert len(net.dials) >= 4


async def test_the_probe_is_satisfied_by_any_one_broker():
    net = DroppedSyns(0, unreachable=("b1",))
    assert await gate(net).wait_for_brokers(["b1:9093", "b2:9093"], time.monotonic() + 5)
    assert ("b2", 9093) in net.dials


async def test_the_probe_gives_up_at_the_deadline_without_raising():
    net = DroppedSyns(3600)
    started = time.monotonic()
    assert not await gate(net).wait_for_brokers(["b1:9093"], started + 0.2)
    assert time.monotonic() - started < 0.5
    assert net.open == 0


async def test_a_broker_without_a_port_gets_the_kafka_port():
    net = DroppedSyns(0)
    await gate(net).wait_for_brokers(["b1"], time.monotonic() + 5)
    assert net.dials == [("b1", 9092)]


async def test_an_answered_broker_is_not_probed_again():
    net = DroppedSyns(0)
    g = gate(net)
    for _ in range(3):
        assert await g.wait_for_brokers(["b1:9093"], time.monotonic() + 5)
    assert net.dials == [("b1", 9093)]


async def test_only_one_probe_per_host_is_outstanding():
    net = DroppedSyns(3600)
    g = gate(net)
    deadline = time.monotonic() + 0.3
    await asyncio.gather(*(g.reach("b1", 9093, deadline) for _ in range(6)), g.reach("b2", 9093, deadline))
    assert net.peak == 2  # one per host, b1's six callers share it
    per_host = {h: sum(1 for d in net.dials if d[0] == h) for h in ("b1", "b2")}
    assert per_host["b1"] == per_host["b2"]


async def test_a_failed_probe_backs_off_before_the_next_one():
    timeout, backoff = 0.03, (0.05, 0.1, 0.2)
    net = DroppedSyns(3600)
    await BrokerGate(net.dial, timeout, backoff).reach("b1", 9093, time.monotonic() + 0.9)
    gaps = [b - a for a, b in zip(net.started, net.started[1:], strict=False)]
    assert len(gaps) >= 3
    for gap, wait in zip(gaps, (0.05, 0.1, 0.2, 0.2, 0.2), strict=False):
        assert gap >= timeout + wait - 0.005, gaps


async def test_unanswered_probes_use_at_most_eight_ports_per_host_in_the_first_thirty_seconds():
    # The production constants at a tenth of the clock: 30 s becomes 3 s.
    scale = 0.1
    net = DroppedSyns(3600)
    g = BrokerGate(net.dial, startup.PROBE_TIMEOUT_SECONDS * scale, tuple(b * scale for b in startup.PROBE_BACKOFF_SECONDS))
    begin = time.monotonic()
    await g.reach("b1", 9093, begin + 30 * scale)
    in_window = [t for t in net.started if t - begin < 30 * scale]
    assert 6 <= len(in_window) <= 8, [round(t - begin, 2) for t in net.started]


async def test_a_dead_network_is_not_probed_at_a_fixed_rate():
    net = DroppedSyns(3600)
    await gate(net, timeout=0.02, backoff=(0.1,)).reach("b1", 9093, time.monotonic() + 0.5)
    assert len(net.dials) <= 5


class Connects:
    """The real aiokafka connect, scripted: each call pops an outcome."""

    def __init__(self, *outcomes):
        self.outcomes = list(outcomes)
        self.calls: list[tuple[str, int]] = []
        self.started: list[float] = []

    async def __call__(self, host, port, **kwargs):
        self.calls.append((host, port))
        self.started.append(time.monotonic())
        outcome = self.outcomes.pop(0) if self.outcomes else "conn"
        if isinstance(outcome, Exception):
            raise outcome
        return outcome


async def test_a_gated_connect_probes_a_host_once_and_then_connects():
    net, real = DroppedSyns(0), Connects("c1", "c2")
    create = gate(net).create_conn(real)
    assert await create("b1", 9093, request_timeout_ms=1000) == "c1"
    assert await create("b1", 9093, request_timeout_ms=1000) == "c2"
    assert net.dials == [("b1", 9093)]
    assert real.calls == [("b1", 9093), ("b1", 9093)]


async def test_a_gated_connect_to_an_unanswering_host_raises_kafka_connection_error_without_connecting():
    net, real = DroppedSyns(3600), Connects()
    started = time.monotonic()
    with pytest.raises(KafkaConnectionError):
        await gate(net).create_conn(real)("b1", 9093, request_timeout_ms=200)
    assert time.monotonic() - started < 0.5
    assert real.calls == []


async def test_a_failed_connect_backs_off_the_next_one_and_a_success_clears_it():
    net = DroppedSyns(0)
    real = Connects(KafkaConnectionError("reset"), "c1", KafkaConnectionError("reset"), "c2")
    g = BrokerGate(net.dial, 0.05, (0.15, 0.6))
    create = g.create_conn(real)
    with pytest.raises(KafkaConnectionError):
        await create("b1", 9093, request_timeout_ms=5000)
    assert await create("b1", 9093, request_timeout_ms=5000) == "c1"
    assert real.started[1] - real.started[0] >= 0.15 - 0.005
    with pytest.raises(KafkaConnectionError):
        await create("b1", 9093, request_timeout_ms=5000)
    assert await create("b1", 9093, request_timeout_ms=5000) == "c2"
    # the first failure after a success waits the first step again, not the second
    assert 0.15 - 0.005 <= real.started[3] - real.started[2] < 0.5


async def test_connects_to_one_host_never_overlap_across_clients():
    net = DroppedSyns(0)
    live = peak = 0

    async def slow(host, port, **kwargs):
        nonlocal live, peak
        live += 1
        peak = max(peak, live)
        await asyncio.sleep(0.02)
        live -= 1
        return "conn"

    create = gate(net).create_conn(slow)
    await asyncio.gather(*(create("b1", 9093, request_timeout_ms=5000) for _ in range(4)))
    assert peak == 1


async def test_a_connect_that_times_out_is_probed_again_before_the_next_connect():
    net = DroppedSyns(0)
    real = Connects(TimeoutError(), "c1")
    create = BrokerGate(net.dial, 0.05, (0.01,)).create_conn(real)
    with pytest.raises(TimeoutError):
        await create("b1", 9093, request_timeout_ms=5000)
    assert await create("b1", 9093, request_timeout_ms=5000) == "c1"
    assert net.dials == [("b1", 9093), ("b1", 9093)]


async def test_a_connect_that_fails_fast_is_not_probed_again():
    net = DroppedSyns(0)
    real = Connects(KafkaConnectionError("refused"), "c1")
    create = BrokerGate(net.dial, 0.05, (0.01,)).create_conn(real)
    with pytest.raises(KafkaConnectionError):
        await create("b1", 9093, request_timeout_ms=5000)
    assert await create("b1", 9093, request_timeout_ms=5000) == "c1"
    assert net.dials == [("b1", 9093)]


async def test_install_routes_the_connects_of_an_aiokafka_client_through_the_gate():
    net, real = DroppedSyns(3600), Connects()
    original = aiokafka.client.create_conn
    aiokafka.client.create_conn = real
    restore = gate(net).install()
    try:
        assert aiokafka.client.create_conn is not real
        client = AIOKafkaClient(bootstrap_servers=["b1:9093"], request_timeout_ms=200)
        with pytest.raises(KafkaConnectionError):
            await client.bootstrap()
        assert net.dials and real.calls == []  # the probe never answered, so aiokafka's own connect never ran
    finally:
        restore()
        aiokafka.client.create_conn = original
    assert aiokafka.client.create_conn is original


async def test_a_reachable_broker_that_is_not_kafka_is_probed_once_and_then_backed_off():
    server = await asyncio.start_server(lambda r, w: w.close(), "127.0.0.1", 0)
    port = server.sockets[0].getsockname()[1]
    g = BrokerGate(timeout=0.2, backoff=(0.05, 0.1))
    restore = g.install()
    try:
        client = AIOKafkaClient(bootstrap_servers=[f"127.0.0.1:{port}"], request_timeout_ms=2000)
        with pytest.raises(KafkaConnectionError):
            await client.bootstrap()  # aiokafka's own connect runs: the probe answered, the handshake does not
        host = g._hosts[("127.0.0.1", port)]
        assert host.reached and host.failures == 1 and host.next_at > time.monotonic() - 1
        assert g.attempts == 2  # one probe, one real connect
        await client.close()
    finally:
        restore()
        server.close()


async def test_restore_puts_back_the_connect_it_replaced():
    original = aiokafka.client.create_conn
    restore = BrokerGate().install()
    assert aiokafka.client.create_conn is not original
    restore()
    assert aiokafka.client.create_conn is original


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
