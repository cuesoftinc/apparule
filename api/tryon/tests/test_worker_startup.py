import asyncio
import errno
import logging
import socket
import time
from types import SimpleNamespace

import aiokafka.client
import aiokafka.conn
import pytest
from aiokafka import AIOKafkaClient
from aiokafka.errors import KafkaConnectionError
from bounded import VirtualClockLoop, hard_timeout

from worker import startup
from worker.startup import BrokerGate, connect_with_retry


class Flaky:
    def __init__(self, failures: int, error: Exception | None = None):
        self.failures = failures
        self.error = error or KafkaConnectionError("away")
        self.calls = 0

    async def start(self) -> None:
        self.calls += 1
        if self.calls <= self.failures:
            raise self.error


@hard_timeout
async def test_it_retries_until_kafka_answers():
    flaky = Flaky(failures=2)
    await connect_with_retry("producer", flaky.start, time.monotonic() + 60, interval=0)
    assert flaky.calls == 3


@hard_timeout
async def test_it_gives_up_once_the_deadline_passes():
    flaky = Flaky(failures=100)
    with pytest.raises(KafkaConnectionError):
        await connect_with_retry("producer", flaky.start, time.monotonic() + 0.05, interval=0.02)
    assert 1 <= flaky.calls < 100


@hard_timeout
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
    assert startup.CONNECT_TIMEOUT_SECONDS == (2.0, 4.0, 8.0)
    assert BrokerGate()._timeout == startup.PROBE_TIMEOUT_SECONDS
    assert BrokerGate()._backoff == startup.PROBE_BACKOFF_SECONDS
    assert BrokerGate()._connect_timeout == startup.CONNECT_TIMEOUT_SECONDS


@hard_timeout
async def test_the_probe_answers_at_once_when_the_network_is_up():
    net = DroppedSyns(0)
    assert await gate(net).wait_for_brokers(["b1:9093"], time.monotonic() + 5)
    assert net.dials == [("b1", 9093)]


@hard_timeout
async def test_the_probe_lands_just_after_the_network_is_ready_not_on_a_retransmit():
    net = DroppedSyns(0.3)
    started = time.monotonic()
    async with asyncio.timeout(5):
        assert await gate(net).wait_for_brokers(["b1:9093"], started + 5)
    assert 0.3 <= time.monotonic() - started < 0.3 + 0.05 + 0.04 + 0.15
    assert len(net.dials) >= 4


@hard_timeout
async def test_the_probe_is_satisfied_by_any_one_broker():
    net = DroppedSyns(0, unreachable=("b1",))
    assert await gate(net).wait_for_brokers(["b1:9093", "b2:9093"], time.monotonic() + 5)
    assert ("b2", 9093) in net.dials


@hard_timeout
async def test_the_probe_gives_up_at_the_deadline_without_raising():
    net = DroppedSyns(3600)
    started = time.monotonic()
    assert not await gate(net).wait_for_brokers(["b1:9093"], started + 0.2)
    assert time.monotonic() - started < 0.5
    assert net.open == 0


@hard_timeout
async def test_a_broker_without_a_port_gets_the_kafka_port():
    net = DroppedSyns(0)
    await gate(net).wait_for_brokers(["b1"], time.monotonic() + 5)
    assert net.dials == [("b1", 9092)]


@hard_timeout
async def test_an_answered_broker_is_not_probed_again():
    net = DroppedSyns(0)
    g = gate(net)
    for _ in range(3):
        assert await g.wait_for_brokers(["b1:9093"], time.monotonic() + 5)
    assert net.dials == [("b1", 9093)]


@hard_timeout
async def test_only_one_probe_per_host_is_outstanding():
    net = DroppedSyns(3600)
    g = gate(net)
    deadline = time.monotonic() + 0.3
    await asyncio.gather(*(g.reach("b1", 9093, deadline) for _ in range(6)), g.reach("b2", 9093, deadline))
    assert net.peak == 2  # one per host, b1's six callers share it
    per_host = {h: sum(1 for d in net.dials if d[0] == h) for h in ("b1", "b2")}
    assert per_host["b1"] == per_host["b2"]


