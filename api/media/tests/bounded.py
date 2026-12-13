"""Test helpers that keep a broken deadline from hanging the suite."""

import asyncio
import functools
import selectors
from collections.abc import Callable, Coroutine
from typing import Any

HARD_TIMEOUT_SECONDS = 15.0


def hard_timeout(test: Callable[..., Coroutine[Any, Any, None]]) -> Callable[..., Coroutine[Any, Any, None]]:
    """Fails the test with TimeoutError after HARD_TIMEOUT_SECONDS instead of waiting for the CI job to be killed."""

    @functools.wraps(test)
    async def bounded(*args: Any, **kwargs: Any) -> None:
        async with asyncio.timeout(HARD_TIMEOUT_SECONDS):
            await test(*args, **kwargs)

    return bounded


class VirtualClockLoop(asyncio.SelectorEventLoop):
    """An event loop whose clock jumps to its next timer instead of waiting for it."""

    def __init__(self) -> None:
        super().__init__()
        self._now = 0.0
        selector = self._selector
        select = selector.select

        def jump(timeout: float | None = None) -> list[tuple[selectors.SelectorKey, int]]:
            if timeout is None:
                raise AssertionError("the loop would wait forever: nothing is scheduled")
            self._now += timeout
            return select(0)

        selector.select = jump

    def time(self) -> float:
        return self._now
