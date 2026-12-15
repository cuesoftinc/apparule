"""The live frame sampler (docs/flows/trust-safety.md §5, flows/upload-gate.md §1).

A live stream cannot be gated before it airs, so while it airs one sampler per
stream takes a frame from the output every `frame_seconds` (LIVE_FRAME_SECONDS,
10), has api/moderation judge it as `live_frame`, and cuts the channel:

- on a frame the gate refuses, before the next frame is taken, so no further frame is scored on a stream that was
  already unsafe (the loop is one frame at a time);
- when `silence_seconds` (LIVE_GATE_SILENCE_SECONDS, 60) pass with no judged frame: `moderation_unreachable` if the gate failed to answer on
  any frame of that stretch (ours; the host takes no strike), `frame_unreadable` if every frame was a failed grab (the host's picture cannot
  be read; a normal cut with a strike).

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
GATE_UNREACHABLE = "moderation_unreachable"  # the gate did not answer: ours, the host takes no strike
FRAME_UNREADABLE = "frame_unreadable"  # no frame of the host's picture could be read: the host's, a normal cut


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
        window_seconds: float | None = None,
        stamp: Callable[[], int] = lambda: int(time.time() * 1000),
        clock: Callable[[], float] = time.monotonic,
        sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
    ):
        self.stream_id = stream_id
        self._grab, self._check, self._stop, self._publish, self._store = grab, check, stop_channel, publish_state, store
        self._base = f"{prefix.rstrip('/')}/live/{stream_id}/frames/"
        self._every, self._silence, self._check_timeout = frame_seconds, silence_seconds, check_timeout_seconds
        self._clock, self._sleep = clock, sleep
        self._window, self._stamp = window_seconds, stamp
        self._kept: list[str] = []
        self.judged = 0  # frames the gate gave a verdict on
        self.grab_failures = 0  # asks for a frame that gave no picture
        self.gate_failures = 0  # frames the gate gave no verdict on (down, slow, or not an answer)
        self.cut_reason: str | None = None

    def frame_key(self, seq: int) -> str:
        """Names are the scoring time in milliseconds, so they sort in the order the frames were scored across windows and
        restarts (api/common lists them and takes the last three)."""
        return f"{self._base}{seq:013d}.jpg"

    async def run(self) -> str | None:
        """Samples until the channel is cut (the reason is returned), the window is over (None: the caller asks again) or the
        task is cancelled when the stream ends. Time without a judged frame, whatever the cause, runs toward the silence cut."""
        answered = began = self._clock()
        stretch_gate = 0  # gate failures since the last judged frame: any of them makes the silence ours
        while self._window is None or self._clock() - began < self._window:
            started = self._clock()
            frame = await self._grab()
            if frame is None:
                # No picture could be taken (an unreadable or protected address, a dead output). A frame nobody judged is
                # not a clean one: it counts toward the same silence as a gate that does not answer, so a stream whose
                # picture cannot be read does not stay on air unwatched.
                self.grab_failures += 1
                log.warning("live frame not taken", extra={"step": "live_frame", "stream": self.stream_id, "error": "no_frame"})
            else:
                try:
                    verdict = await asyncio.wait_for(self._check(frame), self._check_timeout)
                except (GateUnavailable, TimeoutError) as exc:
                    self.gate_failures += 1
                    stretch_gate += 1
                    log.warning("live frame not judged", extra={"step": "live_frame", "stream": self.stream_id, "error": type(exc).__name__})
                else:
                    answered = self._clock()
                    stretch_gate = 0
                    self.judged += 1
                    await self._keep(frame)
                    # Anything but an allow is a cut: the live gate is safety only, so a refusal is always unsafe.
                    if verdict.get("outcome") != "allowed":
                        return await self._cut(UNSAFE_FRAME, verdict.get("decision_id"))
            if self._clock() - answered >= self._silence:
                # Silence is the platform's when the gate failed on any frame of the stretch; when every frame was a failed
                # grab, the host's picture could not be read and that is the host's doing.
                return await self._cut(GATE_UNREACHABLE if stretch_gate else FRAME_UNREADABLE, None)
            await self._sleep(max(0.0, self._every - (self._clock() - started)))
        return None

    async def _keep(self, frame: bytes) -> None:
        """Stores a scored frame and drops the one that fell out of the last three; a failure here never stops the stream's checks."""
        key = self.frame_key(self._stamp())
        try:
            await self._store.put(key, frame, "image/jpeg")
            self._kept.append(key)
            while len(self._kept) > KEEP_FRAMES:
                await self._store.delete(self._kept.pop(0))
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