@hard_timeout
async def test_a_failed_probe_backs_off_before_the_next_one():
    timeout, backoff = 0.03, (0.05, 0.1, 0.2)
    net = DroppedSyns(3600)
    await BrokerGate(net.dial, timeout, backoff).reach("b1", 9093, time.monotonic() + 0.9)
    gaps = [b - a for a, b in zip(net.started, net.started[1:], strict=False)]
    assert len(gaps) >= 3
    for gap, wait in zip(gaps, (0.05, 0.1, 0.2, 0.2, 0.2), strict=False):
        assert gap >= timeout + wait - 0.005, gaps


def test_unanswered_probes_use_eight_ports_in_the_first_thirty_seconds_and_six_in_each_thirty_after(monkeypatch):
    # The production constants on a virtual clock: a minute and a half passes in no time and the attempts land exactly.
    started: list[float] = []

    with asyncio.Runner(loop_factory=VirtualClockLoop) as runner:
        loop = runner.get_loop()
        monkeypatch.setattr(startup, "time", SimpleNamespace(monotonic=loop.time))

        async def dial(host: str, port: int) -> None:
            started.append(loop.time())
            await asyncio.sleep(3600)

        async def probe() -> bool:
            async with asyncio.timeout(300):
                return await BrokerGate(dial).reach("b1", 9093, 90.0)

        assert not runner.run(probe())
    assert started[:8] == [0.0, 1.5, 3.5, 6.5, 11.5, 16.5, 21.5, 26.5]
    assert [sum(1 for t in started if lo <= t < lo + 30) for lo in (0, 30, 60)] == [8, 6, 6]


@hard_timeout
async def test_a_dead_network_is_not_probed_at_a_fixed_rate():
    net = DroppedSyns(3600)
    await gate(net, timeout=0.02, backoff=(0.1,)).reach("b1", 9093, time.monotonic() + 0.5)
    assert len(net.dials) <= 5


class Connects:
    """The real aiokafka connect, scripted: each call pops an outcome; "hang" is a connect whose SYNs are all lost."""

    def __init__(self, *outcomes):
        self.outcomes = list(outcomes)
        self.calls: list[tuple[str, int]] = []
        self.started: list[float] = []

    async def __call__(self, host, port, **kwargs):
        self.calls.append((host, port))
        self.started.append(time.monotonic())
        outcome = self.outcomes.pop(0) if self.outcomes else "conn"
        if outcome == "hang":
            await asyncio.sleep(3600)
        if isinstance(outcome, Exception):
            raise outcome
        return outcome


@hard_timeout
async def test_a_gated_connect_probes_a_host_once_and_then_connects():
    net, real = DroppedSyns(0), Connects("c1", "c2")
    create = gate(net).create_conn(real)
    assert await create("b1", 9093, request_timeout_ms=1000) == "c1"
    assert await create("b1", 9093, request_timeout_ms=1000) == "c2"
    assert net.dials == [("b1", 9093)]
    assert real.calls == [("b1", 9093), ("b1", 9093)]


@hard_timeout
async def test_a_gated_connect_to_an_unanswering_host_raises_kafka_connection_error_without_connecting():
    net, real = DroppedSyns(3600), Connects()
    started = time.monotonic()
    with pytest.raises(KafkaConnectionError, match=r": b1:9093 did not answer$"):
        await gate(net).create_conn(real)("b1", 9093, request_timeout_ms=200)
    assert time.monotonic() - started < 0.5
    assert real.calls == []


@hard_timeout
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


@hard_timeout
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


