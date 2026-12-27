"""A small Stripe API client: the refund commerce makes for an ad or an order, and the transfer that pays a designer's Connect account. The
base URL is Stripe's own, or the local emulator's in development."""

import asyncio
import logging

import httpx

log = logging.getLogger(__name__)

# Keys tried for one request in one call: Stripe forgets a key after about a day, so far fewer are ever refused.
MAX_KEYS = 20


class StripeError(Exception):
    """Stripe refused the request (a definite no, not an outage). `code` is
    Stripe's machine code for the refusal, empty when it gave none."""

    def __init__(self, message: str, status: int = 400, code: str = ""):
        super().__init__(message)
        self.status = status
        self.code = code


class _ReplayedRefusal(StripeError):
    """Stripe repeated the refusal it stored for this idempotency key."""


class StripeUnavailable(Exception):
    """Stripe could not be reached or answered 5xx after retries."""


class RefundUnconfirmed(Exception):
    """The payment already has refunds we cannot account for: refunding now
    might pay the shopper twice, so nothing is sent and a human decides."""


def _refused(what: str, response: httpx.Response, code: str | None = None, replayed: bool = False) -> None:
    """Logs a refusal; an alert reads these words and `status` to tell a dead key (401, 403). Stripe's code only: its
    message can name accounts, amounts and part of the key."""
    if code is None:
        try:
            code = str((response.json().get("error") or {}).get("code") or "")
        except (ValueError, AttributeError):
            code = ""
    log.warning("stripe refused", extra={"step": what, "status": response.status_code, "code": code, "replayed": replayed})


class Stripe:
    def __init__(self, secret_key: str, base_url: str = "https://api.stripe.com", client: httpx.AsyncClient | None = None, retries: int = 3, backoff: float = 1.0):
        self._client = client or httpx.AsyncClient(timeout=20.0)
        self._base = (base_url or "https://api.stripe.com").rstrip("/")
        self._headers = {"Authorization": f"Bearer {secret_key}"}
        self._retries = retries
        self._backoff = backoff

    async def aclose(self) -> None:
        await self._client.aclose()

    async def refund(self, payment_intent: str, amount: int, idempotency_key: str, known_refunded: int | None = None) -> dict:
        """Refunds `amount` (minor units) of a payment once per key. Stripe keeps
        an idempotency key about 24 hours, so the key also rides in the refund's
        metadata and a refund already made under it is returned instead of a new
        one, however late the redelivery. With `known_refunded`, refunds under
        other keys must add up to no more than it, else RefundUnconfirmed. When
        the lookup fails nothing is sent (StripeUnavailable)."""
        live = [r for r in await self._get_list("/v1/refunds", {"payment_intent": payment_intent}, "refund lookup") if r.get("status") not in ("failed", "canceled")]
        for r in live:
            if (r.get("metadata") or {}).get("apparule_key") == idempotency_key:
                log.info("refund already made under its key", extra={"refund_id": r.get("id")})
                return r
        if known_refunded is not None:
            other = sum(int(r.get("amount") or 0) for r in live)
            if other > known_refunded:
                raise RefundUnconfirmed(f"{other} refunded where {known_refunded} is known")
        data = {"payment_intent": payment_intent, "amount": str(amount), "metadata[apparule_key]": idempotency_key}
        return await self._post("/v1/refunds", data, idempotency_key, "refund")

    async def transfer(self, amount: int, currency: str, destination: str, reference: str) -> dict:
        """Transfers `amount` (minor units) to a connected account. The reference
        is the idempotency key (see _post) and rides in the metadata, so a redelivered payout
        pays once and the transfer webhooks name the order. Past Stripe's key
        window, a transfer already made in the reference's transfer group is
        returned instead of a new one."""
        for t in await self._get_list("/v1/transfers", {"transfer_group": reference}, "transfer lookup"):
            if not t.get("reversed"):
                log.info("transfer already made under its reference", extra={"transfer_id": t.get("id")})
                return t
        data = {
            "amount": str(amount),
            "currency": currency.lower(),
            "destination": destination,
            "transfer_group": reference,
            "metadata[reference]": reference,
        }
        return await self._post("/v1/transfers", data, "transfer-" + reference, "transfer")

    async def _get_list(self, path: str, params: dict, what: str) -> list[dict]:
        """Every item of a Stripe list (100 a page). Any failure is
        StripeUnavailable: a lookup that cannot answer means unsure."""
        out: list[dict] = []
        after = None
        while True:
            page = {**params, "limit": 100} | ({"starting_after": after} if after else {})
            for attempt in range(self._retries):
                try:
                    response = await self._client.get(self._base + path, headers=self._headers, params=page)
                except httpx.HTTPError as exc:
                    log.warning("stripe unreachable", extra={"error": type(exc).__name__, "attempt": attempt + 1})
                else:
                    if response.status_code < 500:
                        if response.status_code >= 400:
                            _refused(what, response)
                            raise StripeUnavailable(what)
                        body = response.json()
                        break
                    log.warning("stripe 5xx", extra={"status": response.status_code, "attempt": attempt + 1})
                await asyncio.sleep(self._backoff * (2**attempt))
            else:
                raise StripeUnavailable(what)
            items = body.get("data") or []
            out.extend(items)
            if not body.get("has_more") or not items:
                return out
            after = items[-1]["id"]

    async def _post(self, path: str, data: dict, idempotency_key: str, what: str) -> dict:
        """Posts once per key. Stripe answers a key it has refused with the same
        refusal for about a day, so a refusal that is a replay moves on to the
        next key: that key is known to have moved nothing. Any other answer
        (a success, a first refusal, no answer, a 5xx) stays on its key, so a
        request that may have gone through is never sent under another one."""
        for n in range(1, MAX_KEYS + 1):
            try:
                return await self._post_key(path, data, idempotency_key if n == 1 else f"{idempotency_key}-r{n}", what)
            except _ReplayedRefusal as exc:
                refusal = exc
        raise StripeError(str(refusal), refusal.status, refusal.code)

    async def _post_key(self, path: str, data: dict, idempotency_key: str, what: str) -> dict:
        headers = {**self._headers, "Idempotency-Key": idempotency_key}
        for attempt in range(self._retries):
            try:
                response = await self._client.post(self._base + path, headers=headers, data=data)
            except httpx.HTTPError as exc:
                log.warning("stripe unreachable", extra={"error": type(exc).__name__, "attempt": attempt + 1})
            else:
                # 409: another request holds the key and may still go through; 429: too many requests. Neither is a refusal.
                if response.status_code < 500 and response.status_code not in (409, 429):
                    body = response.json() if response.content else {}
                    if response.status_code >= 400:
                        error = body.get("error") or {}
                        code = str(error.get("code") or "")
                        if error.get("type") == "idempotency_error":
                            # The key was first used with other details (the designer changed their account): what that
                            # request did is not known from here, so this is not a refusal.
                            log.warning("stripe key already used with other details", extra={"step": what})
                            raise StripeUnavailable(what)
                        replayed = response.headers.get("Idempotent-Replayed") == "true"
                        _refused(what, response, code, replayed)
                        raise (_ReplayedRefusal if replayed else StripeError)(error.get("message", "refused"), response.status_code, code)
                    return body
                log.warning("stripe unavailable", extra={"status": response.status_code, "attempt": attempt + 1})
            await asyncio.sleep(self._backoff * (2**attempt))
        raise StripeUnavailable(what)
