"""The Google Transcoder adapter (TRANSCODER=gcp). A request copies the clip to the raw bucket and starts a job from the
template, writing to the HLS bucket; the job's Pub/Sub notification reaches `on_job`, which copies the ladder to
`<output prefix>` in the main bucket, where common reads `master.m3u8` and `poster.jpg`, and answers
media.transcode_result. The Pulumi job templates cannot carry sprite sheets, so the poster and the duration come from one
ffmpeg read of the clip at submit, which also adds a silent audio track to a clip without one and picks the portrait template
for a portrait clip. The job's labels carry what the answer needs, so no state is kept here."""

import asyncio
import base64
import binascii
import json
import logging
import re
from typing import Protocol

from app.config import Settings
from kafka import topics
from kafka.producer import Producer
from storage import ObjectStore
from transcode.ffmpeg import FAILED, UNSUPPORTED, Prepared, prepare_clip

log = logging.getLogger("media")

API = "https://transcoder.googleapis.com/v1"
MASTER = "master.m3u8"
_CODEC = re.compile(r"codec|unsupported|format|stream", re.IGNORECASE)


class TemplateMissing(Exception):
    """The Transcoder has no job template of this name (NOT_FOUND)."""

    def __init__(self, template_id: str):
        super().__init__(f"job template {template_id} not found")
        self.template_id = template_id


class TranscoderApi(Protocol):
    async def create_job(self, template_id: str, input_uri: str, output_uri: str, labels: dict[str, str]) -> str: ...

    async def get_job(self, name: str) -> dict: ...


class Blobs(Protocol):
    async def get(self, bucket: str, key: str) -> bytes: ...

    async def put(self, bucket: str, key: str, data: bytes, content_type: str) -> None: ...

    async def list(self, bucket: str, prefix: str) -> list[str]: ...

    async def copy(self, src_bucket: str, src_key: str, dst_bucket: str, dst_key: str) -> None: ...


class RestTranscoderApi:
    """The Transcoder REST API with Application Default Credentials (the service's own account)."""

    def __init__(self, project: str, location: str, session=None):
        if session is None:
            import google.auth
            from google.auth.transport.requests import AuthorizedSession

            credentials, default_project = google.auth.default(scopes=["https://www.googleapis.com/auth/cloud-platform"])
            session = AuthorizedSession(credentials)
            project = project or default_project or ""
        if not project:
            raise ValueError("TRANSCODER_PROJECT is not set and the credentials name no project")
        self._session = session
        self._parent = f"projects/{project}/locations/{location}"

    @property
    def parent(self) -> str:
        return self._parent

    async def create_job(self, template_id: str, input_uri: str, output_uri: str, labels: dict[str, str]) -> str:
        body = {"templateId": template_id, "inputUri": input_uri, "outputUri": output_uri, "labels": labels}
        response = await asyncio.to_thread(self._session.post, f"{API}/{self._parent}/jobs", json=body, timeout=30)
        if _template_missing(response):
            raise TemplateMissing(template_id)
        response.raise_for_status()
        return response.json()["name"]

    async def get_job(self, name: str) -> dict:
        response = await asyncio.to_thread(self._session.get, f"{API}/{name}", timeout=30)
        response.raise_for_status()
        return response.json()


def _template_missing(response) -> bool:
    """A job refused because its template does not exist: NOT_FOUND (404), or a 400 that says the template is not found."""
    if response.status_code == 404:
        return True
    try:
        error = response.json().get("error") or {}
    except ValueError:
        error = {}
    if error.get("status") == "NOT_FOUND":
        return True
    message = str(error.get("message") or "")
    return response.status_code == 400 and bool(re.search(r"template", message, re.I)) and bool(re.search(r"not (be )?found|does not exist", message, re.I))


