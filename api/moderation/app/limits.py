"""Refuses a request body that is too large before the service reads it."""

import json

from fastapi import HTTPException
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.config import get_settings

ROUTE = "/v1/moderate"


def too_large(limit: int) -> HTTPException:
    body = {"error": {"code": "file_too_large", "message": "That upload is too large", "details": {"max_bytes": limit}}}
    return HTTPException(413, detail=body)


class BodyLimit:
    """Counts the bytes of a request to the moderation route as they arrive: one
    that declares more than `max_request_bytes` is answered at once, and one that
    sends more (no length, or a false one) is stopped at the limit. Nothing past
    it is buffered."""

    def __init__(self, app: ASGIApp):
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http" or scope["path"] != ROUTE or scope["method"] != "POST":
            await self.app(scope, receive, send)
            return
        limit = get_settings().max_request_bytes
        declared = dict(scope["headers"]).get(b"content-length", b"")
        if declared.isdigit() and int(declared) > limit:
            await self._refuse(send, limit)
            return
        seen = 0

        async def counted() -> Message:
            nonlocal seen
            message = await receive()
            if message["type"] == "http.request":
                seen += len(message.get("body", b""))
                if seen > limit:
                    raise too_large(limit)
            return message

        await self.app(scope, counted, send)

    @staticmethod
    async def _refuse(send: Send, limit: int) -> None:
        payload = json.dumps(too_large(limit).detail).encode()
        headers = [(b"content-type", b"application/json"), (b"content-length", str(len(payload)).encode()), (b"connection", b"close")]
        await send({"type": "http.response.start", "status": 413, "headers": headers})
        await send({"type": "http.response.body", "body": payload})