@hard_timeout
async def test_a_connect_that_times_out_is_redialled_in_the_same_call_without_another_probe(caplog):
    net = DroppedSyns(0)
    real = Connects(TimeoutError(), "c1")
    create = BrokerGate(net.dial, 0.05, (0.01,)).create_conn(real)
    with caplog.at_level(logging.INFO, logger=startup.__name__):
        assert await create("b1", 9093, request_timeout_ms=5000) == "c1"
    assert net.dials == [("b1", 9093)]  # an answered probe holds a NAT port for 120 s: one per host is enough
    assert real.calls == [("b1", 9093), ("b1", 9093)]
    [line] = [r for r in caplog.records if r.getMessage() == "kafka connect redialled"]
    assert line.broker == "b1:9093" and line.lost == 1


@hard_timeout
async def test_a_connect_whose_syn_is_lost_after_the_probe_answered_is_abandoned_and_redialled():
    net = DroppedSyns(0)
    real = Connects("hang", "c1")
    g = BrokerGate(net.dial, 0.05, (0.01,), connect_timeout=(0.1,))
    started = time.monotonic()
    async with asyncio.timeout(3):  # without the bound, the first connect waits out request_timeout_ms
        assert await g.create_conn(real)("b1", 9093, request_timeout_ms=60000) == "c1"
    assert time.monotonic() - started < 1
    assert len(real.calls) == 2
    host = g._hosts[("b1", 9093)]
    assert host.reached and host.failures == 0 and host.next_at == 0.0


@hard_timeout
async def test_connects_that_keep_timing_out_raise_once_request_timeout_ms_has_passed():
    net, real = DroppedSyns(0), Connects(*["hang"] * 100)
    g = BrokerGate(net.dial, 0.05, (0.01,), connect_timeout=(0.05,))
    started = time.monotonic()
    with pytest.raises(KafkaConnectionError, match=r": b1:9093 answered a probe 0 s ago, but \d+ connects were lost in 400 ms$"):
        await g.create_conn(real)("b1", 9093, request_timeout_ms=400)
    assert 0.35 <= time.monotonic() - started < 1
    assert 3 <= len(real.calls) < 100


def test_lost_connects_are_redialled_on_the_production_schedule_and_land_once_the_network_carries_them(monkeypatch):
    # The production constants on a virtual clock: every connect started before 20 s loses all its SYNs.
    started: list[float] = []

    with asyncio.Runner(loop_factory=VirtualClockLoop) as runner:
        loop = runner.get_loop()
        monkeypatch.setattr(startup, "time", SimpleNamespace(monotonic=loop.time))

        async def dial(host: str, port: int) -> None:
            return None

        async def real(host, port, **kwargs):
            started.append(loop.time())
            if loop.time() < 20:
                await asyncio.sleep(3600)
            return "conn"

        async def connect():
            async with asyncio.timeout(300):
                return await BrokerGate(dial).create_conn(real)("b1", 9093, request_timeout_ms=40000)

        assert runner.run(connect()) == "conn"
    # 2, 4, 8 and 8 s connects with the 0.5, 1, 2 and 4 s backoff between them; one 40 s connect would have failed.
    assert started == [0.0, 2.5, 7.5, 17.5, 29.5]


def test_after_the_probes_failed_a_lost_connect_is_redialled_on_the_first_backoff_step_not_the_last(monkeypatch):
    # The cold-start path: the network is down for 20 s, the probe answers, then the connects lose their packets.
    dials: list[float] = []
    started: list[float] = []

    with asyncio.Runner(loop_factory=VirtualClockLoop) as runner:
        loop = runner.get_loop()
        monkeypatch.setattr(startup, "time", SimpleNamespace(monotonic=loop.time))

        async def dial(host: str, port: int) -> None:
            dials.append(loop.time())
            if loop.time() < 20:
                await asyncio.sleep(3600)

        async def real(host, port, **kwargs):
            started.append(loop.time())
            if len(started) < 4:
                await asyncio.sleep(3600)
            return "conn"

        async def connect():
            async with asyncio.timeout(300):
                g = BrokerGate(dial)
                assert await g.wait_for_brokers(["b1:9093"], 150.0)
                return await g.create_conn(real)("b1", 9093, request_timeout_ms=40000)

        assert runner.run(connect()) == "conn"
    answered = dials[-1]
    assert dials == [0.0, 1.5, 3.5, 6.5, 11.5, 16.5, 21.5]  # probed once more only when the network answered
    assert [round(t - answered, 1) for t in started] == [0.0, 2.5, 7.5, 17.5]


