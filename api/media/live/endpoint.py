"""POST /internal/live/sample: one window of frame sampling for a live stream, asked by api/common's live provider.

The provider holds the channel (it opens, closes and cuts it), so it asks this service to watch the output for one window
(LIVE_SAMPLE_WINDOW_SECONDS, shorter than the request limit of the platform) and asks again when the window ends. The answer is
`{"cut": null}` when the window passed with nothing wrong, or `{"cut": "unsafe_frame" | "moderation_unreachable" | "frame_unreadable",
"frame_decision_id": ...}` when the provider must stop the channel and publish `live.state: cut`. Callers are checked as
POST /internal/settle's are (a Google ID token for INTERNAL_AUDIENCE from INTERNAL_INVOKERS).
"""

import logging
import re
from collections.abc import Awaitable, Callable, Sequence
from urllib.parse import urlparse

from fastapi import APIRouter, Request
from pydantic import BaseModel, Field

from live.frames import FrameSampler
from settle import _error, authorize, verify_google_token

log = logging.getLogger("media")

STREAM_ID = re.compile(r"^[0-9a-fA-F-]{36}$")


class SampleRequest(BaseModel):
    stream_id: str = Field(pattern=STREAM_ID.pattern)
    manifest: str = Field(min_length=8, max_length=2048)
    window_seconds: float | None = Field(default=None, gt=0, le=3000)


class Sampling:
    """Builds the sampler for one window from what this service has: storage, the gate client and the grabber."""

    def __init__(
        self, *, store, prefix: str, gate, grabber_for: Callable[[str], Callable[[], Awaitable[bytes | None]]], frame_seconds: float, silence_seconds: float, default_window: float
    ):
        self._store, self._prefix, self._gate, self._grabber_for = store, prefix, gate, grabber_for
        self._every, self._silence, self._default_window = frame_seconds, silence_seconds, default_window

    async def window(self, stream_id: str, manifest: str, seconds: float | None) -> dict:
        cut: dict = {}

        async def stop() -> None:  # the provider closes the channel when it reads the answer
            return None

        async def publish(data: dict) -> None:
            cut.update(reason=data["reason"], frame_decision_id=data.get("frame_decision_id"))

        sampler = FrameSampler(
            stream_id,
            grab=self._grabber_for(manifest),
            check=self._gate.check,
            stop_channel=stop,
            publish_state=publish,
            store=self._store,
            prefix=self._prefix,
            frame_seconds=self._every,
            silence_seconds=self._silence,
            window_seconds=seconds or self._default_window,
        )
        reason = await sampler.run()
        # `judged` lets the provider count a window that judged nothing as a silent one; `grab_failures` and `gate_failures` say
        # whose fault the silence is (the host's picture could not be read, or the gate did not answer).
        return {
            "cut": reason,
            "frame_decision_id": cut.get("frame_decision_id"),
            "judged": sampler.judged,
            "grab_failures": sampler.grab_failures,
            "gate_failures": sampler.gate_failures,
        }


def playable(manifest: str) -> bool:
    u = urlparse(manifest)
    return u.scheme in ("http", "https") and bool(u.hostname) and u.username is None


def router(sampling: Sampling, audience: str, invokers: Sequence[str], verify=verify_google_token) -> APIRouter:
    r = APIRouter()

    @r.post("/internal/live/sample")
    async def sample(body: SampleRequest, request: Request):
        denied = await authorize(request, audience, invokers, verify)
        if denied is not None:
            return denied
        if not playable(body.manifest):
            return _error(422, "validation_failed", "manifest must be an http(s) address")
        try:
            return await sampling.window(body.stream_id, body.manifest, body.window_seconds)
        except Exception:
            log.exception("live sampling failed", extra={"step": "live_sample", "stream": body.stream_id})
            return _error(500, "internal", "Something went wrong")

    return r
