"""The real processor: `post3d.run_job` over the three adapters, then the preview render. Heavy imports stay inside the functions, so the package imports without numpy or torch."""

from __future__ import annotations

import logging
from pathlib import Path

from .config import Config, ConfigError
from .design import DesignReader, design_isolate, design_vision, load_schema
from .drape import DrapeStage
from .runner import Runner

log = logging.getLogger("tryon.worker")

DEFAULT_PHENOTYPE = {
    "female": dict(gender=1.0, age=0.5, muscle=0.45, weight=0.5, height=0.55, proportions=0.5),
    "male": dict(gender=0.0, age=0.5, muscle=0.45, weight=0.5, height=0.55, proportions=0.5),
}


class GarmentProcessor:
    def __init__(self, reader, drape: DrapeStage, runner: Runner):
        self._reader = reader
        self._drape = drape
        self._runner = runner

    def cancel(self) -> None:
        self._runner.cancel()

    def body(self, wearer: str):
        """The reference body of the drape just made (its vertices and faces); a body of the wearer's default phenotype when none was made yet."""
        if self._drape.last_body is not None:
            return self._drape.last_body
        from tryon import gc_body

        return gc_body.build(DEFAULT_PHENOTYPE[wearer])

    def process(self, job: dict, image_paths: list[Path], out_dir: Path) -> dict:
        import numpy as np

        from tryon import post3d

        self._runner.reset()
        self._drape.last_body = None
        adapters = post3d.Adapters(read_design=self._reader, drape=self._drape, body=self.body)
        result = post3d.run_job(job, image_paths, out_dir, adapters)
        if result["status"] != "ready":
            return result
        try:
            cloth = np.load(out_dir / f"{job['job_id']}.cloth.npz")
            _, body_f = self.body(result["wearer"])
            png = post3d.preview_png(cloth["v"].astype(float), cloth["f"], cloth["ref"].astype(float), body_f, result["base_colour"])
            (out_dir / f"{job['job_id']}.preview.png").write_bytes(png)
        except Exception as exc:  # noqa: BLE001  a job never kills the worker
            log.warning("preview failed", extra={"job_id": job["job_id"], "error": type(exc).__name__})
            return {**result, "status": "failed", "reason": "StageError: The preview could not be drawn."}
        return result


def storage_env(config: Config) -> dict[str, str]:
    """The bucket the worker uses, sent to the drape job so one job serves every environment's bucket."""
    return {k: v for k, v in (("STORAGE_BUCKET", config.storage_bucket), ("STORAGE_PREFIX", config.storage_prefix), ("STORAGE_DRIVER", config.storage_driver)) if v}


def build(config: Config):
    """With TRYON_DRAPE_JOB the drape is a Cloud Run job (worker/remote.py); with DRAPE_HOST the GPU host over ssh; with DRAPE_LOCAL the GPU of this machine.

    With none, None: no garment processor."""
    if not (config.jobs.drape or config.drape.host or config.drape.local):
        # ERROR: every garment request is then dead-lettered and its post stays "Making the 3D Dress" until it is requeued.
        log.error("no drape configured (TRYON_DRAPE_JOB or DRAPE_HOST): garment requests are dead-lettered unhandled, renders and fits still run")
        return None
    if not config.drape.garmentcode_dir:
        raise ConfigError("GARMENTCODE_DIR is required")
    reader = DesignReader(design_vision(config.vision), load_schema(config.drape.garmentcode_dir), isolate=design_isolate(config.vision))
    if config.jobs.drape:
        from .blobs import open_blobs
        from .cloudrun import RunJobs
        from .remote import RemoteGarments

        blobs = open_blobs(config.storage_driver, config.storage_bucket, config.storage_local_dir)
        return RemoteGarments(
            blobs,
            RunJobs(config.jobs.drape_project or config.jobs.project, config.jobs.drape_region or config.jobs.region),
            reader,
            config.storage_prefix,
            config.jobs.drape,
            config.jobs.drape_timeout,
            config.jobs.drape_per_minute,
            job_env=storage_env(config),
        )
    runner = Runner()
    if config.drape.local:
        from .drape import LocalDrapeStage
        from .gpu_job import prepare_root

        root = Path(config.drape.g3d_root)
        prepare_root(root, config.drape.garmentcode_dir)
        return GarmentProcessor(reader, LocalDrapeStage(config.drape, runner, root), runner)
    return GarmentProcessor(reader, DrapeStage(config.drape, runner), runner)
