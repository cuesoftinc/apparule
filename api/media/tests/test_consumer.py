from kafka import topics
from kafka.consumer import Dispatcher
from tests.conftest import example


class Calls:
    def __init__(self, fail_times: int = 0):
        self.fail_times = fail_times
        self.handled: list[str | None] = []
        self.failures: list[tuple[str, str | None]] = []

    async def handler(self, msg: dict, request_id: str | None) -> None:
        self.handled.append(request_id)
        if len(self.handled) <= self.fail_times:
            raise ConnectionError("storage away")

    async def on_failure(self, event: str, msg: dict, request_id: str | None) -> None:
        self.failures.append((event, request_id))


def dispatcher(contract, store, calls: Calls) -> Dispatcher:
    return Dispatcher({topics.TRANSCODE_REQUESTED: calls.handler}, contract, store, calls.on_failure, attempts=3, backoff=0)


async def test_a_request_reaches_its_handler_with_the_request_id(contract, store):
    calls = Calls()
    message = example("media.transcode_requested")
    await dispatcher(contract, store, calls).handle(topics.TOPIC_REQUESTS, message)
    assert calls.handled == [message["request_id"]]


async def test_a_handler_that_keeps_failing_is_answered_and_skipped(contract, store):
    calls = Calls(fail_times=100)
    message = example("media.transcode_requested")
    await dispatcher(contract, store, calls).handle(topics.TOPIC_REQUESTS, message)
    assert len(calls.handled) == 3
    assert calls.failures == [(topics.TRANSCODE_REQUESTED, message["request_id"])]


async def test_other_products_messages_are_skipped(contract, store):
    calls = Calls()
    for value in ({"type": "expendit.import.ready", "version": "1.0"}, None):
        await dispatcher(contract, store, calls).handle(topics.TOPIC_REQUESTS, value)
    assert calls.handled == [] and calls.failures == []


async def test_an_invalid_message_is_dropped_without_logging_its_value(contract, store, caplog):
    calls = Calls()
    message = example("media.transcode_requested")
    message["data"]["purpose"] = "SECRET-VALUE-9f3"
    with caplog.at_level("DEBUG"):
        await dispatcher(contract, store, calls).handle(topics.TOPIC_REQUESTS, message)
    assert calls.handled == [] and calls.failures == []
    assert "dropping invalid message" in caplog.text and "SECRET-VALUE-9f3" not in caplog.text
    assert all(record.exc_info is None for record in caplog.records)
