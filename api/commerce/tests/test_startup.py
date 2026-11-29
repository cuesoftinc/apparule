import time

import pytest
from aiokafka.errors import KafkaConnectionError

from kafka.startup import connect_with_retry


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