def test_one_call_whose_connects_are_all_lost_starts_five_connects_and_no_second_probe(monkeypatch):
    # The NAT bound in docs/deployment.md: each lost connect holds a port, an answered probe holds one for 120 s.
    dials: list[float] = []
    started: list[float] = []

    with asyncio.Runner(loop_factory=VirtualClockLoop) as runner:
        loop = runner.get_loop()
        monkeypatch.setattr(startup, "time", SimpleNamespace(monotonic=loop.time))

        async def dial(host: str, port: int) -> None:
            dials.append(loop.time())

        async def real(host, port, **kwargs):
            started.append(loop.time())
            await asyncio.sleep(3600)

        async def connect():
            async with asyncio.timeout(300):
                # the last connect is lost at 37.5 s and the 4 s backoff runs past 40 s: the probe did answer
                with pytest.raises(KafkaConnectionError, match=r": b1:9093 answered a probe 38 s ago, but 5 connects were lost in 40000 ms$"):
                    await BrokerGate(dial).create_conn(real)("b1", 9093, request_timeout_ms=40000)
            return loop.time()

        ended = runner.run(connect())
    assert dials == [0.0]
    assert started == [0.0, 2.5, 7.5, 17.5, 29.5]
    assert 37.5 <= ended <= 40.0


def test_a_lost_connect_is_cut_to_the_time_left_in_request_timeout_ms(monkeypatch):
    # The production constants on a virtual clock with a 3 s request_timeout_ms: the second connect would be given 4 s.
    started: list[float] = []

    with asyncio.Runner(loop_factory=VirtualClockLoop) as runner:
        loop = runner.get_loop()
        monkeypatch.setattr(startup, "time", SimpleNamespace(monotonic=loop.time))

        async def dial(host: str, port: int) -> None:
            return None

        async def real(host, port, **kwargs):
            started.append(loop.time())
            await asyncio.sleep(3600)

        async def connect():
            async with asyncio.timeout(300):
                with pytest.raises(KafkaConnectionError, match=r": b1:9093 answered a probe 3 s ago, but 2 connects were lost in 3000 ms$"):
                    await BrokerGate(dial).create_conn(real)("b1", 9093, request_timeout_ms=3000)
            return loop.time()

        ended = runner.run(connect())
    assert started == [0.0, 2.5]  # lost at 2 s, redialled after the 0.5 s backoff with the 0.5 s left
    assert ended == pytest.approx(3.0)


def test_a_call_that_gives_up_hours_after_the_probe_says_how_long_ago_it_answered(monkeypatch):
    # The gate stays installed for the life of the process: a timeout hours later must not read as a fresh probe.
    with asyncio.Runner(loop_factory=VirtualClockLoop) as runner:
        loop = runner.get_loop()
        monkeypatch.setattr(startup, "time", SimpleNamespace(monotonic=loop.time))
        outcomes = ["conn"]

        async def dial(host: str, port: int) -> None:
            return None

        async def real(host, port, **kwargs):
            if outcomes:
                return outcomes.pop()
            await asyncio.sleep(3600)

        async def connect():
            create = BrokerGate(dial).create_conn(real)
            assert await create("b1", 9093, request_timeout_ms=3000) == "conn"
            await asyncio.sleep(3 * 3600)
            async with asyncio.timeout(300):
                with pytest.raises(KafkaConnectionError, match=r": b1:9093 answered a probe 10803 s ago, but 2 connects were lost in 3000 ms$"):
                    await create("b1", 9093, request_timeout_ms=3000)

        runner.run(connect())


