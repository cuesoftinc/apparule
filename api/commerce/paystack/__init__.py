"""A small Paystack API client: only the calls commerce makes (§6.3, §6.4,
pages.md B8). A transfer carries our reference, which Paystack refuses to use
twice, and a payout first looks that reference up, so a redelivered message
reports the transfer already made instead of a refusal. A refund has no such field, so refund() names itself with our key in
merchant_note and first looks for a refund already made under that key: a
redelivered message (both buses deliver at least once) never refunds twice."""

import asyncio
import logging
import time
from datetime import UTC, datetime, timedelta

import httpx

log = logging.getLogger(__name__)


class PaystackError(Exception):
    """Paystack refused the request (a definite no, not an outage)."""

    def __init__(self, message: str, status: int = 400, code: str = ""):
        super().__init__(message)
        self.status = status
        # Paystack's machine-readable reason, e.g. duplicate_transfer_reference.
        self.code = code


class PaystackUnavailable(Exception):
    """Paystack could not be reached or answered 5xx after retries."""


class RefundUnconfirmed(Exception):
    """The transaction already has refunds we cannot account for: refunding now
    might pay the shopper twice, so nothing is sent and a human decides."""


# How far back refund() looks for an earlier refund of the same transaction, and how long the lookup may take: well
# under the 300 s ack deadline, so a message is never delivered again while its refund is still being made.
REFUND_LOOKBACK = timedelta(days=400)
REFUND_LOOKUP_SECONDS = 90.0
# A handler that refunds several charges starts no refund later than this after it began (ads.refund), so with one
# lookup and one POST after it the handler ends well inside the ack deadline.
REFUND_START_SECONDS = 120.0
# One transfer lookup, and the one transfer POST, may take this long. A partial settlement runs its refund (lookup 90 s,
# POST 20 s) and then the payout (lookup, POST, lookup again): about 110 + 30 + 25 + 30 s, inside the 300 s ack deadline.
TRANSFER_LOOKUP_SECONDS = 30.0
TRANSFER_POST_SECONDS = 25.0