class GcsBlobs:
    """Cloud Storage across buckets with Application Default Credentials."""

    def __init__(self):
        from google.cloud import storage

        self._client = storage.Client()

    async def get(self, bucket: str, key: str) -> bytes:
        return await asyncio.to_thread(self._client.bucket(bucket).blob(key).download_as_bytes)

    async def put(self, bucket: str, key: str, data: bytes, content_type: str) -> None:
        await asyncio.to_thread(self._client.bucket(bucket).blob(key).upload_from_string, data, content_type=content_type)

    async def list(self, bucket: str, prefix: str) -> list[str]:
        return await asyncio.to_thread(lambda: [b.name for b in self._client.list_blobs(bucket, prefix=prefix)])

    async def copy(self, src_bucket: str, src_key: str, dst_bucket: str, dst_key: str) -> None:
        source = self._client.bucket(src_bucket)
        await asyncio.to_thread(source.copy_blob, source.blob(src_key), self._client.bucket(dst_bucket), dst_key)


# A clip whose short edge reaches this takes the template with a 1080 rung.
HD_EDGE = 1080


def template_for(settings: Settings, prepared: Prepared) -> str:
    """The job template for a clip: portrait or landscape by its shape (the landscape one until a portrait one is
    named), and the one with a 1080 rung when the clip is 1080 or more on its short edge and such a template is named."""
    portrait = prepared.portrait and bool(settings.transcoder_template_portrait)
    base = settings.transcoder_template_portrait if portrait else settings.transcoder_template
    hd = settings.transcoder_template_portrait_hd if portrait else settings.transcoder_template_hd
    return hd if hd and prepared.short_edge >= HD_EDGE else base


def templates_for(settings: Settings, prepared: Prepared) -> list[str]:
    """The templates to try in order: the one template_for names, the same shape without the 1080 rung, then the template
    production ran before the r2 ladder (TRANSCODER_TEMPLATE_FALLBACK*). The code can deploy before cuesoft-iac creates
    the r2 templates, or a partial apply can name one that is missing; a job then starts from the next template rather
    than failing."""
    portrait = prepared.portrait and bool(settings.transcoder_template_portrait)
    base = settings.transcoder_template_portrait if portrait else settings.transcoder_template
    fallback = (prepared.portrait and settings.transcoder_template_portrait_fallback) or settings.transcoder_template_fallback
    chain = [template_for(settings, prepared), base, fallback]
    return [t for i, t in enumerate(chain) if t and t not in chain[:i]]


def job_id_of(message: dict) -> str | None:
    """The job name in a Pub/Sub push body ({"message": {"data": base64 of the job notification}}), or None."""
    try:
        data = json.loads(base64.b64decode(message["message"]["data"]))
    except (KeyError, TypeError, ValueError, binascii.Error):
        return None
    job = data.get("job", data) if isinstance(data, dict) else {}
    name = job.get("name") if isinstance(job, dict) else None
    return name if isinstance(name, str) and "/jobs/" in name else None


