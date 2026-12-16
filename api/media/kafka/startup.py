"""Startup connects that wait for the network instead of exiting, and a bound on the NAT ports they take."""

import asyncio
import logging
import time
from collections.abc import Awaitable, Callable, Sequence

import aiokafka.client
from aiokafka.errors import KafkaConnectionError, KafkaError

log = logging.getLogger(__name__)

# Direct VPC egress can delay a new instance's first connections by a minute or more (Cloud Run docs): a
# dropped SYN is resent after 1, 3, 7, 15, 31 s, and aiokafka waits request_timeout_ms (40 s) for one connect.
# The startup probe allows 240 s; one attempt can run 40 s past the deadline.
RETRY_SECONDS = 2.0
BUDGET_SECONDS = 150.0
# Every fresh connect takes one of the instance's Cloud NAT ports (64 by default), which an unanswered one holds
# for about 30 s. A probe is abandoned after PROBE_TIMEOUT_SECONDS; after the n-th failed attempt on a host the
# next waits PROBE_BACKOFF_SECONDS[n-1] (the last value from then on).
PROBE_TIMEOUT_SECONDS = 1.0
PROBE_BACKOFF_SECONDS = (0.5, 1.0, 2.0, 4.0)
# A probe that answered does not carry the next connect: a fresh connection can still lose its first packets (SYN, TLS
# or SASL), and aiokafka would wait out its retransmits until request_timeout_ms. A real connect is abandoned after
# CONNECT_TIMEOUT_SECONDS[n] (n = connects lost so far in this call, the last value from then on) and dialled again on
# a fresh socket, after the backoff and without another probe, until request_timeout_ms has passed.
CONNECT_TIMEOUT_SECONDS = (2.0, 4.0, 8.0)


async def _dial(host: str, port: int) -> None:
    _, writer = await asyncio.open_connection(host, port)
    writer.close()


def _targets(hosts: Sequence[str]) -> list[tuple[str, int]]:
    out = []
    for entry in hosts:
        host, _, port = entry.rpartition(":")
        out.append((host, int(port)) if host and port.isdigit() else (entry, 9092))
    return out


def _gave_up(host: str, port: int, h: "_Host", lost: int, ms: float) -> KafkaConnectionError:
    if not h.reached:
        return KafkaConnectionError(f"{host}:{port} did not answer")
    probed = f"{host}:{port} answered a probe {time.monotonic() - h.reached_at:.0f} s ago"
    if lost:
        return KafkaConnectionError(f"{probed}, but {lost} connects were lost in {ms:.0f} ms")
    return KafkaConnectionError(f"{probed}, but its backoff outlasts {ms:.0f} ms")


class _Host:
    def __init__(self) -> None:
        self.lock = asyncio.Lock()
        self.reached = False
        self.reached_at = 0.0
        self.failures = 0
        self.next_at = 0.0


