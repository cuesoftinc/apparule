"""The live frame sampler (docs/flows/trust-safety.md §5, flows/upload-gate.md §1).

A live stream cannot be gated before it airs, so while it airs one sampler per
stream takes a frame from the output every `frame_seconds` (LIVE_FRAME_SECONDS,
10), has api/moderation judge it as `live_frame`, and cuts the channel:

- on a frame the gate refuses, before the next frame is taken, so no further frame is scored on a stream that was
  already unsafe (the loop is one frame at a time);
- when the gate has not answered for `silence_seconds` (LIVE_GATE_SILENCE_SECONDS, 60) while frames were waiting to be judged.

The channel is stopped first and `live.state: cut` is published after (the contract: "an unsafe frame cuts first,
then the record changes"). The last three scored frames are kept under live/<stream>/frames/ for the staff queue:
api/common holds them as the evidence of a live report and of the report a cut files.
"""

import asyncio
import logging
import time
from collections.abc import Awaitable, Callable
from datetime import UTC, datetime

log = logging.getLogger("media")

KEEP_FRAMES = 3
STOP_ATTEMPTS = 3
UNSAFE_FRAME = "unsafe_frame"
GATE_UNREACHABLE = "moderation_unreachable"


class GateUnavailable(Exception):
    """api/moderation gave no verdict: down, slow, starting, or an answer that is not one."""


class StopFailed(Exception):
    """The provider would not stop the channel; nothing was published, so the record still says it is live."""


class FrameSampler:
    def __init__(
        self,
        stream_id: str,
        *,
        grab: Callable[[], Awaitable[bytes | None]],
        check: Callable[[bytes], Awaitable[dict]],
        stop_channel: Callable[[], Awaitable[None]],
        publish_state: Callable[[dict], Awaitable[None]],
        store,
        prefix: str,
        frame_seconds: float = 10.0,
        silence_seconds: float = 60.0,
        check_timeout_seconds: float = 30.0,
        clock: Callable[[], float] = time.monotonic,
        sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
    ):
        self.stream_id = stream_id
        self._grab, self._check, self._stop, self._publish, self._store = grab, check, stop_channel, publish_state, store
        self._base = f"{prefix.rstrip('/')}/live/{stream_id}/frames/"
        self._every, self._silence, self._check_timeout = frame_seconds, silence_seconds, check_timeout_seconds
        self._clock, self._sleep = clock, sleep
        self._seq = 0
        self.cut_reason: str | None = None

    def frame_key(self, seq: int) -> str:
        """Names sort in the order the frames were scored (api/common lists them and takes the last three)."""
        return f"{self._base}{seq:06d}.jpg"

    async def run(self) -> str | None:
        """Samples until the channel is cut (the reason is returned) or the task is cancelled when the stream ends."""
        answered = self._clock()
        while True:
            started = self._clock()
            frame = await self._grab()
            if frame is None:
                # No picture to judge (the encoder is not sending): that is the idle rule's, not the gate's silence.
                answered = self._clock()
            else:
                try:
                    verdict = await asyncio.wait_for(self._check(frame), self._check_timeout)
                except (GateUnavailable, TimeoutError) as exc:
                    log.warning("live frame not judged", extra={"step": "live_frame", "stream": self.stream_id, "error": type(exc).__name__})
                else:
                    answered = self._clock()
                    await self._keep(frame)
                    # Anything but an allow is a cut: the live gate is safety only, so a refusal is always unsafe.
                    if verdict.get("outcome") != "allowed":
                        return await self._cut(UNSAFE_FRAME, verdict.get("decision_id"))
            if self._clock() - answered >= self._silence:
                return await self._cut(GATE_UNREACHABLE, None)
            await self._sleep(max(0.0, self._every - (self._clock() - started)))

    async def _keep(self, frame: bytes) -> None:
        """Stores a scored frame and drops the one that fell out of the last three; a failure here never stops the stream's checks."""
        self._seq += 1
        try:
            await self._store.put(self.frame_key(self._seq), frame, "image/jpeg")
            if self._seq > KEEP_FRAMES:
                await self._store.delete(self.frame_key(self._seq - KEEP_FRAMES))
        except Exception as exc:
            log.warning("live frame not kept", extra={"step": "live_frame", "stream": self.stream_id, "error": type(exc).__name__})

    async def _cut(self, reason: str, decision_id: str | None) -> str:
        for attempt in range(STOP_ATTEMPTS):
            try:
                await self._stop()
                break
            except Exception as exc:
                log.error("live channel not stopped", extra={"step": "live_cut", "stream": self.stream_id, "attempt": attempt + 1, "error": type(exc).__name__})
                if attempt == STOP_ATTEMPTS - 1:
                    raise StopFailed(self.stream_id) from exc
                await self._sleep(1.0)
        self.cut_reason = reason
        data = {"stream_id": self.stream_id, "state": "cut", "at": datetime.now(UTC).isoformat().replace("+00:00", "Z"), "reason": reason}
        if decision_id:
            data["frame_decision_id"] = decision_id
        await self._publish(data)
        log.warning("live stream cut", extra={"step": "live_cut", "stream": self.stream_id, "reason": reason})
        return reason