class Paystack:
    def __init__(self, secret_key: str, base_url: str = "https://api.paystack.co", client: httpx.AsyncClient | None = None, retries: int = 3, backoff: float = 1.0):
        self._client = client or httpx.AsyncClient(timeout=20.0)
        self._base = base_url.rstrip("/")
        # Only the local emulator is told whose account it is resolving.
        self._emulated = self._base != "https://api.paystack.co"
        # A test key (sk_test_, or a restricted rk_test_) is what makes Paystack's test bank usable (payouts.verify).
        self.test_key = secret_key.strip().startswith(("sk_test_", "rk_test_"))
        self._headers = {"Authorization": f"Bearer {secret_key}", "Content-Type": "application/json"}
        self._retries = retries
        self._backoff = backoff

    async def _call(self, method: str, path: str, attempts: int | None = None, whole: bool = False, **kwargs) -> dict:
        """One Paystack call, retried on an outage up to `attempts` times (the
        client's default). `whole` returns the body (data and meta), not data."""
        for attempt in range(attempts or self._retries):
            try:
                response = await self._client.request(method, self._base + path, headers=self._headers, **kwargs)
            except httpx.HTTPError as exc:
                log.warning("paystack unreachable", extra={"path": path.split("?")[0], "error": type(exc).__name__, "attempt": attempt + 1})
            else:
                if response.status_code < 500:
                    body = response.json() if response.content else {}
                    if response.status_code >= 400 or body.get("status") is False:
                        raise PaystackError(body.get("message", "refused"), response.status_code, str(body.get("code") or ""))
                    return body if whole else (body.get("data") or {})
                log.warning("paystack 5xx", extra={"path": path.split("?")[0], "status": response.status_code, "attempt": attempt + 1})
            if attempt + 1 < (attempts or self._retries):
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
        """One POST, never retried here: when it gets no answer (PaystackUnavailable) the transfer may have been made,
        and the caller looks the reference up instead of posting again."""
        body = {"source": "balance", "amount": amount, "recipient": recipient_code, "reference": reference, "reason": reason}
        try:
            return await asyncio.wait_for(self._call("POST", "/transfer", attempts=1, json=body), TRANSFER_POST_SECONDS)
        except TimeoutError as exc:
            raise PaystackUnavailable("/transfer: no answer in time") from exc

    async def find_transfer(self, reference: str) -> dict | None:
        """The transfer made under our reference, or None when Paystack says there is none (404). Any other answer
        means Paystack cannot say, which is PaystackUnavailable: the caller sends nothing on it."""
        try:
            found = await asyncio.wait_for(self._call("GET", f"/transfer/verify/{reference}", attempts=2), TRANSFER_LOOKUP_SECONDS)
        except TimeoutError as exc:
            raise PaystackUnavailable("/transfer/verify: no answer in time") from exc
        except PaystackError as exc:
            if exc.status == 404:
                return None
            raise PaystackUnavailable(f"/transfer/verify: {exc}") from exc
        if not found:
            # A 200 that names no transfer says nothing either way.
            raise PaystackUnavailable("/transfer/verify: empty answer")
        return found

    async def refund(self, transaction: str, amount: int, key: str, reference: str = "", known_refunded: int | None = None, post_by: float | None = None) -> dict:
        """Refunds `amount` of a transaction once per `key`. A refund already made
        under the key (a redelivery after Paystack took the first call) is
        returned instead of a new one. With `known_refunded`, refunds of this
        transaction under other keys must add up to no more than it, else
        RefundUnconfirmed. When the lookup fails nothing is sent
        (PaystackUnavailable): unsure means no refund."""
        note = "apparule:" + key
        try:
            found = await asyncio.wait_for(self._refunds_of(transaction, reference), REFUND_LOOKUP_SECONDS)
        except TimeoutError as exc:
            raise PaystackUnavailable("/refund lookup took too long") from exc
        live = [r for r in found if str(r.get("status", "")).lower() != "failed"]
        for r in live:
            if r.get("merchant_note") == note:
                log.info("refund already made under its key", extra={"refund_id": r.get("id")})
                return r
        if known_refunded is not None:
            other = sum(int(r.get("amount") or 0) for r in live)
            if other > known_refunded:
                raise RefundUnconfirmed(f"{other} refunded where {known_refunded} is known")
        if post_by is not None and time.monotonic() > post_by:
            # Too late in the handler: a refund started now could still be in flight when the bus delivers the message
            # again, and that delivery's lookup would not see it.
            raise PaystackUnavailable("/refund: handler deadline passed")
        # Once only: a refund has no key Paystack checks, so a retry after a lost answer would refund again. A lost
        # answer ends as PaystackUnavailable, and the next delivery's lookup finds what Paystack did.
        return await self._call("POST", "/refund", attempts=1, json={"transaction": transaction, "amount": amount, "merchant_note": note})

    async def _refunds_of(self, transaction: str, reference: str) -> list[dict]:
        """Every refund of one transaction. Paystack lists refunds by date only, so
        the whole window is read, page by page as its meta says, and any answer
        of an unexpected shape is PaystackUnavailable. A refund that names its
        transaction in no way we can read makes the answer unknowable
        (RefundUnconfirmed) unless we hold the numeric transaction id it carries."""
        now = datetime.now(UTC)
        params = {"from": (now - REFUND_LOOKBACK).strftime("%Y-%m-%dT%H:%M:%SZ"), "to": (now + timedelta(days=1)).strftime("%Y-%m-%dT%H:%M:%SZ"), "perPage": 100}
        items: dict[str, dict] = {}
        page, pages = 1, 1
        try:
            while page <= pages:
                body = await self._call("GET", "/refund", params={**params, "page": page}, whole=True)
                data, meta = body.get("data"), body.get("meta") or {}
                if not isinstance(data, list):
                    raise PaystackUnavailable("/refund lookup: no list")
                for r in data:
                    items[str(r.get("id"))] = r  # newest first: a refund made meanwhile shifts the pages, so de-duplicate
                pages = int(meta.get("pageCount") or (page + 1 if len(data) >= 100 else page))
                page += 1
        except PaystackError as exc:
            raise PaystackUnavailable("/refund lookup") from exc
        ids = {str(transaction)} if str(transaction).isdigit() else set()
        refs = {str(reference), str(transaction)} - {""}
        mine: list[dict] = []
        for r in items.values():
            t = r.get("transaction")
            tid, tref = (t.get("id"), t.get("reference")) if isinstance(t, dict) else (t, None)
            tref = tref or r.get("transaction_reference")
            if (tid is not None and str(tid) in ids) or (tref and str(tref) in refs):
                mine.append(r)
            elif not ids and not tref:
                raise RefundUnconfirmed("a refund names its transaction only by id, and the payment has no id")
        return mine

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
