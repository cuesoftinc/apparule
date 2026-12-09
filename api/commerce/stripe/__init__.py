"""A small Stripe API client: only the refund commerce makes for an ad. The
base URL is Stripe's own, or the local emulator's in development."""

import asyncio
import logging

import httpx

log = logging.getLogger(__name__)


class StripeError(Exception):
    """Stripe refused the request (a definite no, not an outage)."""

    def __init__(self, message: str, status: int = 400):
        super().__init__(message)
        self.status = status


class StripeUnavailable(Exception):
    """Stripe could not be reached or answered 5xx after retries."""


class Stripe:
    def __init__(self, secret_key: str, base_url: str = "https://api.stripe.com", client: httpx.AsyncClient | None = None, retries: int = 3, backoff: float = 1.0):
        self._client = client or httpx.AsyncClient(timeout=20.0)
        self._base = (base_url or "https://api.stripe.com").rstrip("/")
        self._headers = {"Authorization": f"Bearer {secret_key}"}
        self._retries = retries
        self._backoff = backoff

    async def aclose(self) -> None:
        await self._client.aclose()

    async def refund(self, payment_intent: str, amount: int, idempotency_key: str) -> dict:
        """Refunds `amount` (minor units) of a payment. The key makes a redelivered
        request refund once."""
        headers = {**self._headers, "Idempotency-Key": idempotency_key}
        data = {"payment_intent": payment_intent, "amount": str(amount)}
        for attempt in range(self._retries):
            try:
                response = await self._client.post(self._base + "/v1/refunds", headers=headers, data=data)
            except httpx.HTTPError as exc:
                log.warning("stripe unreachable", extra={"error": type(exc).__name__, "attempt": attempt + 1})
            else:
                if response.status_code < 500:
                    body = response.json() if response.content else {}
                    if response.status_code >= 400:
                        raise StripeError((body.get("error") or {}).get("message", "refused"), response.status_code)
                    return body
                log.warning("stripe 5xx", extra={"status": response.status_code, "attempt": attempt + 1})
            await asyncio.sleep(self._backoff * (2**attempt))
        raise StripeUnavailable("refund")
