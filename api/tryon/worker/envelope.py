"""The message envelope and the claim check: every payload travels through compute/ by reference, so the bus carries pointers only."""

import json
import uuid
from datetime import UTC, datetime

from .contract import Contract, ContractError
from .keys import is_under
from .ports import ObjectStore, ObjectTooLarge, Producer, Sender
from .topics import TOPIC_FOR

VERSION = "1.0"
SUPPORTED_MAJOR = "1"
DEFAULT_MAX_DATA_BYTES = 1 << 20


class InvalidMessage(Exception):
    """A message that can never succeed: not for retry. `data` is its payload when that could be read."""

    def __init__(self, kind: str, data: dict | None = None, schema_path: str | None = None):
        super().__init__(kind)
        self.kind = kind
        self.data = data
        self.schema_path = schema_path


def event_of(value: object) -> str | None:
    """The event type of a raw record, or None when it cannot be one of ours. Read before any validation: other products' records are not ours to check."""
    if isinstance(value, dict) and isinstance(value.get("type"), str):
        return value["type"]
    return None


async def open_envelope(topic: str, value: dict, contract: Contract, store: ObjectStore, prefix: str, max_bytes: int = DEFAULT_MAX_DATA_BYTES) -> tuple[dict, str | None]:
    """Validates the envelope, resolves a data_ref, validates the payload. Returns the data and the request_id.

    A data_ref is read only when its bucket is ours and its key is a clean key under `<prefix>/compute/`, and only up to `max_bytes`.
    Raises InvalidMessage for a record that can never be handled; a store fault propagates so the caller retries."""
    try:
        contract.validate_envelope(value)
    except ContractError as exc:
        raise InvalidMessage("envelope", schema_path=exc.schema_path) from None
    if str(value["version"]).split(".", 1)[0] != SUPPORTED_MAJOR:
        raise InvalidMessage("unsupported_version")
    event = value["type"]
    if TOPIC_FOR.get(event) != topic:
        raise InvalidMessage("wrong_topic")
    if "data_ref" in value:
        ref = value["data_ref"]
        if ref["bucket"] != store.bucket or not is_under(ref["key"], f"{prefix.strip('/')}/compute"):
            raise InvalidMessage("data_ref_outside")
        if ref.get("size", 0) > max_bytes:
            raise InvalidMessage("payload_too_large")
        try:
            raw = await store.get(ref["key"], max_bytes)
        except ObjectTooLarge:
            raise InvalidMessage("payload_too_large") from None
        if len(raw) > max_bytes:
            raise InvalidMessage("payload_too_large")
        try:
            data = json.loads(raw)
        except ValueError:
            raise InvalidMessage("payload_not_json") from None
    else:
        data = value["data"]
    if not isinstance(data, dict):
        raise InvalidMessage("payload_not_object")
    try:
        contract.validate_data(event, data)
    except ContractError as exc:
        raise InvalidMessage("payload", data=data, schema_path=exc.schema_path) from None
    return data, value.get("request_id")


async def wrap(event: str, data: dict, contract: Contract, store: ObjectStore, prefix: str, request_id: str | None = None) -> dict:
    """Validates `data` for `event`, writes it under <prefix>/compute/ and returns the envelope to send."""
    contract.validate_data(event, data)
    message_id = str(uuid.uuid4())
    message: dict = {"type": event, "version": VERSION, "id": message_id, "produced_at": datetime.now(UTC).isoformat().replace("+00:00", "Z")}
    if request_id:
        message["request_id"] = request_id
    body = json.dumps(data, separators=(",", ":")).encode()
    key = f"{prefix}/compute/{message_id}.json"
    await store.put(key, body, "application/json")
    message["data_ref"] = {"bucket": store.bucket, "key": key, "size": len(body), "content_type": "application/json"}
    contract.validate_envelope(message)
    return message


class EnvelopeProducer(Producer):
    """Publishes validated envelopes through a Sender; the dead-letter record goes out raw."""

    def __init__(self, sender: Sender, contract: Contract, store: ObjectStore, prefix: str, dlq_topic: str):
        self._sender = sender
        self._contract = contract
        self._store = store
        self._prefix = prefix.strip("/")
        self._dlq_topic = dlq_topic

    async def send(self, event: str, key: str, data: dict, request_id: str | None = None) -> None:
        message = await wrap(event, data, self._contract, self._store, self._prefix, request_id)
        await self._sender.send(TOPIC_FOR[event], key, message)

    async def dead_letter(self, key: str, value: dict) -> None:
        await self._sender.send(self._dlq_topic, key, value)
