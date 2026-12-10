"""media.transcode_requested -> media.transcode_result. A clip that cannot be
transcoded answers `failed` at once (retrying cannot help); a storage or broker
fault raises, so the consumer retries and, if it keeps failing, answers
`provider_unavailable` through `on_failure`."""

import logging
import time
import uuid
from collections.abc import Awaitable, Callable

from app.config import Settings
from kafka import topics
from kafka.producer import Producer
from storage import ObjectStore
from transcode.ffmpeg import FAILED, Ladder, TranscodeError, make_ladder
from transcode.gcp import GcpTranscoder

log = logging.getLogger("media")

# The upload kinds whose clips may be transcoded straight from tmp/.
CLIP_KINDS = ("reel", "story", "ad_creative")

MakeLadder = Callable[[Settings, bytes, str], Awaitable[Ladder]]


class Worker:
    def __init__(self, settings: Settings, store: ObjectStore, producer: Producer, make: MakeLadder = make_ladder, gcp: GcpTranscoder | None = None):
        self._settings = settings
        self._store = store
        self._producer = producer
        self._make = make
        self._gcp = gcp
        self._prefix = settings.storage_prefix.rstrip("/")

    def output_prefix(self, msg: dict) -> str:
        return msg.get("output_prefix") or f"{self._prefix}/media/video/{msg['post_id']}/"

    def _owned(self, msg: dict) -> str | None:
        """Why the request names something this job may not read or write, or None.
        The source is the Reel's own copy under media/source/<post id>/, an
        upload in tmp/ of a clip kind, or a replay's recording under live/; the output is exactly media/video/<post id>/."""
        try:
            post = str(uuid.UUID(str(msg["post_id"])))
        except ValueError:
            return "post id is not a UUID"
        source = msg["source"]["object"]
        key = source["key"]
        if ".." in key or source["bucket"] != self._store.bucket:
            return "source outside this environment"
        own = f"{self._prefix}/media/source/{post}/"
        uploads = tuple(f"{self._prefix}/tmp/{kind}/" for kind in CLIP_KINDS)
        # A replay's source is the live recording, written by the live provider under live/<stream id>/.
        recordings = f"{self._prefix}/live/"
        if not (key.startswith(own) or key.startswith(uploads) or (msg["purpose"] == "replay" and key.startswith(recordings))):
            return "source outside this environment"
        if self.output_prefix(msg) != f"{self._prefix}/media/video/{post}/":
            return "output outside media/video/<post id>/"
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
        if self._gcp is not None:
            try:
                await self._gcp.submit(msg, request_id, clip, await self._cover(msg, self.output_prefix(msg)))
            except TranscodeError as exc:
                log.warning("transcode failed", extra={"step": "transcode", "job_id": job, "code": exc.code, "detail": str(exc)})
                await self._fail(msg, exc.code, request_id)
            return
        try:
            ladder = await self._make(self._settings, clip, msg["purpose"])
        except TranscodeError as exc:
            log.warning("transcode failed", extra={"step": "transcode", "job_id": job, "code": exc.code, "detail": str(exc)})
            await self._fail(msg, exc.code, request_id)
            return
        prefix = self.output_prefix(msg)
        cover = await self._cover(msg, prefix)
        if cover is not None:
            ladder.files["poster.jpg"] = (cover, "image/jpeg")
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

    async def _cover(self, msg: dict, prefix: str) -> bytes | None:
        """The still the person chose, taken by the upload gateway from the clip they kept, when it
        sits where common copied it (`<output prefix>upload-poster.jpg`) and is a JPEG; else None
        and ffmpeg's own poster stands."""
        poster = msg["source"].get("poster")
        if not poster or poster.get("bucket") != self._store.bucket or poster.get("key") != prefix + "upload-poster.jpg":
            return None
        try:
            data = await self._store.get(poster["key"])
        except Exception:
            log.warning("cover not read", extra={"step": "transcode", "job_id": msg["job_id"]})
            return None
        return data if data[:3] == b"\xff\xd8\xff" else None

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
