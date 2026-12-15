"""api/moderation's POST /v1/moderate for one live frame, as api/uploads makes it for an upload.

Anything but a valid verdict (the gate away, slow or starting, an error, a body that breaks the contract) is
`GateUnavailable`: the sampler counts it toward the 60 seconds after which the stream is cut, so the gate fails closed.
"""

import asyncio

import httpx

from live.frames import GateUnavailable

KIND = "live_frame"


def google_id_token(audience: str) -> str:
    import google.auth.transport.requests
    import google.oauth2.id_token

    return google.oauth2.id_token.fetch_id_token(google.auth.transport.requests.Request(), audience)


class GateClient:
    def __init__(self, base: str, on_cloud_run: bool, contract=None, token=google_id_token, transport: httpx.AsyncBaseTransport | None = None, timeout: float = 20.0):
        self._base = base.rstrip("/")
        self._on_cloud_run, self._contract, self._token, self._transport, self._timeout = on_cloud_run, contract, token, transport, timeout

    async def check(self, frame: bytes) -> dict:
        if not self._base:
            raise GateUnavailable("MODERATION_URL is not set")
        try:
            headers = {"Authorization": f"Bearer {await asyncio.to_thread(self._token, self._base)}"} if self._on_cloud_run else {}
            async with httpx.AsyncClient(transport=self._transport, timeout=self._timeout) as client:
                res = await client.post(f"{self._base}/v1/moderate", headers=headers, data={"kind": KIND}, files=[("items", ("frame.jpg", frame, "image/jpeg"))])
            res.raise_for_status()
            verdict = res.json()
            if self._contract is not None:
                self._contract.validate_data("apparule.moderation.verdict", verdict)
            if verdict.get("gate_kind") != KIND or not verdict.get("decision_id"):
                raise ValueError("not a live_frame verdict")
            return verdict
        except Exception as exc:
            raise GateUnavailable(type(exc).__name__) from exc
