"""The bus on BUS_DRIVER=pubsub: results and dead letters publish to Pub/Sub, requests are pulled from TRYON_PUBSUB_SUBSCRIPTION.

PubSubProducer: the envelope of every result is the Kafka one, unchanged, published to <prefix>-results with the attributes `type`, `request_id` (left out
when empty), `schema_version` and `product`, and the Kafka key as ordering key. A dead letter keeps today's record `{original, error_type, detail, attempts, at}`
and goes to <prefix>-dead-letter with a `reason` attribute (the record's error type) in place of the apparule.tryon.dead_letter topic.

PubSubConsumer: streaming pull with flow control of `concurrency` messages (1 unless the drape job runs garments side by side: what the Kafka pipeline runs at
once), and the client extends each message's lease for as long as its handler runs (a job may take up to TRYON_JOB_TIMEOUT, retried). A message is acknowledged
where the Kafka consumer commits (the dispatcher returned) and nacked when the work crashed or was cut off by a shutdown, so another worker takes it at once.
The pull loop starts at boot and again on the doorbell push (POST /internal/pubsub/doorbell, worker/health.py); the worker leaves after TRYON_IDLE_EXIT quiet
seconds, as it does on Kafka. The runtime service account is the identity (ADC); PUBSUB_EMULATOR_HOST points the clients at an emulator.
"""

from __future__ import annotations

import asyncio
import contextlib
import json
import logging
import threading
import time
from concurrent.futures import ThreadPoolExecutor

from google.cloud import pubsub_v1
from google.cloud.pubsub_v1.subscriber.scheduler import ThreadScheduler

from .config import Config
from .contract import Contract
from .dispatcher import Dispatcher
from .envelope import event_of, wrap
from .idle import Activity
from .ports import ObjectStore, Producer
from .topics import TOPIC_FOR

log = logging.getLogger("tryon.worker")

PRODUCT = "apparule"
# Longest a publish waits for its result; the client retries a failed publish itself, this only bounds a stuck one.
PUBLISH_SECONDS = 45.0
# A pull loop that ended on its own (a refused subscription, a lost stream) is started again this often.
SUPERVISE_SECONDS = 30.0


class PubSubProducer(Producer):
    """Same surface as EnvelopeProducer (+ start/stop). send and dead_letter return once Pub/Sub has acknowledged the message."""

    def __init__(self, config: Config, contract: Contract, store: ObjectStore, client: pubsub_v1.PublisherClient | None = None):
        self._project = config.pubsub_project
        self._prefix = config.pubsub_topic_prefix.strip()
        self._storage_prefix = config.storage_prefix.strip("/")
        self._contract, self._store, self._client = contract, store, client

    async def start(self) -> None:
        """Builds the client (no network call is made until the first publish)."""
        if self._client is None:
            self._client = pubsub_v1.PublisherClient(publisher_options=pubsub_v1.types.PublisherOptions(enable_message_ordering=True))
        log.info("pubsub publisher ready", extra={"project": self._project, "topic_prefix": self._prefix})

    async def stop(self) -> None:
        if self._client is not None:
            await asyncio.to_thread(self._client.stop)  # flushes what is still batched
            self._client = None

    async def _publish(self, topic_id: str, key: str, body: bytes, attributes: dict[str, str]) -> None:
        if self._client is None:
            raise RuntimeError("pubsub publisher is not started")
        topic = self._client.topic_path(self._project, topic_id)
        try:
            future = self._client.publish(topic, body, ordering_key=key, **attributes)
            await asyncio.wait_for(asyncio.wrap_future(future), PUBLISH_SECONDS)
        except Exception:
            # A failed ordered publish pauses its key until resumed; the caller retries.
            if key:
                with contextlib.suppress(RuntimeError):
                    self._client.resume_publish(topic, key)
            raise

    async def send(self, event: str, key: str, data: dict, request_id: str | None = None) -> None:
        message = await wrap(event, data, self._contract, self._store, self._storage_prefix, request_id)
        attributes = {"type": event, "schema_version": str(message["version"]), "product": PRODUCT}
        if message.get("request_id"):
            attributes["request_id"] = message["request_id"]
        await self._publish(f"{self._prefix}-results", key, json.dumps(message, separators=(",", ":")).encode(), attributes)

    async def dead_letter(self, key: str, value: dict) -> None:
        attributes = {"reason": str(value.get("error_type") or "unknown"), "product": PRODUCT}
        original = value.get("original")
        if isinstance(original, dict):
            if isinstance(original.get("type"), str):
                attributes["original_type"] = original["type"]
            if isinstance(original.get("request_id"), str) and original["request_id"]:
                attributes["request_id"] = original["request_id"]
        await self._publish(f"{self._prefix}-dead-letter", key, json.dumps(value, separators=(",", ":")).encode(), attributes)


