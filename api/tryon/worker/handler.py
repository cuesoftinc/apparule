"""garment_requested -> garment_result.

Per job: the pictures come from the object store into a scratch dir, the processor builds the garment in a worker thread under the job's wall-clock
limit, and the glb, preview and design are uploaded under `<env prefix>/media/garment3d/<post or sketch id>/` (the preview and design first, the glb last,
so a glb in the store means the upload finished). The draped cloth is uploaded with them, where `tryon.service.fit` reads it from the bucket.

A failure the processor reports as `failed` is answered `failed`; the one that looks transient (ssh, timeout, connection) is tried once more. A store or
bus fault raises, and the dispatcher retries the whole handler: what is already built is reused from the local store dir, never rebuilt.
Redelivery is idempotent per job id.
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
import re
import shutil
import time
import uuid
from collections.abc import Callable
from dataclasses import dataclass
from functools import partial
from pathlib import Path

from .bounded import JobTimeout, run_bounded
from .keys import is_clean_key
from .ports import ObjectMissing, ObjectStore, ObjectTooLarge, Processor, Producer
from .results import failed_result, looks_transient, ready_result, safe_reason, split_reason
from .topics import GARMENT_RESULT

log = logging.getLogger("tryon.worker")

WEARERS = ("female", "male")
COLOUR = re.compile(r"^#[0-9a-fA-F]{6}$")
OUTPUTS = ("glb", "preview.png", "design.json", "cloth.npz")  # the cloth is moved last: it marks a job as built
GARMENT_PICTURE = "garment.jpg"  # beside them when the reading cut one wearer out of a picture of several (the reading's `garment_picture`)


def wearer_picture(sex: str) -> str:
    """The name of the other sex's cut-out beside the glb (the reading's `wearer_pictures`): `<job>.garment.male.jpg`; the render picks the shopper's own."""
    return f"garment.{sex}.jpg"


QUOTA_WAIT = (30.0, 60.0, 120.0, 300.0)  # seconds between tries while a job's quota is taken; the last repeats
TOO_LONG = "The garment took too long to build."
GAVE_UP = "The 3D service could not finish this garment; try again later."
INCOMPLETE = "The garment design was incomplete."
MAX_PICTURE_BYTES = 25 << 20


class JobRefused(Exception):
    """The request names something this worker may not touch; the text is the plain reason."""


@dataclass(frozen=True)
class Keys:
    glb: str
    preview: str
    design: str
    cloth: str  # the draped cloth `tryon.service.fit` reads, beside the glb
    garment: str  # the one wearer's picture cut out of a group photo, the try-on provider's garment (worker/isolate.py); only some garments have one


def media_prefix(images: list[str], environment: str = "") -> str:
    """Everything before `/media/` in the first picture's key. Every picture must sit under it, and under the environment's own prefix when one is configured."""
    prefix, sep, _ = images[0].partition("/media/")
    if not sep or not prefix or prefix.startswith("/"):
        raise JobRefused("The pictures are not in the media area.")
    if any(not is_clean_key(key) or not key.startswith(f"{prefix}/media/") for key in images):
        raise JobRefused("The pictures are not in the media area.")
    if environment and prefix != environment.strip("/"):
        raise JobRefused("The pictures are outside this environment.")
    return prefix


def output_keys(prefix: str, target: str, job_id: str) -> Keys:
    base = f"{prefix}/media/garment3d/{target}/{job_id}"
    return Keys(glb=f"{base}.glb", preview=f"{base}.preview.png", design=f"{base}.design.json", cloth=f"{base}.cloth.npz", garment=f"{base}.{GARMENT_PICTURE}")


def _extension(key: str) -> str:
    suffix = Path(key).suffix.lower()
    return suffix if re.fullmatch(r"\.[a-z0-9]{1,5}", suffix) else ".img"


