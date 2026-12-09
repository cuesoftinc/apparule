"""Who may ask: api/uploads, by its Google ID token (Cloud Run), or anyone
inside the network (compose, Helm). On Cloud Run with the settings unset every
call is refused, so a misconfigured service never answers an open door."""

import asyncio
import logging

from fastapi import HTTPException, Request

from app.config import get_settings

log = logging.getLogger("moderation")


def verify_google_token(token: str, audience: str) -> dict:
    import google.auth.transport.requests
    import google.oauth2.id_token

    return google.oauth2.id_token.verify_oauth2_token(token, google.auth.transport.requests.Request(), audience)


async def internal_caller(request: Request) -> None:
    settings = get_settings()
    if not settings.on_cloud_run:
        return
    audience, invokers = settings.internal_audience, settings.internal_invoker_list
    if not audience or not invokers:
        log.error("moderate auth not configured")
        raise HTTPException(503, detail={"error": {"code": "unavailable", "message": "Internal auth is not configured", "details": {}}})
    scheme, _, token = request.headers.get("authorization", "").partition(" ")
    if scheme.lower() != "bearer" or not token.strip():
        raise HTTPException(401, detail={"error": {"code": "unauthorized", "message": "Missing bearer token", "details": {}}})
    verify = getattr(request.app.state, "verify", verify_google_token)
    try:
        claims = await asyncio.to_thread(verify, token.strip(), audience.rstrip("/"))
    except Exception:
        log.warning("moderate token rejected")
        raise HTTPException(401, detail={"error": {"code": "unauthorized", "message": "Invalid token", "details": {}}}) from None
    if not claims.get("email_verified") or claims.get("email") not in invokers:
        raise HTTPException(403, detail={"error": {"code": "forbidden", "message": "Caller is not allowed", "details": {}}})
