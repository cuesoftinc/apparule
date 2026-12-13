"""POST /internal/transcoder/events: the Pub/Sub push that reports a Transcoder job. The caller proves itself with a Google OIDC
token for this service's URL, issued to one of INTERNAL_INVOKERS (the push subscription's account)."""

import asyncio
import logging
from collections.abc import Callable

from fastapi import APIRouter, Header, HTTPException, Request, Response

from transcode.gcp import GcpTranscoder, job_id_of

log = logging.getLogger("media")

router = APIRouter()
Verify = Callable[[str], bool]


def oidc_verifier(audience: str, invokers: list[str]) -> Verify:
    """True when the bearer token is a Google ID token for `audience` from a verified email in `invokers`."""

    def verify(token: str) -> bool:
        from google.auth.transport import requests
        from google.oauth2 import id_token

        try:
            claims = id_token.verify_oauth2_token(token, requests.Request(), audience)
        except ValueError:
            return False
        return bool(claims.get("email_verified")) and claims.get("email") in invokers

    return verify


@router.post("/internal/transcoder/events", status_code=204)
async def transcoder_events(request: Request, authorization: str = Header(default="")) -> Response:
    gcp: GcpTranscoder | None = getattr(request.app.state, "gcp", None)
    verify: Verify | None = getattr(request.app.state, "verify_push", None)
    if gcp is None or verify is None:
        raise HTTPException(status_code=404)
    scheme, _, token = authorization.partition(" ")
    if scheme.lower() != "bearer" or not token or not await asyncio.to_thread(verify, token):
        raise HTTPException(status_code=403)
    try:
        body = await request.json()
    except ValueError:
        raise HTTPException(status_code=400) from None
    name = job_id_of(body) if isinstance(body, dict) else None
    if name is None:
        return Response(status_code=204)  # not a job notification: acknowledged, never retried
    await gcp.on_job(name)
    return Response(status_code=204)