def _decode(data: bytes) -> object:
    """JSON, or None for anything else."""
    try:
        return json.loads(data.decode())
    except (UnicodeDecodeError, ValueError):
        return None


class PubSubConsumer:
    """Pulls TRYON_PUBSUB_SUBSCRIPTION and hands each message to the dispatcher, on the event loop `start` runs in."""

    def __init__(self, config: Config, dispatcher: Dispatcher, activity: Activity | None = None, concurrency: int = 1, subscriber: pubsub_v1.SubscriberClient | None = None):
        self._config = config
        self._dispatcher = dispatcher
        self.activity = activity or Activity()
        self._concurrency = max(1, concurrency)
        self._subscriber = subscriber
        self._path = f"projects/{config.pubsub_project}/subscriptions/{config.pubsub_subscription_id}"
        self._lock = threading.Lock()
        self._future = None
        self._loop: asyncio.AbstractEventLoop | None = None
        self._serial = asyncio.Lock()  # records that may not run beside others take this turn by turn
        self._tasks: set[asyncio.Task] = set()
        self._supervisor: asyncio.Task | None = None
        self.running = False
        self._stopping = False

    async def start(self) -> None:
        self._loop = asyncio.get_running_loop()
        self.ensure_running()
        self._supervisor = asyncio.create_task(self._supervise(), name="pubsub-supervisor")

    def ensure_running(self) -> bool:
        """Starts the streaming pull when it is not running (boot, doorbell, supervisor); answers whether it started one. Safe to call from any thread."""
        with self._lock:
            if self._stopping:  # leaving: refuse, so a doorbell answers 503 and Pub/Sub rings a fresh instance
                raise RuntimeError("pull loop is stopping")
            if self._loop is None:  # a doorbell before start(): start() runs the loop itself
                return False
            if self._future is not None and not self._future.done():
                return False
            if self._subscriber is None:
                self._subscriber = pubsub_v1.SubscriberClient()
            self._future = self._subscriber.subscribe(
                self._path,
                callback=self._callback,
                flow_control=pubsub_v1.types.FlowControl(max_messages=self._concurrency, max_bytes=64 << 20, max_lease_duration=self._config.max_lease_seconds),
                scheduler=ThreadScheduler(ThreadPoolExecutor(max_workers=self._concurrency, thread_name_prefix="tryon-pull")),
            )
            self._future.add_done_callback(self._ended)
            self.running = True
        log.info("pull loop started", extra={"subscription": self._config.pubsub_subscription_id, "flow_control": self._concurrency})
        return True

    def _ended(self, future) -> None:
        self.running = False
        try:
            future.result()
        except Exception as exc:  # noqa: BLE001  a cancelled future (stop) is not an error
            log.error("pull loop ended", extra={"subscription": self._config.pubsub_subscription_id, "error": type(exc).__name__})

    async def _supervise(self) -> None:
        while True:
            await asyncio.sleep(SUPERVISE_SECONDS)
            if self._stopping:
                return
            try:
                self.ensure_running()
            except Exception as exc:  # noqa: BLE001  tried again next round
                log.error("pull loop could not start", extra={"error": type(exc).__name__})

    def begin_stop(self) -> None:
        """Marks the worker as leaving: from now on ensure_running refuses (doorbells answer 503). Safe from any thread."""
        with self._lock:
            self._stopping = True

    async def stop(self) -> None:
        self.begin_stop()
        self.running = False
        if self._supervisor:
            self._supervisor.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._supervisor
        for task in list(self._tasks):  # cut off in-flight work: its messages are nacked and another worker takes them
            task.cancel()
        await asyncio.gather(*self._tasks, return_exceptions=True)
        future, self._future = self._future, None
        if future is not None:
            future.cancel()
            with contextlib.suppress(Exception):
                await asyncio.to_thread(future.result, 10)
        if self._subscriber is not None:
            await asyncio.to_thread(self._subscriber.close)

    async def caught_up(self) -> bool:
        return not self.activity.busy

    async def has_lag(self) -> bool:
        """Messages that wait come to the pull at once, and a new one rings the doorbell: nothing to wait for."""
        return False

    def _callback(self, message) -> None:
        """Runs on a pull thread, which waits for the handler (the client keeps extending the lease meanwhile)."""
        try:
            handled = asyncio.run_coroutine_threadsafe(self._process(message), self._loop).result()
        except BaseException:  # noqa: BLE001  cancelled by a shutdown, or the loop is gone: another worker takes the message
            handled = False
        if handled:
            message.ack()
        else:
            message.nack()

    async def _process(self, message) -> bool:
        """True when the message may be acknowledged: everywhere the Kafka consumer commits."""
        value = _decode(message.data)
        topic = TOPIC_FOR.get(event_of(value) or "", self._config.request_topic)
        task = asyncio.current_task()
        self._tasks.add(task)
        try:
            with self.activity.working():
                if self._dispatcher.concurrent(value):
                    await self._dispatcher.handle(topic, value)
                else:
                    async with self._serial:
                        await self._dispatcher.handle(topic, value)
            return True
        except asyncio.CancelledError:
            log.warning("message cut off; not acknowledged", extra={"message_id": message.message_id})
            raise
        except Exception:  # noqa: BLE001  the dispatcher answers its own failures; anything else is a crash
            log.exception("message crashed; not acknowledged", extra={"message_id": message.message_id})
            return False
        finally:
            self._tasks.discard(task)