@hard_timeout
async def test_a_backoff_that_outlasts_request_timeout_ms_says_the_probe_answered():
    net = DroppedSyns(0)
    real = Connects(KafkaConnectionError("refused"))
    create = BrokerGate(net.dial, 0.05, (5.0,)).create_conn(real)
    with pytest.raises(KafkaConnectionError, match="refused"):
        await create("b1", 9093, request_timeout_ms=5000)
    with pytest.raises(KafkaConnectionError, match=r": b1:9093 answered a probe 0 s ago, but its backoff outlasts 200 ms$"):
        await create("b1", 9093, request_timeout_ms=200)
    assert len(real.calls) == 1


@hard_timeout
async def test_a_connect_that_fails_fast_is_not_probed_again():
    net = DroppedSyns(0)
    real = Connects(KafkaConnectionError("refused"), "c1")
    create = BrokerGate(net.dial, 0.05, (0.01,)).create_conn(real)
    with pytest.raises(KafkaConnectionError):
        await create("b1", 9093, request_timeout_ms=5000)
    assert await create("b1", 9093, request_timeout_ms=5000) == "c1"
    assert net.dials == [("b1", 9093)]


# What loop.create_connection raises through aiokafka's create_conn: a refused connect and an unresolvable host are
# plain OSErrors that arrive at once; only a lost SYN is a TimeoutError (a subclass of OSError).
FAST_OS_ERRORS = [
    pytest.param(ConnectionRefusedError(errno.ECONNREFUSED, "Connect call failed"), id="refused"),
    pytest.param(socket.gaierror(socket.EAI_NONAME, "Name or service not known"), id="unresolvable"),
    pytest.param(OSError(errno.EHOSTUNREACH, "No route to host"), id="no-route"),
]


@pytest.mark.parametrize("fast", FAST_OS_ERRORS)
@hard_timeout
async def test_an_os_error_that_arrives_at_once_is_not_a_lost_syn(fast):
    net = DroppedSyns(0)
    real = Connects(fast, fast, "c1")
    g = BrokerGate(net.dial, 0.05, (0.15,))
    create = g.create_conn(real)
    with pytest.raises(type(fast)):
        await create("b1", 9093, request_timeout_ms=5000)
    host = g._hosts[("b1", 9093)]
    assert host.reached and host.failures == 1  # the network answered: it stays reached, and the failure backs off
    with pytest.raises(type(fast)):
        await create("b1", 9093, request_timeout_ms=5000)
    assert real.started[1] - real.started[0] >= 0.15 - 0.005
    assert await create("b1", 9093, request_timeout_ms=5000) == "c1"
    assert net.dials == [("b1", 9093)]  # probed once: no failure of this kind costs another probe, or another port


@hard_timeout
async def test_a_connect_to_a_closed_port_through_aiokafka_is_not_a_lost_syn():
    probe = socket.socket()
    probe.bind(("127.0.0.1", 0))
    port = probe.getsockname()[1]
    probe.close()
    net = DroppedSyns(0)
    g = BrokerGate(net.dial, 0.05, (0.01,))
    create = g.create_conn(aiokafka.conn.create_conn)
    with pytest.raises(ConnectionRefusedError):
        await create("127.0.0.1", port, request_timeout_ms=2000)
    host = g._hosts[("127.0.0.1", port)]
    assert host.reached and host.failures == 1
    with pytest.raises(ConnectionRefusedError):
        await create("127.0.0.1", port, request_timeout_ms=2000)
    assert net.dials == [("127.0.0.1", port)]


@hard_timeout
async def test_a_lost_connect_keeps_the_host_reached_and_a_fast_failure_after_it_still_raises_at_once():
    net = DroppedSyns(0)
    real = Connects(TimeoutError(), ConnectionRefusedError(errno.ECONNREFUSED, "refused"), "c1")
    g = BrokerGate(net.dial, 0.05, (0.01,))
    create = g.create_conn(real)
    with pytest.raises(ConnectionRefusedError):  # lost, redialled, then refused at once
        await create("b1", 9093, request_timeout_ms=5000)
    host = g._hosts[("b1", 9093)]
    assert host.reached and host.failures == 2
    assert await create("b1", 9093, request_timeout_ms=5000) == "c1"
    assert net.dials == [("b1", 9093)]