class BrokerGate:
    """One probe or connect at a time per host:port, a backoff after every failed attempt (kept across calls until a
    probe answers or a connect lands), and a TCP probe before the first real connect to a host. Per host, the NAT
    ports held (docs/deployment.md): unanswered probes start 8 in the first 30 s (at 0, 1.5, 3.5, 6.5, 11.5, 16.5,
    21.5, 26.5 s) and 6 in each 30 s after; once a probe answered, connects that are lost start at most 5 in one
    request_timeout_ms of 40 s (at 0, 2.5, 7.5, 17.5, 29.5 s); a connect refused at once frees its port, so it costs
    at most 10 attempts in 30 s."""

    def __init__(
        self,
        dial: Callable[[str, int], Awaitable[None]] = _dial,
        timeout: float = PROBE_TIMEOUT_SECONDS,
        backoff: Sequence[float] = PROBE_BACKOFF_SECONDS,
        connect_timeout: Sequence[float] = CONNECT_TIMEOUT_SECONDS,
    ) -> None:
        self._dial = dial
        self._timeout = timeout
        self._backoff = tuple(backoff)
        self._connect_timeout = tuple(connect_timeout)
        self._hosts: dict[tuple[str, int], _Host] = {}
        self.attempts = 0

    def _host(self, host: str, port: int) -> _Host:
        return self._hosts.setdefault((host, port), _Host())

    def _fail(self, h: _Host) -> None:
        h.failures += 1
        h.next_at = time.monotonic() + self._backoff[min(h.failures, len(self._backoff)) - 1]

    async def _reach(self, h: _Host, host: str, port: int, deadline: float) -> bool:
        """With h.lock held: waits out the backoff and probes until the host answers or `deadline` passes."""
        while True:
            wait = max(h.next_at - time.monotonic(), 0.0)
            if time.monotonic() + wait >= deadline:
                return False
            if wait:
                await asyncio.sleep(wait)
            if h.reached:
                return True
            self.attempts += 1
            try:
                await asyncio.wait_for(self._dial(host, port), min(self._timeout, deadline - time.monotonic()))
            except (TimeoutError, OSError):
                self._fail(h)  # a cancelled probe is not a failed one: CancelledError passes through
            else:
                h.reached, h.reached_at = True, time.monotonic()
                h.failures, h.next_at = 0, 0.0  # the network answered: the probes' backoff does not hold back a connect

    async def reach(self, host: str, port: int, deadline: float) -> bool:
        h = self._host(host, port)
        async with h.lock:
            return await self._reach(h, host, port, deadline)

    async def wait_for_brokers(self, hosts: Sequence[str], deadline: float) -> bool:
        """Answers whether one broker was reached before `deadline` (monotonic); False lets the client's own
        connect run (and fail with its own error)."""
        started, attempts = time.monotonic(), self.attempts
        tasks = [asyncio.create_task(self.reach(h, p, deadline)) for h, p in _targets(hosts)]
        reached = False
        try:
            for done in asyncio.as_completed(tasks):
                if await done:
                    reached = True
                    break
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
        extra = {"probes": self.attempts - attempts, "waited_s": round(time.monotonic() - started, 1)}
        if reached:
            log.log(logging.INFO if extra["probes"] <= len(tasks) else logging.WARNING, "kafka network ready", extra=extra)
        else:
            log.warning("kafka network still unreachable", extra=extra)
        return reached

    def create_conn(self, real: Callable[..., Awaitable]) -> Callable[..., Awaitable]:
        """`real` behind the gate; aiokafka connects through create_conn to the bootstrap hosts and every advertised broker.
        A connect that times out is dialled again, after the backoff, until request_timeout_ms has passed; each one is
        cut to the time left. Giving up raises KafkaConnectionError saying whether, and how long ago, the host answered a probe."""

        async def gated(host, port, **kwargs):
            h = self._host(host, port)
            async with h.lock:
                began = time.monotonic()
                ms = kwargs.get("request_timeout_ms", 40000)
                until = began + ms / 1000
                lost = 0
                while True:
                    if not await self._reach(h, host, port, until):
                        raise _gave_up(host, port, h, lost, ms)
                    self.attempts += 1
                    limit = self._connect_timeout[min(lost, len(self._connect_timeout) - 1)]
                    connected = False
                    try:
                        async with asyncio.timeout(min(limit, until - time.monotonic())):
                            conn = await real(host, port, **kwargs)
                        connected = True
                        if lost:
                            log.info("kafka connect redialled", extra={"broker": f"{host}:{port}", "lost": lost, "waited_s": round(time.monotonic() - began, 1)})
                        return conn
                    except TimeoutError as exc:
                        lost += 1  # the probe answered, so the host stays reached: the next attempt is a real connect
                        if time.monotonic() >= until:
                            raise _gave_up(host, port, h, lost, ms) from exc
                    finally:
                        if connected:
                            h.failures, h.next_at = 0, 0.0
                        else:
                            self._fail(h)

        return gated

    def install(self) -> Callable[[], None]:
        """Routes every connect of every aiokafka client in this process through the gate; returns the undo."""
        original = aiokafka.client.create_conn
        aiokafka.client.create_conn = self.create_conn(original)

        def restore() -> None:
            aiokafka.client.create_conn = original

        return restore


async def connect_with_retry(
    name: str,
    start: Callable[[], Awaitable[None]],
    deadline: float,
    interval: float = RETRY_SECONDS,
    ready: Callable[[float], Awaitable[bool]] | None = None,
) -> None:
    """Calls `start` until it lands; re-raises the last error once `deadline` (monotonic) has passed.
    `ready(deadline)` runs before every attempt and waits for the network."""
    while True:
        if ready is not None:
            await ready(deadline)
        try:
            await start()
            return
        except (KafkaError, OSError) as exc:
            if time.monotonic() + interval >= deadline:
                raise
            log.warning("kafka not reachable yet", extra={"client": name, "error": type(exc).__name__})
            await asyncio.sleep(interval)


async def connect_all(
    starts: Sequence[tuple[str, Callable[[], Awaitable[None]]]],
    deadline: float,
    interval: float = RETRY_SECONDS,
    ready: Callable[[float], Awaitable[bool]] | None = None,
) -> None:
    """connect_with_retry for every (name, start) at once. A cold instance connects its producer and its consumer in the
    time of the slower one, not the sum: each is a SASL login and, for the consumer, a group join, and nothing is served
    until both have landed (the app yields after this returns, so /ready and the port wait for it)."""
    await asyncio.gather(*(connect_with_retry(name, start, deadline, interval, ready) for name, start in starts))
