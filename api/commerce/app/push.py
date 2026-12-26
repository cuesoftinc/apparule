"""POST /internal/pubsub: Pub/Sub push delivery (BUS_DRIVER=pubsub).

A push subscription (IaC filters on the `type` attribute) posts each message here with a Google ID token from the push service
account. The route checks that token the way /internal/settle does (INTERNAL_AUDIENCE, but the callers are PUBSUB_PUSH_INVOKERS),
decodes the envelope and runs the same per-message routine the Kafka consumer runs (kafka.consumer.Dispatcher.handle).

The answer is the acknowledgement: 204 once a message is handled, its failure recorded, or kept on the hold, and for a push body
that holds no message data at all (nothing to keep). A failure nothing recorded (no recorder, or a claim check that never loaded)
is answered 503, so Pub/Sub redelivers and at the end dead-letters it. A message this service does not act on (no handler for its
type, an unreadable or off-contract envelope) is never acknowledged and dropped: it is first kept on the dead-letter hold (`hold`, the dead-letter topic
whose hold subscription is never pulled) with why and where it was refused, so it can be replayed; when it cannot be kept the
answer is 503. Otherwise 5xx only when it would not have committed: the work was cancelled mid-message, so Pub/Sub redelivers (and
dead-letters after its attempts). 401 and 403 are refused callers; Pub/Sub retries those, so a wrong push account shows up as
unacked message age.
"""

import asyncio
import base64
import binascii
import json
import logging
from collections.abc import Awaitable, Callable, Sequence

from fastapi import APIRouter, Request
from fastapi.responses import Response

from kafka import envelope
from kafka.consumer import INVALID, UNRECORDED, Dispatcher
from kafka.topics import TOPIC_FOR
from settle import _error, authorize, verify_google_token

log = logging.getLogger(__name__)

# Hold publishes (data, attributes) to the dead-letter topic and returns the held copy's message ID once Pub/Sub accepted it.
Hold = Callable[[bytes, dict[str, str]], Awaitable[str]]

REASON_NOT_OURS = "not_ours"
REASON_INVALID = "invalid"  # off-contract for this service: can never succeed, kept for a person (as Go's DeadMessage)


async def _envelope_of(request: Request) -> tuple[dict | None, dict, bytes | None, dict[str, str]]:
    """The envelope inside a push body (None when it holds none), where it came from (for the logs), the raw message data and its
    attributes (None and {} when the body holds no message). Never raises on a malformed body."""
    try:
        body = await request.json()
        message = body["message"]
        where = {
            "subscription": str(body.get("subscription", "")),
            "message_id": str(message.get("messageId", "")),
            "delivery_attempt": body.get("deliveryAttempt"),
        }
        attributes = {str(k): str(v) for k, v in (message.get("attributes") or {}).items()}
    except (ValueError, KeyError, AttributeError, TypeError):
        return None, {}, None, {}
    try:
        raw = base64.b64decode(message["data"], validate=True)
    except (KeyError, TypeError, ValueError, binascii.Error):
        return None, where, None, attributes
    try:
        value = json.loads(raw.decode())
    except ValueError:
        return None, where, raw or None, attributes
    return (value if isinstance(value, dict) else None), where, raw or None, attributes


HELD_DATA = "held_data"


def _held_data(raw: bytes) -> str:
    """inline when the data is inside the message (kept as long as it is), else pending: common's hold sweep copies the claim check."""
    try:
        envelope = json.loads(raw)
    except (UnicodeDecodeError, ValueError):
        return "inline"  # the bytes are the whole message
    if isinstance(envelope, dict) and envelope.get("data") is not None:
        return "inline"
    if isinstance(envelope, dict) and isinstance(envelope.get("data_ref"), dict):
        return "pending"
    return "inline"


async def _keep(hold: Hold | None, raw: bytes, attributes: dict[str, str], where: dict, event: str | None, route: str, reason: str = REASON_NOT_OURS) -> Response:
    """Keeps a refused message on the dead-letter hold: 204 once held, 503 (redeliver) when it could not be kept. Logs IDs, the type
    and the route only, never the body."""
    ids = {"message_id": where.get("message_id", ""), "event": event, "route": route, "reason": reason}
    if hold is None:
        log.error("refused message not kept; redelivering", extra=ids | {"error": "no hold configured"})
        return _error(503, "unavailable", "Not kept; redeliver")
    # The hold sets these itself; a sender's own (forged, or left from an earlier hold) never carry over.
    held_attrs = {k: v for k, v in attributes.items() if k not in ("held_from", HELD_DATA)} | {
        "refused_reason": reason,
        "refused_route": route,
        "refused_subscription": where.get("subscription", ""),
        "refused_message_id": where.get("message_id", ""),
        "refused_type": event or "",
        # Common's 15-minute hold sweep copies a claim check beside the hold (kept 7 days, as the hold) and holds it again pointing at
        # the copy; data inside the message needs nothing.
        HELD_DATA: _held_data(raw),
    }
    try:
        held = await hold(raw, held_attrs)
    except Exception as exc:  # any publish failure: Pub/Sub redelivers, and dead-letters it by the subscription's policy at the end
        log.error("refused message not kept; redelivering", extra=ids | {"error": type(exc).__name__})
        return _error(503, "unavailable", "Not kept; redeliver")
    log.warning("refused message kept for replay", extra=ids | {"held_id": held, "subscription": where.get("subscription", ""), HELD_DATA: held_attrs[HELD_DATA]})
    return Response(status_code=204)


def router(dispatchers: Sequence[Dispatcher], audience: str, invokers: Sequence[str], verify=verify_google_token, hold: Hold | None = None) -> APIRouter:
    r = APIRouter()

    @r.post("/internal/pubsub")
    async def push(request: Request):
        denied = await authorize(request, audience, invokers, verify)
        if denied is not None:
            return denied
        value, where, raw, attributes = await _envelope_of(request)
        if raw is None:
            # No message data at all: nothing to keep, and redelivery cannot add it.
            log.error("dropping push with no message data", extra=where)
            return Response(status_code=204)
        event = envelope.event_of(value)
        dispatcher = next((d for d in dispatchers if d.handles(value)), None)
        if event is None or dispatcher is None or event not in TOPIC_FOR:
            log.warning("push message is not ours; acknowledging", extra=where | {"event": event})
            return await _keep(hold, raw, attributes, where, event, request.url.path)
        try:
            outcome = await dispatcher.handle(TOPIC_FOR[event], value)
        except asyncio.CancelledError:
            log.warning("push handling cancelled; not acknowledging", extra=where | {"event": event})
            return _error(503, "unavailable", "Cancelled; redeliver")
        if outcome == INVALID:
            return await _keep(hold, raw, attributes, where, event, request.url.path, REASON_INVALID)
        if outcome == UNRECORDED:
            log.error("push message failed unrecorded; redelivering", extra=where | {"event": event})
            return _error(503, "unavailable", "Failed unrecorded; redeliver")
        log.info("push message done", extra=where | {"event": event})
        return Response(status_code=204)

    return r