class GcpTranscoder:
    def __init__(self, settings: Settings, api: TranscoderApi, blobs: Blobs, store: ObjectStore, producer: Producer):
        self._settings = settings
        self._api = api
        self._blobs = blobs
        self._store = store
        self._producer = producer
        self._prefix = settings.storage_prefix.rstrip("/")

    def _work_prefix(self, job_id: str) -> str:
        return f"{self._prefix}/{job_id}/"

    async def submit(self, msg: dict, request_id: str | None, clip: bytes, cover: bytes | None) -> str:
        """Reads the clip, keeps its poster (the chosen cover, else a still) and duration, copies it to the raw bucket and
        starts the job; the answer is sent when the job reports. Raises TranscodeError for a clip that cannot be read."""
        job = msg["job_id"]
        raw, hls = self._settings.transcoder_raw_bucket, self._settings.transcoder_hls_bucket
        prepared = await prepare_clip(self._settings, clip, msg["purpose"])
        still, duration, clip = prepared.poster, prepared.duration_ms, prepared.clip
        out = f"{self._prefix}/media/video/{msg['post_id']}/"
        # The template makes the ladder only: the poster is written now, the ladder is copied beside it when the job ends.
        await self._store.put(out + "poster.jpg", cover or still, "image/jpeg")
        source = f"{self._work_prefix(job)}source"
        await self._blobs.put(raw, source, clip, prepared.content_type or msg["source"]["object"].get("content_type") or "video/mp4")
        labels = {"job_id": job, "post_id": msg["post_id"], "purpose": msg["purpose"], "duration_ms": str(duration)}
        if request_id:
            labels["request_id"] = request_id
        name = await self._create(templates_for(self._settings, prepared), f"gs://{raw}/{source}", f"gs://{hls}/{self._work_prefix(job)}", labels)
        log.info("transcode submitted", extra={"step": "transcode", "job_id": job, "provider_job": name})
        return name

    async def _create(self, templates: list[str], input_uri: str, output_uri: str, labels: dict[str, str]) -> str:
        """Starts the job from the first template that exists; a missing one is logged and the next tried."""
        for i, template in enumerate(templates):
            try:
                return await self._api.create_job(template, input_uri, output_uri, labels)
            except TemplateMissing:
                if i == len(templates) - 1:
                    raise
                log.warning(
                    "transcode template missing, trying the next",
                    extra={"step": "transcode", "job_id": labels["job_id"], "template": template, "next": templates[i + 1]},
                )
        raise TemplateMissing("")

    async def on_job(self, name: str) -> None:
        """A job's notification: nothing while it runs; the ladder copied in and `ready`, or `failed`, once it ends.
        Raises on a storage or API fault, so the push is retried."""
        job = await self._api.get_job(name)
        state = job.get("state")
        labels = job.get("labels") or {}
        if state not in ("SUCCEEDED", "FAILED") or not labels.get("job_id") or not labels.get("post_id"):
            return
        request_id = labels.get("request_id")
        if state == "FAILED":
            detail = json.dumps(job.get("error") or {})
            log.warning("transcode failed", extra={"step": "transcode", "job_id": labels["job_id"], "provider_job": name, "detail": detail[:300]})
            code = UNSUPPORTED if _CODEC.search(detail) else FAILED
            await self._fail(labels, code, request_id)
            return
        await self._finish(name, labels, request_id)

    async def _finish(self, name: str, labels: dict, request_id: str | None) -> None:
        job, post = labels["job_id"], labels["post_id"]
        hls = self._settings.transcoder_hls_bucket
        source_prefix = self._work_prefix(job)
        out = f"{self._prefix}/media/video/{post}/"
        keys = [k for k in await self._blobs.list(hls, source_prefix) if not k.endswith("/")]
        names = {k.removeprefix(source_prefix): k for k in keys}
        duration = labels.get("duration_ms", "")
        if MASTER not in names or not any(n.endswith(".ts") for n in names) or not duration.isdigit():
            log.warning("transcode output incomplete", extra={"step": "transcode", "job_id": job, "files": len(names)})
            await self._fail(labels, FAILED, request_id)
            return
        for rel, key in names.items():
            await self._blobs.copy(hls, key, self._store.bucket, out + rel)
        await self._producer.send(
            topics.TRANSCODE_RESULT,
            job,
            {
                "job_id": job,
                "post_id": post,
                "state": "ready",
                "provider_job": name,
                "hls_prefix": out,
                "poster": {"bucket": self._store.bucket, "key": out + "poster.jpg", "content_type": "image/jpeg"},
                "duration_ms": max(1, int(duration)),
            },
            request_id,
        )
        log.info("transcode ready", extra={"step": "transcode", "job_id": job, "files": len(names)})

    async def _fail(self, labels: dict, code: str, request_id: str | None) -> None:
        await self._producer.send(
            topics.TRANSCODE_RESULT,
            labels["job_id"],
            {"job_id": labels["job_id"], "post_id": labels["post_id"], "state": "failed", "error_code": code},
            request_id,
        )
