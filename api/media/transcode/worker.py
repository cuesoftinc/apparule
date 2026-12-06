"""media.transcode_requested -> media.transcode_result. A clip that cannot be
transcoded answers `failed` at once (retrying cannot help); a storage or broker
fault raises, so the consumer retries and, if it keeps failing, answers
`provider_unavailable` through `on_failure`."""

import logging
import time
from collections.abc import Awaitable, Callable

from app.config import Settings
from kafka import topics
from kafka.producer import Producer
from storage import ObjectStore
from transcode.ffmpeg import FAILED, Ladder, TranscodeError, make_ladder

log = logging.getLogger("media")

MakeLadder = Callable[[Settings, bytes, str], Awaitable[Ladder]]


class Worker:
    def __init__(self, settings: Settings, store: ObjectStore, producer: Producer, make: MakeLadder = make_ladder):
        self._settings = settings
        self._store = store
        self._producer = producer
        self._make = make
        self._prefix = settings.storage_prefix.rstrip("/")

    def output_prefix(self, msg: dict) -> str:
        return msg.get("output_prefix") or f"{self._prefix}/media/video/{msg['post_id']}/"

    def _owned(self, msg: dict) -> str | None:
        """Why the request names something this job may not read or write, or None."""
        source = msg["source"]["object"]
        out = self.output_prefix(msg)
        if source["bucket"] != self._store.bucket or not source["key"].startswith(f"{self._prefix}/") or ".." in source["key"]:
            return "source outside this environment"
        if not out.startswith(f"{self._prefix}/media/video/") or ".." in out or not out.endswith("/"):
            return "output outside media/video/"
        return None

    async def on_request(self, msg: dict, request_id: str | None) -> None:
        started = time.monotonic()
        job, post = msg["job_id"], msg["post_id"]
        refused = self._owned(msg)
        if refused:
            log.warning("transcode refused", extra={"step": "transcode", "job_id": job, "reason": refused})
            await self._fail(msg, FAILED, request_id)
            return
        clip = await self._store.get(msg["source"]["object"]["key"])
        try:
            ladder = await self._make(self._settings, clip, msg["purpose"])
        except TranscodeError as exc:
            log.warning("transcode failed", extra={"step": "transcode", "job_id": job, "code": exc.code, "detail": str(exc)})
            await self._fail(msg, exc.code, request_id)
            return
        prefix = self.output_prefix(msg)
        for name, (data, content_type) in ladder.files.items():
            await self._store.put(prefix + name, data, content_type)
        await self._producer.send(
            topics.TRANSCODE_RESULT,
            job,
            {
                "job_id": job,
                "post_id": post,
                "state": "ready",
                "provider_job": f"ffmpeg:{ladder.run_id}",
                "hls_prefix": prefix,
                "poster": {"bucket": self._store.bucket, "key": prefix + "poster.jpg", "content_type": "image/jpeg"},
                "duration_ms": ladder.duration_ms,
            },
            request_id,
        )
        log.info("transcode ready", extra={"step": "transcode", "job_id": job, "rungs": ladder.rungs, "files": len(ladder.files), "ms": round((time.monotonic() - started) * 1000)})

    async def on_failure(self, event: str, msg: dict, request_id: str | None) -> None:
        """The handler kept failing on storage or the broker: the job fails as provider_unavailable."""
        await self._fail(msg, "provider_unavailable", request_id)

    async def _fail(self, msg: dict, code: str, request_id: str | None) -> None:
        await self._producer.send(
            topics.TRANSCODE_RESULT,
            msg["job_id"],
            {"job_id": msg["job_id"], "post_id": msg["post_id"], "state": "failed", "error_code": code},
            request_id,
        )
