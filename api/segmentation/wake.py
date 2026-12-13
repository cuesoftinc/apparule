"""Settles api/common after a capture result is published (scale to zero, shared-messaging.md "Scale to zero").

Cloud Run gives common CPU only while it serves a request, so its consumer reads capture.measured only inside a settle. common settles
this service and drains again for the results, but a fit that outlasts that settle would wait for common's next captures pass (15
minutes on staging), whose sweep fails a session processing for 180 s first. So the result's publisher settles its consumer, as uploads
settles common. Awaited inside the request that measured the capture, since CPU stops with it; best-effort: a call that was sent and
got no answer in time is dispatched (common finishes it), and a failed call leaves the result in Kafka for common's next pass.
"""

import asyncio
import logging
from collections.abc import Callable
from urllib.parse import urlparse

import httpx

log = logging.getLogger(__name__)

# common drains its consumers first in a settle, so the result is read in the first seconds; the answer itself can take its whole budget.
SETTLE_TIMEOUT_SECONDS = 10.0


def google_id_token(audience: str) -> str:
    import google.auth.transport.requests
    import google.oauth2.id_token

    return google.oauth2.id_token.fetch_id_token(google.auth.transport.requests.Request(), audience)


class CommonWaker:
    """`settle(reason)` answers what happened: off (no URL: compose and Helm run common all the time), settled, dispatched or failed."""

    def __init__(
        self,
        base: str,
        on_cloud_run: bool,
        token: Callable[[str], str] = google_id_token,
        transport: httpx.AsyncBaseTransport | None = None,
        timeout: float = SETTLE_TIMEOUT_SECONDS,
    ):
        self.base = base.rstrip("/")
        self._on_cloud_run, self._token, self._transport, self._timeout = on_cloud_run, token, transport, timeout

    async def settle(self, reason: str) -> str:
        if not self.base:
            return "off"
        target = urlparse(self.base).netloc
        sent = False
        try:
            headers = {"Authorization": f"Bearer {await asyncio.to_thread(self._token, self.base)}"} if self._on_cloud_run else {}
            async with httpx.AsyncClient(transport=self._transport, timeout=httpx.Timeout(self._timeout, connect=5.0)) as client:
                sent = True
                res = await client.post(f"{self.base}/internal/settle", headers=headers)
            res.raise_for_status()
            caught_up = bool((res.json() if res.content else {}).get("caught_up", False))
            log.info("settled service", extra={"step": "settle", "target": target, "reason": reason, "caught_up": caught_up})
            return "settled"
        except httpx.ReadTimeout:
            # The request went out (the connect timeout is shorter): common finishes the settle after we stop waiting.
            log.info("settle dispatched; common finishes it", extra={"step": "settle", "target": target, "reason": reason})
            return "dispatched"
        except Exception as e:
            log.warning("settle failed", extra={"step": "settle", "target": target, "reason": reason, "error": type(e).__name__, "sent": sent})
            return "failed"
