"""The heavy steps, run by Cloud Run jobs: this process reads the pictures, asks a job to do the work and fetches what it wrote.

Everything between the two travels through the bucket under `<env prefix>/compute/tryon-jobs/` (a day's lifetime): the request the job reads, the files and the answer it writes.
The runtime accounts only create objects, so every key is written once and an answer already in the bucket is read, never made twice (a redelivered job reuses its first drape).

  drape  (GPU job)   garment_requested -> `<job id>/out/<job id>.{glb,preview.png,design.json,cloth.npz}` and `<job id>/result.json`
  body   (CPU job)   a render job's measures and look -> `<job id>/body.jpg` (or `<job id>/body-result.json` with the reason)
  fit    (CPU job)   POST /v1/fit -> the fitted glb under `media/garment3d/fit/` (see tryon/fitstore.py)
"""

from __future__ import annotations

import hashlib
import json
import logging
import re
import threading
import time
from collections import deque
from collections.abc import Callable
from pathlib import Path

from .blobs import Blobs, put_new
from .cloudrun import QuotaBusy, RunJobs
from .config import Config
from .handler import OUTPUTS
from .ports import ObjectMissing
from .runner import StageError

log = logging.getLogger("tryon.worker")

NO_ANSWER = "The garment job ended without an answer"
SAFE = re.compile(r"^[A-Za-z0-9_-]{1,80}$")  # as tryon.service.SAFE, which needs numpy
LOOK_NAME = re.compile(r"^[a-z_]{1,24}$")  # as tryon.head.NAME
MEASURE_KEYS = ("height", "bust", "waist", "hips")  # as tryon.post3d.MEASURE_KEYS
FIT_WINDOW = 600  # seconds: a fit job that has left neither a fit nor a failure by then is started again


def jobs_root(prefix: str) -> str:
    return f"{prefix.strip('/')}/compute/tryon-jobs"


def _json(blobs: Blobs, key: str) -> dict | None:
    try:
        value = json.loads(blobs.get(key))
    except (ObjectMissing, ValueError):
        return None
    return value if isinstance(value, dict) else None


def run_to_end(
    jobs: RunJobs,
    job: str,
    env: dict[str, str],
    timeout: float,
    limit: float,
    cancelled: threading.Event | None = None,
    started: Callable[[object], None] | None = None,
    leaving: threading.Event | None = None,
) -> None:
    """Starts the job (or joins the execution already running for this request) and waits for it.

    A joined execution belongs to another worker, which may be leaving and cancel it (a deploy): when it ends without success it is started once more."""
    execution = jobs.start(job, env, timeout)
    if started is not None:
        started(execution)
    try:
        jobs.wait(execution, limit, cancelled, leaving)
    except QuotaBusy:
        raise
    except StageError:
        if not getattr(execution, "adopted", False) or (cancelled is not None and cancelled.is_set()) or (leaving is not None and leaving.is_set()):
            raise
        log.warning("a joined job execution ended without success; starting it again", extra={"execution": execution.short})
        execution = jobs.start(job, env, timeout)
        if started is not None:
            started(execution)
        jobs.wait(execution, limit, cancelled, leaving)


