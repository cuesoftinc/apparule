"""A cold instance connects its producer and consumer together: serving waits for both, so the startup is the slower one, not the sum."""

import asyncio
import time

import pytest

from kafka.startup import connect_all

pytestmark = pytest.mark.asyncio


async def test_the_producer_and_the_consumer_connect_at_the_same_time():
    started: list[str] = []

    def slow(name: str):
        async def start() -> None:
            started.append(name)
            await asyncio.sleep(0.1)

        return start

    began = time.monotonic()
    await connect_all([("producer", slow("producer")), ("consumer", slow("consumer"))], time.monotonic() + 5)
    assert time.monotonic() - began < 0.18, "the two connects ran one after the other"
    assert sorted(started) == ["consumer", "producer"]


async def test_a_connect_that_never_lands_fails_the_startup():
    async def never() -> None:
        raise OSError("no route")

    async def fine() -> None:
        return None

    with pytest.raises(OSError):
        await connect_all([("producer", fine), ("consumer", never)], time.monotonic() + 0.05, interval=0.01)
