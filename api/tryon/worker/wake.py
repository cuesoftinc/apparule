"""Settles api/common after a result is published (scale to zero: common reads results only inside a settle; same call as api/segmentation/wake.py).

Awaited inside the request that produced the result, since CPU stops with it; best-effort: a call that was sent and got no answer in time is dispatched
(common finishes it), and a failed call leaves the result in Kafka for common's next pass."""

from __future__ import annotations

import asyncio
import logging
from collections.abc import Callable
from urllib.parse import urlparse

import requests

from .ports import Producer

log = logging.getLogger("tryon.worker")

SETTLE_TIMEOUT_SECONDS = 10.0


def google_id_token(audience: str) -> str:
    import google.auth.transport.requests
    import google.oauth2.id_token

    return google.oauth2.id_token.fetch_id_token(google.auth.transport.requests.Request(), audience)


class CommonWaker:
    """`settle(reason)` answers what happened: off (no URL), settled, dispatched or failed."""

    def __init__(self, base: str, on_cloud_run: bool, token: Callable[[str], str] = google_id_token, post=requests.post, timeout: float = SETTLE_TIMEOUT_SECONDS):
        self.base = base.rstrip("/")
        self._on_cloud_run, self._token, self._post, self._timeout = on_cloud_run, token, post, timeout

    def _settle(self) -> dict:
        headers = {"Authorization": f"Bearer {self._token(self.base)}"} if self._on_cloud_run else {}
        res = self._post(f"{self.base}/internal/settle", headers=headers, timeout=(5.0, self._timeout))
        res.raise_for_status()
        return res.json() if res.content else {}

    async def settle(self, reason: str) -> str:
        if not self.base:
            return "off"
        target = urlparse(self.base).netloc
        try:
            body = await asyncio.to_thread(self._settle)
            log.info("settled service", extra={"step": "settle", "target": target, "reason": reason, "caught_up": bool(body.get("caught_up", False))})
            return "settled"
        except requests.ReadTimeout:
            log.info("settle dispatched; common finishes it", extra={"step": "settle", "target": target, "reason": reason})
            return "dispatched"
        except Exception as exc:  # noqa: BLE001  a failed wake never fails the result
            log.warning("settle failed", extra={"step": "settle", "target": target, "reason": reason, "error": type(exc).__name__})
            return "failed"


class WakingProducer(Producer):
    """Sends through `inner`, then settles common so it reads the result at once."""

    def __init__(self, inner: Producer, waker: CommonWaker):
        self._inner, self._waker = inner, waker

    async def send(self, event: str, key: str, data: dict, request_id: str | None = None) -> None:
        await self._inner.send(event, key, data, request_id)
        await self._waker.settle(event)

    async def dead_letter(self, key: str, value: dict) -> None:
        await self._inner.dead_letter(key, value)
