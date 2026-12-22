"""A small Paystack API client: only the calls commerce makes (§6.3, §6.4,
pages.md B8). A transfer carries our reference, which Paystack refuses to use
twice. A refund has no such field, so refund() names itself with our key in
merchant_note and first looks for a refund already made under that key: a
redelivered message (both buses deliver at least once) never refunds twice."""

import asyncio
import logging
from datetime import UTC, datetime, timedelta

import httpx

log = logging.getLogger(__name__)


class PaystackError(Exception):
    """Paystack refused the request (a definite no, not an outage)."""

    def __init__(self, message: str, status: int = 400):
        super().__init__(message)
        self.status = status


class PaystackUnavailable(Exception):
    """Paystack could not be reached or answered 5xx after retries."""


class RefundUnconfirmed(Exception):
    """The transaction already has refunds we cannot account for: refunding now
    might pay the shopper twice, so nothing is sent and a human decides."""


# How far back refund() looks for an earlier refund of the same transaction.
REFUND_LOOKBACK = timedelta(days=400)


class Paystack:
    def __init__(self, secret_key: str, base_url: str = "https://api.paystack.co", client: httpx.AsyncClient | None = None, retries: int = 3, backoff: float = 1.0):
        self._client = client or httpx.AsyncClient(timeout=20.0)
        self._base = base_url.rstrip("/")
        # Only the local emulator is told whose account it is resolving.
        self._emulated = self._base != "https://api.paystack.co"
        # A test key (sk_test_) is what makes Paystack's test bank usable (payouts.verify); any other key never is.
        self.test_key = secret_key.strip().startswith("sk_test_")
        self._headers = {"Authorization": f"Bearer {secret_key}", "Content-Type": "application/json"}
        self._retries = retries
        self._backoff = backoff

    async def _call(self, method: str, path: str, **kwargs) -> dict:
        for attempt in range(self._retries):
            try:
                response = await self._client.request(method, self._base + path, headers=self._headers, **kwargs)
            except httpx.HTTPError as exc:
                log.warning("paystack unreachable", extra={"path": path.split("?")[0], "error": type(exc).__name__, "attempt": attempt + 1})
            else:
                if response.status_code < 500:
                    body = response.json() if response.content else {}
                    if response.status_code >= 400 or body.get("status") is False:
                        raise PaystackError(body.get("message", "refused"), response.status_code)
                    return body.get("data") or {}
                log.warning("paystack 5xx", extra={"path": path.split("?")[0], "status": response.status_code, "attempt": attempt + 1})
            await asyncio.sleep(self._backoff * (2**attempt))
        raise PaystackUnavailable(path.split("?")[0])

    async def resolve_account(self, account_number: str, bank_code: str, holder: str = "") -> dict:
        params = {"account_number": account_number, "bank_code": bank_code}
        if holder and self._emulated:
            params["holder"] = holder
        return await self._call("GET", "/bank/resolve", params=params)

    async def create_recipient(self, name: str, account_number: str, bank_code: str) -> dict:
        return await self._call("POST", "/transferrecipient", json={"type": "nuban", "name": name, "account_number": account_number, "bank_code": bank_code, "currency": "NGN"})

    async def transfer(self, amount: int, recipient_code: str, reference: str, reason: str) -> dict:
        return await self._call("POST", "/transfer", json={"source": "balance", "amount": amount, "recipient": recipient_code, "reference": reference, "reason": reason})

    async def verify_transfer(self, reference: str) -> dict:
        return await self._call("GET", f"/transfer/verify/{reference}")

    async def refund(self, transaction: str, amount: int, key: str, reference: str = "", known_refunded: int | None = None) -> dict:
        """Refunds `amount` of a transaction once per `key`. A refund already made
        under the key (a redelivery after Paystack took the first call) is
        returned instead of a new one. With `known_refunded`, refunds of this
        transaction under other keys must add up to no more than it, else
        RefundUnconfirmed. When the lookup fails nothing is sent
        (PaystackUnavailable): unsure means no refund."""
        note = "apparule:" + key
        live = [r for r in await self._refunds_of(transaction, reference) if str(r.get("status", "")).lower() != "failed"]
        for r in live:
            if r.get("merchant_note") == note:
                log.info("refund already made under its key", extra={"refund_id": r.get("id")})
                return r
        if known_refunded is not None:
            other = sum(int(r.get("amount") or 0) for r in live)
            if other > known_refunded:
                raise RefundUnconfirmed(f"{other} refunded where {known_refunded} is known")
        return await self._call("POST", "/refund", json={"transaction": transaction, "amount": amount, "merchant_note": note})

    async def _refunds_of(self, transaction: str, reference: str) -> list[dict]:
        """Every refund of one transaction (Paystack lists refunds by date only)."""
        now = datetime.now(UTC)
        try:
            items = await self._list("/refund", {"from": (now - REFUND_LOOKBACK).strftime("%Y-%m-%dT%H:%M:%SZ"), "to": (now + timedelta(days=1)).strftime("%Y-%m-%dT%H:%M:%SZ")})
        except PaystackError as exc:
            raise PaystackUnavailable("/refund lookup") from exc
        names = {str(transaction), str(reference)} - {""}
        return [r for r in items if str(r.get("transaction", "")) in names or str(r.get("transaction_reference", "")) in names]

    async def transactions(self, start: str, end: str) -> list[dict]:
        return await self._list("/transaction", {"from": start, "to": end, "status": "success"})

    async def transfers(self, start: str, end: str) -> list[dict]:
        return await self._list("/transfer", {"from": start, "to": end})

    async def refunds(self, start: str, end: str) -> list[dict]:
        return await self._list("/refund", {"from": start, "to": end})

    async def _list(self, path: str, params: dict) -> list[dict]:
        out: list[dict] = []
        page = 1
        while True:
            data = await self._call("GET", path, params={**params, "perPage": 100, "page": page})
            items = data if isinstance(data, list) else []
            out.extend(items)
            if len(items) < 100:
                return out
            page += 1

    async def aclose(self) -> None:
        await self._client.aclose()