DOORBELL_SETTLE = 15.0  # seconds the worker must stay idle, continuously, before a held doorbell answers 204: covers a cold stream's first lease and
# the ack-to-next-delivery gap between two back-to-back drapes, when "not busy" does not yet mean "nothing to do"
DOORBELL_HOLDERS = 2  # doorbells that hold at once; more would only take Cloud Run request slots (80) that /v1/fit needs


class _Holders:
    def __init__(self, limit: int):
        self._limit = limit
        self._lock = threading.Lock()
        self._open = 0
        self.rung = 0  # every doorbell counts it, held or not: a holder restarts its settle on any new ring

    def ring(self) -> None:
        with self._lock:
            self.rung += 1

    @contextlib.contextmanager
    def take(self):
        """Yields whether this doorbell holds: True for the first `limit` at once, False for the rest (they ring and answer at once)."""
        with self._lock:
            held = self._open < self._limit
            if held:
                self._open += 1
        try:
            yield held
        finally:
            if held:
                with self._lock:
                    self._open -= 1


HOLDERS = _Holders(DOORBELL_HOLDERS)


def ring(consumer, activity, stop, hold: float, settle: float = DOORBELL_SETTLE, poll: float = 2.0, clock=time.monotonic, sleep=time.sleep, holders: _Holders = HOLDERS) -> None:
    """One doorbell push: (re)starts the pull loop, then keeps the push open until the worker has been idle for `settle` seconds in a row, up to `hold`.

    An open request is what keeps Cloud Run from retiring the instance mid-drape (the Kafka path pings api/common for this; on Pub/Sub nothing else
    calls the worker while it works). Raises, so the push answers 503 and Pub/Sub rings again, when the worker is leaving (checked last, so a SIGTERM
    that ends a drape never turns into a 204) or is still not settled after `hold`. Only `DOORBELL_HOLDERS` doorbells hold at once; the rest ring and
    return, because the holders already keep a request open."""
    if stop.is_set():  # leaving (idle exit or SIGTERM): Pub/Sub rings again and a fresh instance pulls
        raise RuntimeError("worker is stopping")
    holders.ring()
    with holders.take() as held, activity.holding():
        consumer.ensure_running()
        if not held:
            return
        deadline = clock() + hold
        idle_since = None
        seen = holders.rung
        while True:
            if stop.is_set():
                raise RuntimeError("worker is stopping")
            now = clock()
            if activity.busy or holders.rung != seen:  # working, or a doorbell this one answered for rang meanwhile: its message may not be leased yet
                seen = holders.rung
                idle_since = None
            elif idle_since is None:
                idle_since = now
            elif now - idle_since >= settle:
                break
            if now >= deadline:
                raise RuntimeError("still working; ring again")
            sleep(poll)
        if stop.is_set():
            raise RuntimeError("worker is stopping")