@hard_timeout
async def test_an_answered_probe_clears_the_backoff_its_failed_probes_left():
    net = DroppedSyns(0.2)
    g = BrokerGate(net.dial, 0.02, (0.01, 0.02, 0.04))
    assert await g.wait_for_brokers(["b1:9093"], time.monotonic() + 5)
    host = g._hosts[("b1", 9093)]
    assert len(net.dials) >= 3
    assert host.reached and host.failures == 0 and host.next_at == 0.0


@hard_timeout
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


@hard_timeout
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


@hard_timeout
async def test_restore_puts_back_the_connect_it_replaced():
    original = aiokafka.client.create_conn
    restore = BrokerGate().install()
    assert aiokafka.client.create_conn is not original
    restore()
    assert aiokafka.client.create_conn is original


@hard_timeout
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


class Writer:
    def __init__(self) -> None:
        self.closed = False

    def close(self) -> None:
        self.closed = True


@hard_timeout
async def test_a_probe_closes_the_connection_it_opened(monkeypatch):
    writer = Writer()

    async def open_connection(host, port):
        return object(), writer

    monkeypatch.setattr(asyncio, "open_connection", open_connection)
    await startup._dial("b1", 9093)
    assert writer.closed


@hard_timeout
async def test_the_probes_of_the_other_brokers_are_cancelled_once_one_answers():
    net = DroppedSyns(0, unreachable=("b1",))
    g = BrokerGate(net.dial, 30.0, (0.01,))
    started = time.monotonic()
    assert await g.wait_for_brokers(["b1:9093", "b2:9093"], started + 60)
    assert time.monotonic() - started < 1
    assert net.open == 0  # b1's probe was cancelled, not left running
    slow = g._hosts[("b1", 9093)]
    assert not slow.lock.locked()
    assert slow.failures == 0 and slow.next_at == 0.0  # and a cancelled probe is not a failed one
    assert g.attempts == 2


@hard_timeout
async def test_a_cancelled_probe_leaves_no_backoff_behind():
    net = DroppedSyns(3600)
    g = BrokerGate(net.dial, 30.0, (5.0,))
    task = asyncio.create_task(g.reach("b1", 9093, time.monotonic() + 60))
    await asyncio.sleep(0.05)
    task.cancel()
    with pytest.raises(asyncio.CancelledError):
        await task
    host = g._hosts[("b1", 9093)]
    assert host.failures == 0 and not host.reached and not host.lock.locked()


class Bus:
    """A producer or consumer whose start() fails `failures` times, as aiokafka does while a new instance has no route."""

    def __init__(self, failures: int):
        self.failures = failures
        self.calls = 0

    async def start(self) -> None:
        self.calls += 1
        if self.calls <= self.failures:
            raise KafkaConnectionError("Unable connect to broker")


async def _answered(host: str, port: int) -> None:
    return None


@hard_timeout
async def test_the_worker_waits_for_kafka_instead_of_exiting_on_the_first_failed_connect():
    from worker.__main__ import start_bus

    sender, consumer = Bus(failures=2), Bus(failures=1)
    original = aiokafka.client.create_conn
    restore = await start_bus(SimpleNamespace(kafka_broker_list=["broker:9093"]), sender, consumer, BrokerGate(dial=_answered))
    try:
        assert (sender.calls, consumer.calls) == (3, 2)
        assert aiokafka.client.create_conn is not original
    finally:
        restore()
    assert aiokafka.client.create_conn is original


@hard_timeout
async def test_the_worker_undoes_the_connect_gate_when_kafka_never_answers(monkeypatch):
    from worker.__main__ import start_bus

    monkeypatch.setattr("worker.__main__.BUDGET_SECONDS", 0.05)
    original = aiokafka.client.create_conn
    with pytest.raises(KafkaConnectionError):
        await start_bus(SimpleNamespace(kafka_broker_list=["broker:9093"]), Bus(failures=10**6), Bus(failures=0), BrokerGate(dial=_answered))
    assert aiokafka.client.create_conn is original