class RemoteGarments:
    """The `Processor` of the garment handler when a job drapes: the design is read here from the pictures already fetched; the job does GarmentCode and the drape."""

    def __init__(
        self,
        blobs: Blobs,
        jobs: RunJobs,
        reader: Callable[..., dict],
        prefix: str,
        job: str,
        limit: float,
        per_minute: int = 0,
        now: Callable[[], float] = time.monotonic,
        sleep: Callable[[float], None] = time.sleep,
        job_env: dict[str, str] | None = None,
    ):
        self._blobs, self._jobs, self._reader, self._job_env = blobs, jobs, reader, dict(job_env or {})
        self._root, self._job, self._limit = jobs_root(prefix), job, limit
        self._per_minute, self._now, self._sleep = per_minute, now, sleep
        self._starts: deque[float] = deque()
        self._lock = threading.Lock()
        self._running: dict[str, threading.Event] = {}  # one cancel flag per drape in flight: many run at once
        self._stopped = False
        self._leaving = threading.Event()

    def cancel(self) -> None:
        """The worker is leaving: every drape stops being waited for, and its job execution keeps running (its request is redelivered and the next worker joins it)."""
        with self._lock:
            self._stopped = True
            self._leaving.set()
            for event in self._running.values():
                event.set()

    def cancel_job(self, job_id: str) -> None:
        with self._lock:
            if job_id in self._running:
                self._running[job_id].set()

    def _begin(self, job_id: str) -> threading.Event:
        event = threading.Event()
        with self._lock:
            if self._stopped:
                event.set()
            self._running[job_id] = event
        return event

    def _end(self, job_id: str, event: threading.Event) -> None:
        with self._lock:
            if self._running.get(job_id) is event:
                del self._running[job_id]

    def _wait_for_start(self, cancelled: threading.Event) -> None:
        """Blocks until this worker may start another execution (at most `per_minute` in any 60 s); raises StageError when cancelled meanwhile."""
        while self._per_minute > 0:
            with self._lock:
                now = self._now()
                while self._starts and now - self._starts[0] >= 60:
                    self._starts.popleft()
                if len(self._starts) < self._per_minute:
                    self._starts.append(now)
                    return
                wait = 60 - (now - self._starts[0])
            if cancelled.is_set():
                raise StageError("The job was cancelled")
            self._sleep(min(max(wait, 0.0), 1.0))

    def process(self, job: dict, image_paths: list[Path], out_dir: Path) -> dict:
        job_id = job["job_id"]
        cancelled = self._begin(job_id)
        try:
            return self._process(job, job_id, image_paths, out_dir, cancelled)
        finally:
            self._end(job_id, cancelled)

    def _process(self, job: dict, job_id: str, image_paths: list[Path], out_dir: Path, cancelled: threading.Event) -> dict:
        base = f"{self._root}/{job_id}"
        result = _json(self._blobs, f"{base}/result.json")
        if result is None:
            try:
                reading = self._reader(
                    image_paths,
                    job.get("wearer_hint"),
                    title=job.get("title"),
                    context=job.get("context"),
                    category=job.get("category"),
                    garment_length_cm=job.get("garment_length_cm"),
                )
            except Exception as exc:  # noqa: BLE001  the reason is typed for results.safe_reason
                return {"job_id": job_id, "status": "failed", "reason": f"{type(exc).__name__}: {exc}"}
            put_new(self._blobs, f"{base}/request.json", json.dumps({"job": job, "reading": reading}).encode(), "application/json")
            try:
                self._wait_for_start(cancelled)
                run_to_end(
                    self._jobs,
                    self._job,
                    {**self._job_env, "TRYON_JOB_REQUEST": f"{base}/request.json"},
                    self._limit,
                    self._limit + 60,
                    cancelled,
                    lambda execution: log.info("drape job started", extra={"job_id": job_id, "execution": execution.short, "joined": execution.adopted}),
                    self._leaving,
                )
            except QuotaBusy as exc:
                return {"job_id": job_id, "status": "busy", "reason": str(exc)}  # not a failure: the handler asks again later
            except StageError as exc:
                return {"job_id": job_id, "status": "failed", "reason": f"StageError: {exc}"}
            result = _json(self._blobs, f"{base}/result.json")
            if result is None:
                return {"job_id": job_id, "status": "failed", "reason": f"StageError: {NO_ANSWER}"}
        if result.get("status") != "ready":
            return {"job_id": job_id, "status": "failed", "reason": str(result.get("reason") or "StageError: The cloth drape failed")}
        out_dir.mkdir(parents=True, exist_ok=True)
        for suffix in OUTPUTS:
            (out_dir / f"{job_id}.{suffix}").write_bytes(self._blobs.get(f"{base}/out/{job_id}.{suffix}"))
        return {"job_id": job_id, "status": "ready", "wearer": result["wearer"], "base_colour": result["base_colour"], "reason": ""}


class RemoteBody:
    """`person_body` of the render handler: the front portrait of the shopper's 3D body, drawn by the body job (Anny and torch). The FASHN call stays in this process."""

    def __init__(self, blobs: Blobs, jobs: RunJobs, prefix: str, job: str, limit: float):
        self._blobs, self._jobs = blobs, jobs
        self._root, self._job, self._limit = jobs_root(prefix), job, limit

    def __call__(self, job: dict) -> bytes:
        base = f"{self._root}/{job['job_id']}"
        if not self._blobs.exists(f"{base}/body.jpg"):
            request = {"job_id": job["job_id"], "measures": job["measures"], "look": job["look"]}
            put_new(self._blobs, f"{base}/body-request.json", json.dumps(request).encode(), "application/json")
            run_to_end(self._jobs, self._job, {"TRYON_JOB_KIND": "body", "TRYON_JOB_REQUEST": f"{base}/body-request.json"}, self._limit, self._limit)
        if not self._blobs.exists(f"{base}/body.jpg"):
            answer = _json(self._blobs, f"{base}/body-result.json") or {}
            raise StageError(str(answer.get("reason") or "The body picture could not be made"))
        return self._blobs.get(f"{base}/body.jpg")


def fit_look(raw: object) -> dict | None:
    """The hairstyle, hair colour and skin tone of a fit request, or None when it names none; a malformed look is the caller's error.

    The skin tone is optional: an older caller sends none."""
    if not raw:
        return None
    if not isinstance(raw, dict) or not all(isinstance(raw.get(k), str) and LOOK_NAME.match(raw[k]) for k in ("hair", "hair_colour")):
        raise ValueError("look needs a hair style and a hair colour")
    tone = raw.get("skin_tone")
    if tone is not None and not (isinstance(tone, str) and LOOK_NAME.match(tone)):
        raise ValueError("look needs a skin tone name")
    return {"hair": raw["hair"], "hair_colour": raw["hair_colour"], **({"skin_tone": tone} if tone else {})}


