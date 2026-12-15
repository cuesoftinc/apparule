"""`python -m worker.gpu_job <drape|body|fit>`: one Cloud Run job execution. It reads its request from the bucket (TRYON_JOB_REQUEST), does the step, writes the answer.

The execution succeeds whenever an answer was written, including a failed one; it fails only when the process itself broke, and the caller then reads the execution state.
A step never overwrites: an answer already in the bucket ends the run (a repeated execution is harmless).

  drape  GarmentCode box mesh and the Warp cloth drape on this machine's GPU (the design was read by the caller)
  body   the shopper's Anny body drawn as a portrait for a body-path render
  fit    the saved drape moved onto the shopper's Anny body (tryon.service.fit over the bucket)
"""

from __future__ import annotations

import json
import logging
import os
import shutil
import sys
import tempfile
from pathlib import Path

from . import logs
from .blobs import Blobs, open_blobs, put_new
from .config import Config
from .drape import LocalDrapeStage
from .handler import OUTPUTS
from .ports import ObjectMissing
from .runner import Runner

log = logging.getLogger("tryon.worker")

BODIES = Path(__file__).resolve().parents[1] / "assets" / "g3d" / "bodies"
NO_WARP = "StageError: The cloth drape engine is not installed."
BODY_FILES = tuple(f"anny_{body}.{ext}" for body in ("f1", "m1", "f_avg", "m_avg") for ext in ("obj", "yaml")) + ("ggg_body_segmentation.json",)


def prepare_root(root: Path, garmentcode_dir: str) -> None:
    """The folder GarmentCode and the drape read: the reference bodies and a system.json naming this machine's paths."""
    (root / "bodies").mkdir(parents=True, exist_ok=True)
    (root / "root").mkdir(parents=True, exist_ok=True)
    for name in BODY_FILES:
        shutil.copyfile(BODIES / name, root / "bodies" / name)
    system = {
        "output": str(root / "box") + "/",
        "datasets_path": "",
        "datasets_sim": "",
        "sim_configs_path": str(Path(garmentcode_dir) / "assets" / "Sim_props"),
        "bodies_default_path": str(root / "bodies"),
        "body_samples_path": "",
    }
    (root / "root" / "system.json").write_text(json.dumps(system, indent=2))


def warp_present() -> bool:
    import importlib.util

    return importlib.util.find_spec("warp") is not None


def run_drape(config: Config, blobs: Blobs, request_key: str) -> int:
    from .processor import GarmentProcessor

    base = request_key.rsplit("/", 1)[0]
    if blobs.exists(f"{base}/result.json"):
        return 0
    request = json.loads(blobs.get(request_key))
    job, reading = request["job"], request["reading"]
    job_id = job["job_id"]

    def answer(body: dict) -> int:
        put_new(blobs, f"{base}/result.json", json.dumps(body).encode(), "application/json")
        return 0

    if not warp_present():
        return answer({"status": "failed", "reason": NO_WARP})
    with tempfile.TemporaryDirectory(prefix="drape-") as tmp:
        root = Path(tmp) / "g3d"
        prepare_root(root, config.drape.garmentcode_dir)
        runner = Runner()
        # The reading is made already: whatever arguments the processor gives the reader, a new one included, are ignored.
        processor = GarmentProcessor(lambda *args, **kwargs: reading, LocalDrapeStage(config.drape, runner, root), runner)
        out = Path(tmp) / "out"
        result = processor.process(job, [], out)
        if result.get("status") != "ready":
            return answer({"status": "failed", "reason": str(result.get("reason") or "StageError: The cloth drape failed")})
        for suffix in OUTPUTS:
            put_new(blobs, f"{base}/out/{job_id}.{suffix}", (out / f"{job_id}.{suffix}").read_bytes(), "application/octet-stream")
    return answer({"status": "ready", "wearer": result["wearer"], "base_colour": result["base_colour"]})


def run_body(config: Config, blobs: Blobs, request_key: str) -> int:
    from .render_handler import default_person_body

    base = request_key.rsplit("/", 1)[0]
    if blobs.exists(f"{base}/body.jpg"):
        return 0
    request = json.loads(blobs.get(request_key))
    try:
        picture = default_person_body(request)
    except Exception as exc:  # noqa: BLE001  the reason is for the log; the caller answers its own fixed sentence
        log.error("body portrait failed", extra={"job_id": request.get("job_id"), "error": type(exc).__name__})
        put_new(blobs, f"{base}/body-result.json", json.dumps({"status": "failed", "reason": f"{type(exc).__name__}"}).encode(), "application/json")
        return 0
    put_new(blobs, f"{base}/body.jpg", picture, "image/jpeg")
    return 0


def run_fit(config: Config, blobs: Blobs, request_key: str) -> int:
    from tryon import service
    from tryon.fitstore import GcsFitStore

    request = json.loads(blobs.get(request_key))
    result = service.fit(GcsFitStore(blobs), request, service.default_fitted_body)
    if result["status"] != "ready":
        window = os.environ.get("TRYON_FIT_WINDOW", "0")
        stem = request_key[: -len(".request.json")]
        put_new(blobs, f"{stem}.failed-{window}.json", json.dumps({"reason": result.get("reason", "")}).encode(), "application/json")
    return 0


KINDS = {"drape": run_drape, "body": run_body, "fit": run_fit}


def traced(kind: str, run):
    """One `tryon.job` span around the run, finished and flushed before the task exits: a job has no request to ship it with. Without ddtrace the run is plain."""
    try:
        from ddtrace.trace import tracer
    except ImportError:
        return run()
    try:
        with tracer.trace("tryon.job", resource=kind):
            return run()
    finally:
        tracer.flush()


def main(argv: list[str], env: dict[str, str] | None = None) -> int:
    env = dict(os.environ if env is None else env)
    kind = argv[0] if argv else env.get("TRYON_JOB_KIND", "")
    key = env.get("TRYON_JOB_REQUEST", "")
    if kind not in KINDS or not key:
        print("gpu_job: TRYON_JOB_KIND (drape, body or fit) and TRYON_JOB_REQUEST are required", file=sys.stderr)
        return 2
    config = Config.from_env(env, kafka=False)
    logs.configure(config.log_level, "apparule-api-tryon")
    blobs = open_blobs(config.storage_driver, config.storage_bucket, config.storage_local_dir)
    try:
        return traced(kind, lambda: KINDS[kind](config, blobs, key))
    except ObjectMissing:
        log.error("job request not found", extra={"kind": kind})
        return 3


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
