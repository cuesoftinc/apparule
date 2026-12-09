"""garment_requested -> garment_result.

Per job: the pictures come from the object store into a scratch dir, the processor builds the garment in a worker thread under the job's wall-clock
limit, and the glb, preview and design are uploaded under `<env prefix>/media/garment3d/<post or sketch id>/` (the preview and design first, the glb last,
so a glb in the store means the upload finished). The draped cloth and the design stay in the local store dir where `tryon.service.fit` reads them.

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
from dataclasses import dataclass
from pathlib import Path

from .ports import ObjectMissing, ObjectStore, Processor, Producer
from .results import failed_result, looks_transient, plain_reason, ready_result
from .topics import GARMENT_RESULT

log = logging.getLogger("tryon.worker")

WEARERS = ("female", "male")
COLOUR = re.compile(r"^#[0-9a-fA-F]{6}$")
OUTPUTS = ("glb", "preview.png", "design.json", "cloth.npz")  # the cloth is moved last: it marks a job as built
TOO_LONG = "The garment took too long to build."
GAVE_UP = "The 3D service could not finish this garment; try again later."
INCOMPLETE = "The garment design was incomplete."


class JobRefused(Exception):
    """The request names something this worker may not touch; the text is the plain reason."""


@dataclass(frozen=True)
class Keys:
    glb: str
    preview: str
    design: str


def media_prefix(images: list[str], environment: str = "") -> str:
    """Everything before `/media/` in the first picture's key. Every picture must sit under it, and under the environment's own prefix when one is configured."""
    prefix, sep, _ = images[0].partition("/media/")
    if not sep or not prefix or prefix.startswith("/"):
        raise JobRefused("The pictures are not in the media area.")
    if any(".." in key.split("/") or not key.startswith(f"{prefix}/media/") for key in images):
        raise JobRefused("The pictures are not in the media area.")
    if environment and prefix != environment.strip("/"):
        raise JobRefused("The pictures are outside this environment.")
    return prefix


def output_keys(prefix: str, target: str, job_id: str) -> Keys:
    base = f"{prefix}/media/garment3d/{target}/{job_id}"
    return Keys(glb=f"{base}.glb", preview=f"{base}.preview.png", design=f"{base}.design.json")


class JobTimeout(Exception):
    pass


def _extension(key: str) -> str:
    suffix = Path(key).suffix.lower()
    return suffix if re.fullmatch(r"\.[a-z0-9]{1,5}", suffix) else ".img"


class GarmentHandler:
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
    ):
        self._store = store
        self._producer = producer
        self._processor = processor
        self._local = Path(local_dir)
        self._environment = environment_prefix
        self._job_timeout = job_timeout
        self._transient_wait = transient_wait
        self._cancel_grace = cancel_grace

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
                await self._answer(ready_result(data, keys.glb, keys.preview, keys.design, reading["wearer"], reading["base_colour"]), request_id)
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

    # -- steps

    def _path(self, job_id: str, suffix: str) -> Path:
        return self._local / f"{job_id}.{suffix}"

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
            images = await self._download(data["images"], scratch / "in")
            out = scratch / "out"
            deadline = started + self._job_timeout
            try:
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
                reason = plain_reason(result.get("reason"))
                log.warning("garment failed", extra={"job_id": job_id, "request_id": request_id, "reason": reason})
                return reason
            if result.get("wearer") not in WEARERS or not COLOUR.match(str(result.get("base_colour", ""))) or not all((out / f"{job_id}.{s}").is_file() for s in OUTPUTS):
                log.error("garment came back incomplete", extra={"job_id": job_id, "request_id": request_id})
                return INCOMPLETE
            for suffix in OUTPUTS:
                os.replace(out / f"{job_id}.{suffix}", self._path(job_id, suffix))
            log.info("garment built", extra={"job_id": job_id, "request_id": request_id, "seconds": round(time.monotonic() - started)})
            return None
        finally:
            await asyncio.to_thread(shutil.rmtree, scratch, True)

    async def _download(self, keys: list[str], into: Path) -> list[Path]:
        into.mkdir(parents=True, exist_ok=True)
        paths = []
        for i, key in enumerate(keys):
            path = into / f"{i}{_extension(key)}"
            path.write_bytes(await self._store.get(key))
            paths.append(path)
        return paths

    async def _run(self, job: dict, images: list[Path], out: Path, deadline: float) -> dict:
        """One processor run in a worker thread, inside what is left of the job's wall-clock limit. On the limit it asks the processor to cancel."""
        left = deadline - time.monotonic()
        if left <= 0:
            raise JobTimeout
        future = asyncio.get_running_loop().run_in_executor(None, self._processor.process, job, images, out)
        done, _ = await asyncio.wait({future}, timeout=left)
        if not done:
            cancel = getattr(self._processor, "cancel", None)
            if cancel is not None:
                cancel()
            await asyncio.wait({future}, timeout=self._cancel_grace)
            future.add_done_callback(lambda f: f.cancelled() or f.exception())  # never reported as unretrieved
            raise JobTimeout
        try:
            return future.result()
        except Exception as exc:  # the processor is meant to answer, not raise
            return {"status": "failed", "reason": f"{type(exc).__name__}: {exc}"}

    async def _publish(self, data: dict, request_id: str | None, keys: Keys) -> None:
        job_id = data["job_id"]
        reading = json.loads(self._path(job_id, "design.json").read_text())
        files = (
            (keys.preview, self._path(job_id, "preview.png"), "image/png"),
            (keys.design, self._path(job_id, "design.json"), "application/json"),
            (keys.glb, self._path(job_id, "glb"), "model/gltf-binary"),  # last: its presence says the rest is there
        )
        for key, path, content_type in files:
            await self._store.put(key, await asyncio.to_thread(path.read_bytes), content_type)
        await self._answer(ready_result(data, keys.glb, keys.preview, keys.design, reading["wearer"], reading["base_colour"]), request_id)
        log.info("garment ready", extra={"job_id": job_id, "request_id": request_id})