FIT_VERSION = "own-body-2"  # bumped when the body a fit is composed of changes: 2 wears the base tee and shorts the garment leaves bare; 1 was the Measure body


def fit_hash(measures: dict, wearer: str, look: dict | None = None) -> str:
    """Names a body: the four measures to a tenth of a centimetre, the wearer, its hair and skin tone, so a new hairstyle or tone is a new fit.

    It also names how the body is composed (FIT_VERSION), so a fit made before the Measure body stays behind instead of being shown again."""
    text = json.dumps(
        [
            FIT_VERSION,
            wearer,
            *(round(float(measures[k]), 1) for k in MEASURE_KEYS),
            *([look["hair"], look["hair_colour"], *([look["skin_tone"]] if look.get("skin_tone") else [])] if look else []),
        ]
    )
    return hashlib.sha256(text.encode()).hexdigest()[:16]


class FitFront:
    """POST /v1/fit without the body model: answers ready when the fit is in the bucket, otherwise starts the fit job once and answers processing.

    The API asks again later; a job that left nothing for FIT_WINDOW seconds is started again, and a failure is answered for the same window.
    """

    def __init__(self, blobs: Blobs, jobs: RunJobs, config: Config, now: Callable[[], float] = time.time):
        self._blobs, self._jobs, self._now = blobs, jobs, now
        self._prefix, self._job, self._limit = config.storage_prefix.strip("/"), config.jobs.body, config.jobs.fit_timeout
        self._per_minute = config.jobs.fit_per_minute
        self._starts: deque[float] = deque()
        self._lock = threading.Lock()

    def fit(self, req: dict) -> tuple[int, dict]:
        from tryon.fitstore import GcsFitStore

        post, key = str(req.get("post_id", "")), str(req.get("garment_glb_key") or "")
        own = f"{self._prefix}/media/garment3d/{post}/"
        if not (SAFE.match(post) and key.startswith(own) and key.endswith(".glb") and ".." not in key and "/" not in key[len(own) :]):
            return 422, {"status": "failed", "reason": "bad ids"}
        measures = req.get("measures") or {}
        if any(not isinstance(measures.get(k), (int, float)) or isinstance(measures.get(k), bool) or not 0 < measures[k] < 1000 for k in MEASURE_KEYS):
            return 422, {"status": "failed", "reason": "measures need height, bust, waist and hips in cm"}
        wearer = "male" if req.get("wearer") == "male" else "female"
        try:
            look = fit_look(req.get("look"))
        except ValueError as exc:
            return 422, {"status": "failed", "reason": str(exc)}
        digest = fit_hash(measures, wearer, look)  # never the caller's: a hash it picks could name another body's fit
        done = GcsFitStore.fit_key(post, digest, key)
        if self._blobs.exists(done):
            return 200, {"status": "ready", "glb_key": done}
        if not self._blobs.exists(f"{key[: -len('.glb')]}.cloth.npz"):
            return 422, {"status": "failed", "reason": "no draped garment for this post"}
        window = int(self._now() // FIT_WINDOW)
        base = f"{jobs_root(self._prefix)}/fit/{post}/{key.rsplit('/', 1)[-1].removesuffix('.glb')}-{digest}"
        failed = _json(self._blobs, f"{base}.failed-{window}.json")
        if failed is not None:
            return 422, {"status": "failed", "reason": str(failed.get("reason") or "The fit could not be made")}
        if self._blobs.exists(f"{base}.pending-{window}"):
            return 202, {"status": "processing"}
        if not self._allow():
            return 503, {"status": "failed", "reason": "busy"}
        put_new(
            self._blobs,
            f"{base}.request.json",
            json.dumps(
                {"post_id": post, "garment_glb_key": key, "wearer": wearer, "measures": {k: float(measures[k]) for k in MEASURE_KEYS}, "look": look, "measures_hash": digest}
            ).encode(),
            "application/json",
        )
        put_new(self._blobs, f"{base}.pending-{window}", b"", "text/plain")
        self._jobs.start(self._job, {"TRYON_JOB_KIND": "fit", "TRYON_JOB_REQUEST": f"{base}.request.json", "TRYON_FIT_WINDOW": str(window)}, self._limit)
        return 202, {"status": "processing"}

    def _allow(self) -> bool:
        with self._lock:
            now = self._now()
            while self._starts and now - self._starts[0] > 60:
                self._starts.popleft()
            if len(self._starts) >= self._per_minute:
                return False
            self._starts.append(now)
            return True
