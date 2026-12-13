"""Brevo transactional email, for money events only (§6.5). The caller draws the message in the Apparule email layout
(notify/emails.py); nothing is sent as bare text."""

import logging

import httpx

log = logging.getLogger(__name__)


# Top-level domains no mailbox can exist on (RFC 2606, 6761): the seed's accounts live there.
RESERVED_TLDS = ("test", "invalid", "example", "localhost")


def reserved(address: str) -> bool:
    domain = address.rpartition("@")[2].strip().lower()
    return any(domain == tld or domain.endswith("." + tld) for tld in RESERVED_TLDS)


class Brevo:
    def __init__(self, api_key: str, from_email: str, from_name: str, client: httpx.AsyncClient | None = None):
        self._client = client or httpx.AsyncClient(timeout=10.0)
        self._headers = {"api-key": api_key, "Content-Type": "application/json", "Accept": "application/json"}
        self._sender = {"email": from_email, "name": from_name}

    async def send(self, to_email: str, to_name: str, subject: str, text: str, html: str) -> bool:
        if reserved(to_email):
            log.info("email not sent: reserved address", extra={"step": "brevo"})
            return False
        body = {
            "sender": self._sender,
            "to": [{"email": to_email, "name": to_name or to_email}],
            "subject": subject,
            "textContent": text,
            "htmlContent": html,
        }
        try:
            response = await self._client.post("https://api.brevo.com/v3/smtp/email", headers=self._headers, json=body)
        except httpx.HTTPError as exc:
            log.warning("email failed", extra={"step": "brevo", "error": type(exc).__name__})
            return False
        if response.status_code >= 300:
            log.warning("email refused", extra={"step": "brevo", "status": response.status_code})
            return False
        return True

    async def aclose(self) -> None:
        await self._client.aclose()