class GarmentHandler:
    result_event = GARMENT_RESULT
    concurrent = True  # the consumer may run several garments at once (TRYON_DRAPE_CONCURRENCY); each is its own Cloud Run job

    def __init__(
        self,
        store: ObjectStore,
        producer: Producer,
        processor: Processor,
        local_dir: str | Path,
        environment_prefix: str = "",
        job_timeout: float = 3000.0,
        transient_wait: float = 30.0,
        cancel_grace: float = 20.0,
        quota_wait: tuple[float, ...] = QUOTA_WAIT,
    ):
        self._store = store
        self._producer = producer
        self._processor = processor
        self._local = Path(local_dir)
        self._environment = environment_prefix
        self._job_timeout = job_timeout
        self._transient_wait = transient_wait
        self._cancel_grace = cancel_grace
        self._quota_wait = quota_wait

    # -- the dispatcher's two entry points

    async def handle(self, data: dict, request_id: str | None) -> None:
        job_id = data["job_id"]
        try:
            prefix = media_prefix(data["images"], self._environment)
        except JobRefused as exc:
            log.warning("garment refused", extra={"job_id": job_id, "request_id": request_id})
            await self._answer(failed_result(data, str(exc)), request_id)
            return
        keys = output_keys(prefix, data["post_id"] or data["sketch_id"], job_id)
        self._local.mkdir(parents=True, exist_ok=True)

        if await self._store.exists(keys.glb):
            reading = await self._stored_reading(keys.design)
            if reading is not None:
                if not self._path(job_id, "cloth.npz").exists():
                    log.warning("garment is stored but its drape is not on this host", extra={"job_id": job_id})
                log.info("garment already built; result sent again", extra={"job_id": job_id, "request_id": request_id})
                await self._answer(
                    ready_result(data, keys.glb, keys.preview, keys.design, reading["wearer"], reading["base_colour"], reading.get("sells"), reading.get("hem_cut") is True),
                    request_id,
                )
                return
        marker = self._path(job_id, "failed.json")
        if marker.exists():
            reason = json.loads(marker.read_text()).get("reason")
            log.info("garment already failed; result sent again", extra={"job_id": job_id, "request_id": request_id})
            await self._answer(failed_result(data, reason), request_id)
            return
        if not self._built(job_id):
            reason = await self._build(data, request_id)
            if reason is not None:
                marker.write_text(json.dumps({"reason": reason}))
                await self._answer(failed_result(data, reason), request_id)
                return
        await self._publish(data, request_id, keys)

    async def fail(self, data: dict, request_id: str | None, reason: str = GAVE_UP) -> None:
        """Answers a job `failed` without building anything: the dispatcher gave up on it."""
        await self._answer(failed_result(data, reason), request_id)

    @staticmethod
    def invalid_result(data: dict, reason: str) -> dict | None:
        """A `failed` result for a request whose payload broke the schema, when its ids can still be read."""
        job, post, sketch = (_uuid(data.get(k)) for k in ("job_id", "post_id", "sketch_id"))
        return failed_result({"job_id": job, "post_id": post, "sketch_id": sketch}, reason) if job and (post or sketch) else None

    # -- steps

    def _path(self, job_id: str, suffix: str) -> Path:
        return self._local / f"{job_id}.{suffix}"

    def _split_pictures(self, job_id: str) -> None:
        split_garment_picture(self._path(job_id, "design.json"), self._path(job_id, GARMENT_PICTURE), lambda sex: self._path(job_id, wearer_picture(sex)))

    def _built(self, job_id: str) -> bool:
        return all(self._path(job_id, suffix).is_file() for suffix in OUTPUTS)

    async def _answer(self, result: dict, request_id: str | None) -> None:
        await self._producer.send(GARMENT_RESULT, result["job_id"], result, request_id)

    async def _stored_reading(self, design_key: str) -> dict | None:
        try:
            reading = json.loads(await self._store.get(design_key))
        except (ObjectMissing, ValueError):
            return None
        ok = isinstance(reading, dict) and reading.get("wearer") in WEARERS and COLOUR.match(str(reading.get("base_colour", "")))
        return reading if ok else None

    async def _build(self, data: dict, request_id: str | None) -> str | None:
        """Runs the processor into a scratch dir and moves its files into the local store; answers the plain reason when it failed, else None."""
        job_id = data["job_id"]
        started = time.monotonic()
        scratch = self._local / ".work" / f"{job_id}-{uuid.uuid4().hex[:8]}"
        try:
            try:
                images = await self._download(data["images"], scratch / "in")
            except JobRefused as exc:
                return str(exc)
            out = scratch / "out"
            deadline = started + self._job_timeout
            try:
                result = await self._run(data, images, out, deadline)
                tries = 0
                while result.get("status") == "busy":  # a taken quota is waited out, never answered as a failure
                    pause = self._quota_wait[min(tries, len(self._quota_wait) - 1)]
                    tries += 1
                    log.warning("garment waits for job quota", extra={"job_id": job_id, "request_id": request_id, "wait_s": pause})
                    await asyncio.sleep(pause)
                    shutil.rmtree(out, ignore_errors=True)
                    deadline = time.monotonic() + self._job_timeout
                    result = await self._run(data, images, out, deadline)
                if result.get("status") == "failed" and looks_transient(result.get("reason")):
                    log.warning("garment failed on something transient; trying once more", extra={"job_id": job_id, "request_id": request_id})
                    await asyncio.sleep(min(self._transient_wait, max(0.0, deadline - time.monotonic())))
                    shutil.rmtree(out, ignore_errors=True)
                    result = await self._run(data, images, out, deadline)
            except JobTimeout:
                log.error("garment timed out", extra={"job_id": job_id, "request_id": request_id, "limit_s": self._job_timeout})
                return TOO_LONG
            if result.get("status") != "ready":
                reason = safe_reason(result.get("reason"))
                log.warning("garment failed", extra={"job_id": job_id, "request_id": request_id, "error": split_reason(result.get("reason"))[0], "published": reason})
                return reason
            if result.get("wearer") not in WEARERS or not COLOUR.match(str(result.get("base_colour", ""))) or not all((out / f"{job_id}.{s}").is_file() for s in OUTPUTS):
                log.error("garment came back incomplete", extra={"job_id": job_id, "request_id": request_id})
                return INCOMPLETE
            for suffix in OUTPUTS:
                os.replace(out / f"{job_id}.{suffix}", self._path(job_id, suffix))
            self._split_pictures(job_id)
            log.info("garment built", extra={"job_id": job_id, "request_id": request_id, "seconds": round(time.monotonic() - started)})
            return None
        finally:
            await asyncio.to_thread(shutil.rmtree, scratch, True)

    async def _download(self, keys: list[str], into: Path) -> list[Path]:
        into.mkdir(parents=True, exist_ok=True)
        paths = []
        for i, key in enumerate(keys):
            path = into / f"{i}{_extension(key)}"
            try:
                path.write_bytes(await self._store.get(key, MAX_PICTURE_BYTES))
            except ObjectTooLarge:
                raise JobRefused("A picture is too large.") from None
            paths.append(path)
        return paths

    async def _run(self, job: dict, images: list[Path], out: Path, deadline: float) -> dict:
        """One processor run in a worker thread, inside what is left of the job's wall-clock limit. On the limit it asks the processor to cancel."""
        try:
            cancel = getattr(self._processor, "cancel", None)
            cancel_job = getattr(self._processor, "cancel_job", None)  # one job's cancel, so a timeout never stops the garments beside it
            if cancel_job is not None:
                cancel = partial(cancel_job, job["job_id"])
            return await run_bounded(self._processor.process, (job, images, out), deadline - time.monotonic(), cancel, self._cancel_grace)
        except JobTimeout:
            raise
        except Exception as exc:  # the processor is meant to answer, not raise; its text is not shown
            log.error("processor raised", extra={"job_id": job["job_id"], "error": type(exc).__name__})
            return {"status": "failed", "reason": f"{type(exc).__name__}: {exc}"}

    async def _publish(self, data: dict, request_id: str | None, keys: Keys) -> None:
        job_id = data["job_id"]
        reading = json.loads(self._path(job_id, "design.json").read_text())
        split_garment_picture(
            self._path(job_id, "design.json"), self._path(job_id, GARMENT_PICTURE), lambda sex: self._path(job_id, wearer_picture(sex))
        )  # a build kept from before this split
        picture = self._path(job_id, GARMENT_PICTURE)
        others = [(sex, self._path(job_id, wearer_picture(sex))) for sex in WEARERS]
        files = (
            *(
                (f"{keys.garment.removesuffix(GARMENT_PICTURE)}{wearer_picture(sex)}", path, "image/jpeg") for sex, path in others if path.is_file()
            ),  # before the glb, as the main one is
            *(((keys.garment, picture, "image/jpeg"),) if picture.is_file() else ()),
            (keys.cloth, self._path(job_id, "cloth.npz"), "application/octet-stream"),
            (keys.preview, self._path(job_id, "preview.png"), "image/png"),
            (keys.design, self._path(job_id, "design.json"), "application/json"),
            (keys.glb, self._path(job_id, "glb"), "model/gltf-binary"),  # last: its presence says the rest is there
        )
        for key, path, content_type in files:
            if not await self._store.exists(key):  # the runtime account only creates: a part kept by an earlier try is not written again
                await self._store.put(key, await asyncio.to_thread(path.read_bytes), content_type)
        await self._answer(
            ready_result(data, keys.glb, keys.preview, keys.design, reading["wearer"], reading["base_colour"], reading.get("sells"), reading.get("hem_cut") is True), request_id
        )
        log.info("garment ready", extra={"job_id": job_id, "request_id": request_id})


def split_garment_picture(design: Path, picture: Path, other: Callable[[str], Path] | None = None) -> None:
    """Moves the reading's `garment_picture` and `wearer_pictures` (base64 JPEGs) out of design.json into their own files, leaving `"isolated": true` and
    `"wearer_pictures": [the sexes]`; nothing without one."""
    import base64

    try:
        reading = json.loads(design.read_text())
    except (OSError, ValueError):
        return
    if not isinstance(reading, dict):
        return
    data = reading.pop("garment_picture", None)
    pictures = reading.pop("wearer_pictures", None)
    if not isinstance(data, str) or not data:
        return
    picture.write_bytes(base64.b64decode(data))
    kept = {}
    if isinstance(pictures, dict) and other is not None:
        for sex in WEARERS:
            if isinstance(pictures.get(sex), str) and pictures[sex]:
                other(sex).write_bytes(base64.b64decode(pictures[sex]))
                kept[sex] = True
    reading = {**reading, "isolated": True, **({"wearer_pictures": list(kept)} if kept else {})}
    design.write_text(json.dumps(reading))


def _uuid(value: object) -> str | None:
    try:
        return str(uuid.UUID(value)) if isinstance(value, str) else None
    except ValueError:
        return None
