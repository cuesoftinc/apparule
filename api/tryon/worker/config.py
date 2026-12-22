"""Environment config of the worker. Nothing else in the package reads os.environ."""

from __future__ import annotations

import os
from collections.abc import Mapping
from dataclasses import dataclass, field
from pathlib import Path

DEFAULT_CONTRACT = Path(__file__).resolve().parents[2] / "common" / "contract"


class ConfigError(ValueError):
    """A required setting is missing or malformed; the text names the variable, never its value."""


def _flag(raw: str) -> bool:
    return raw.strip().lower() in ("1", "true", "yes", "on")


@dataclass(frozen=True)
class DrapeConfig:
    """The slow stages: GarmentCode box meshes here, the Warp cloth drape over ssh on the GPU host."""

    host: str = ""  # ssh name of the GPU host (DRAPE_HOST)
    local: bool = False  # DRAPE_LOCAL: this machine has the GPU; the drape runs in this worker as the Cloud Run drape job does (tools/drape_open.py)
    remote_dir: str = "tryon-g3d"  # on the host: holds box/ (inputs), sim/ (outputs) and root/ (bodies)
    remote_env: str = ""  # a file on the host to source first: the CUDA setup (env.sh)
    remote_python: str = "python"
    remote_script: str = ""  # drape_warp.py on the host; empty = <remote_dir>/drape_warp.py, copied there before each drape
    remote_body_root: str = ""  # the dir with system.json for the bodies on the host; empty = <remote_dir>/root
    steps: int = 1000
    garmentcode_dir: str = ""  # GARMENTCODE_DIR, read by tools/garment_box.py
    g3d_root: str = ""  # TRYON_G3D_ROOT: bodies/, root/ and the box/ the box mesh is written to
    box_python: str = ""  # python with GarmentCode; empty = this interpreter
    box_res_cm: float = 1.0
    box_timeout: float = 900.0
    ssh_timeout: float = 60.0  # one ssh or rsync that only moves files
    drape_timeout: float = 2400.0
    timeout_bin: str = "timeout"


@dataclass(frozen=True)
class JobsConfig:
    """Cloud Run jobs that do the heavy steps, so this process stays small and the GPU is paid for only while a job runs."""

    project: str = ""  # TRYON_JOBS_PROJECT
    region: str = ""  # TRYON_JOBS_REGION
    drape_project: str = ""  # TRYON_DRAPE_JOBS_PROJECT: project of the drape job; empty = project
    drape_region: str = ""  # TRYON_DRAPE_JOBS_REGION: region of the drape job (a GPU region apart from the body job's); empty = region
    drape: str = ""  # TRYON_DRAPE_JOB: the job that drapes a garment (GPU); empty = garment_requested is dead-lettered unhandled
    body: str = ""  # TRYON_BODY_JOB: the job that builds Anny bodies (portraits, fits); empty = body portraits and POST /v1/fit are off
    drape_timeout: float = 2700.0  # TRYON_DRAPE_JOB_TIMEOUT: one drape execution, cold start included; under TRYON_JOB_TIMEOUT
    body_timeout: float = 280.0  # TRYON_BODY_JOB_TIMEOUT: one body portrait execution, cold start included
    fit_timeout: float = 900.0  # TRYON_FIT_JOB_TIMEOUT: one fit execution
    fit_per_minute: int = 30  # TRYON_FIT_PER_MINUTE: executions POST /v1/fit may start in a minute
    drape_concurrency: int = 2  # TRYON_DRAPE_CONCURRENCY: drape executions running at once (4 vCPU each, from the project CPU quota); 1 = one garment at a time
    drape_per_minute: int = 30  # TRYON_DRAPE_PER_MINUTE: drape executions this worker may start in a minute (Cloud Run Jobs API rate limit)
    fit_audience: str = ""  # TRYON_FIT_AUDIENCE: this service's URL, the audience of the caller's ID token
    fit_callers: str = ""  # TRYON_FIT_CALLERS: comma list of service account emails that may call POST /v1/fit; empty = nobody


@dataclass(frozen=True)
class VisionConfig:
    model: str = "claude-sonnet-5-5"  # the same id on the Anthropic API and on Vertex AI's global endpoint
    vertex_project: str = ""  # ANTHROPIC_VERTEX_PROJECT_ID: with vertex_region, Claude is called through Vertex AI and ANTHROPIC_API_KEY is only the fallback
    vertex_region: str = ""  # CLOUD_ML_REGION: `global` (Vertex AI serves claude-sonnet-5-5 there) or a region that serves the model
    max_tokens: int = 4096
    timeout: float = 120.0
    gemini_model: str = "gemini-3.1-flash-lite"  # VISION_GEMINI_MODEL: Gemini on Vertex AI answers first; empty = Claude only
    gemini_location: str = "global"  # VISION_GEMINI_LOCATION: `global` serves the 3.x models
    gemini_project: str = ""  # VISION_GEMINI_PROJECT: empty = the project of the runtime service account
    gemini_thinking: str = "minimal"  # VISION_GEMINI_THINKING: minimal | low | medium | high
    isolate_model: str = "gemini-3.1-flash-image"  # VISION_ISOLATE_MODEL: cuts one wearer out of a picture of several (worker/isolate.py); empty = off


@dataclass(frozen=True)
class Config:
    storage_bucket: str
    kafka_brokers: str = ""  # required only with BUS_DRIVER=kafka
    # BUS_DRIVER: kafka (compose, Helm, self-host) | pubsub (GCP: the worker pulls TRYON_PUBSUB_SUBSCRIPTION, results and dead letters publish to Pub/Sub).
    bus_driver: str = "kafka"
    pubsub_project: str = ""  # PUBSUB_PROJECT, else GOOGLE_CLOUD_PROJECT
    pubsub_topic_prefix: str = "apparule"  # PUBSUB_TOPIC_PREFIX: topics <prefix>-results and <prefix>-dead-letter
    pubsub_subscription: str = ""  # TRYON_PUBSUB_SUBSCRIPTION; empty = <prefix>-tryon-requests
    # TRYON_DOORBELL_HOLD: seconds a doorbell push stays open while the worker is busy, so Cloud Run never retires the instance mid-drape (drapes run
    # up to ~47 min, retirement comes ~15 min after the last request). Past it the doorbell answers 503 and Pub/Sub rings again. Keep it under the
    # doorbell subscription's ack deadline (600) and the service's request timeout.
    doorbell_hold: float = 540.0
    pubsub_push_invokers: str = ""  # PUBSUB_PUSH_INVOKERS: service accounts that may ring POST /internal/pubsub/doorbell (token audience TRYON_FIT_AUDIENCE)
    kafka_username: str = ""
    kafka_password: str = field(default="", repr=False)
    kafka_ssl_ca: str = ""
    kafka_group: str = "apparule-tryon"
    request_topic: str = "cuelabs.requests"
    storage_driver: str = "gcs"  # gcs | s3 | local
    storage_prefix: str = ""  # e.g. apparule/stg: claim checks, results and every key read or written must sit under it
    storage_endpoint: str = ""
    storage_access_key: str = ""
    storage_secret_key: str = field(default="", repr=False)
    storage_use_ssl: bool = True
    storage_local_dir: str = ""
    contract_dir: str = str(DEFAULT_CONTRACT)
    store: str = "store"  # TRYON_STORE: scratch directory of the garment handler; tryon.service.fit reads a directory or gs://<bucket> (see tryon/fitstore.py)
    dlq_topic: str = "apparule.tryon.dead_letter"
    attempts: int = 3
    backoff: float = 1.0
    transient_wait: float = 30.0
    job_timeout: float = 3000.0
    render_timeout: float = 300.0
    max_data_bytes: int = 1 << 20  # TRYON_MAX_DATA_BYTES: the biggest claim-check payload read from the store
    render_provider: str = "fashn"  # fashn | fake
    base_clothing_dir: str = ""  # TRYON_BASE_CLOTHING_DIR; empty = assets/base-clothing beside the package
    fashn_api_key: str = field(default="", repr=False)
    cancel_grace: float = 20.0
    port: int = 8087
    idle_exit: float = 0.0  # TRYON_IDLE_EXIT: seconds with nothing to do after which the worker ends (scale to zero); 0 = stay
    keepalive: float = 240.0  # TRYON_KEEPALIVE: seconds between keepalive settles of api/common while a record is handled; 0 = off
    settle_budget: float = 20.0  # TRYON_SETTLE_BUDGET: how long POST /internal/settle waits for the consumer to catch up
    wake_common_url: str = ""  # WAKE_COMMON_URL: api/common's URL, settled after each result is published (worker/wake.py); empty = off
    k_service: str = ""  # K_SERVICE: set on Cloud Run, where the wake call carries an ID token
    log_level: str = "INFO"
    pose_model: str = ""  # POSE_MODEL: mediapipe pose_landmarker.task, optional
    drape: DrapeConfig = field(default_factory=DrapeConfig)
    jobs: JobsConfig = field(default_factory=JobsConfig)
    vision: VisionConfig = field(default_factory=VisionConfig)

    @property
    def kafka_broker_list(self) -> list[str]:
        return [b.strip() for b in self.kafka_brokers.split(",") if b.strip()]

    @property
    def pubsub_push_invoker_list(self) -> list[str]:
        return [i.strip() for i in self.pubsub_push_invokers.split(",") if i.strip()]

    @property
    def pubsub_subscription_id(self) -> str:
        return self.pubsub_subscription or f"{self.pubsub_topic_prefix}-tryon-requests"

    @property
    def max_lease_seconds(self) -> float:
        """How long the pull client keeps extending a message's lease: as long as a job may hold the consumer."""
        return self.max_poll_interval_ms / 1000

    @property
    def max_poll_interval_ms(self) -> int:
        """A job may hold the consumer this long without polling, plus its retry and cancel margins."""
        return int((max(self.job_timeout, self.render_timeout) * 2 + self.transient_wait + self.cancel_grace + 600) * 1000)

    @classmethod
    def from_env(cls, env: Mapping[str, str] | None = None, kafka: bool = True) -> Config:
        """`kafka=False` is for the job processes, which only read and write the bucket."""
        env = os.environ if env is None else env

        def get(name: str, default: str = "") -> str:
            return env.get(name, default).strip()

        def number(name: str, default: float, kind=float):
            raw = get(name)
            if not raw:
                return default
            try:
                value = kind(raw)
            except ValueError:
                raise ConfigError(f"{name} is not a number") from None
            if value < 0:
                raise ConfigError(f"{name} must not be negative")
            return value

        bus = get("BUS_DRIVER", "kafka").strip() or "kafka"
        if bus not in ("kafka", "pubsub"):
            raise ConfigError("BUS_DRIVER must be kafka or pubsub")
        project = get("PUBSUB_PROJECT") or get("GOOGLE_CLOUD_PROJECT")
        prefix = get("PUBSUB_TOPIC_PREFIX", "apparule")
        needs = (("KAFKA_BROKERS",) if kafka and bus == "kafka" else ()) + ("STORAGE_BUCKET", "STORAGE_PREFIX")
        missing = [n for n in needs if not get(n).strip("/")]
        if kafka and bus == "pubsub":
            if not project:
                missing.append("PUBSUB_PROJECT (or GOOGLE_CLOUD_PROJECT)")
            if not prefix:
                missing.append("PUBSUB_TOPIC_PREFIX")
        provider = get("TRYON_RENDER_PROVIDER", "fashn")
        if provider not in ("fashn", "fake"):
            raise ConfigError("TRYON_RENDER_PROVIDER must be fashn or fake")
        driver = get("STORAGE_DRIVER", "gcs")
        if driver not in ("gcs", "s3", "local"):
            raise ConfigError("STORAGE_DRIVER must be gcs, s3 or local")
        if driver == "local" and not get("STORAGE_LOCAL_DIR"):
            missing.append("STORAGE_LOCAL_DIR")
        if missing:
            raise ConfigError("missing settings: " + ", ".join(missing))
        drape = DrapeConfig(
            host=get("DRAPE_HOST"),
            local=_flag(get("DRAPE_LOCAL")),
            remote_dir=get("DRAPE_REMOTE_DIR", "tryon-g3d"),
            remote_env=get("DRAPE_ENV"),
            remote_python=get("DRAPE_PYTHON", "python"),
            remote_script=get("DRAPE_SCRIPT"),
            remote_body_root=get("DRAPE_BODY_ROOT"),
            steps=number("DRAPE_STEPS", 1000, int),
            garmentcode_dir=get("GARMENTCODE_DIR"),
            g3d_root=get("TRYON_G3D_ROOT", str(Path.home() / "work/tryon-g3d")),
            box_python=get("TRYON_BOX_PYTHON"),
            box_res_cm=number("TRYON_BOX_RES", 1.0),
            box_timeout=number("TRYON_BOX_TIMEOUT", 900.0),
            ssh_timeout=number("DRAPE_SSH_TIMEOUT", 60.0),
            drape_timeout=number("DRAPE_TIMEOUT", 2400.0),
            timeout_bin=get("TIMEOUT_BIN", "timeout"),
        )
        jobs = JobsConfig(
            project=get("TRYON_JOBS_PROJECT"),
            region=get("TRYON_JOBS_REGION"),
            drape_project=get("TRYON_DRAPE_JOBS_PROJECT"),
            drape_region=get("TRYON_DRAPE_JOBS_REGION"),
            drape=get("TRYON_DRAPE_JOB"),
            body=get("TRYON_BODY_JOB"),
            drape_timeout=number("TRYON_DRAPE_JOB_TIMEOUT", 2700.0),
            body_timeout=number("TRYON_BODY_JOB_TIMEOUT", 280.0),
            fit_timeout=number("TRYON_FIT_JOB_TIMEOUT", 900.0),
            fit_per_minute=number("TRYON_FIT_PER_MINUTE", 30, int),
            drape_concurrency=max(1, number("TRYON_DRAPE_CONCURRENCY", 2, int)),
            drape_per_minute=max(1, number("TRYON_DRAPE_PER_MINUTE", 30, int)),
            fit_audience=get("TRYON_FIT_AUDIENCE"),
            fit_callers=get("TRYON_FIT_CALLERS"),
        )
        if (jobs.drape or jobs.body) and not (jobs.project and jobs.region):
            raise ConfigError("TRYON_JOBS_PROJECT and TRYON_JOBS_REGION are required with TRYON_DRAPE_JOB or TRYON_BODY_JOB")
        return cls(
            kafka_brokers=get("KAFKA_BROKERS"),
            bus_driver=bus,
            pubsub_project=project,
            pubsub_topic_prefix=prefix,
            pubsub_subscription=get("TRYON_PUBSUB_SUBSCRIPTION"),
            pubsub_push_invokers=get("PUBSUB_PUSH_INVOKERS"),
            doorbell_hold=number("TRYON_DOORBELL_HOLD", 540.0),
            storage_bucket=get("STORAGE_BUCKET"),
            kafka_username=get("KAFKA_USERNAME"),
            kafka_password=env.get("KAFKA_PASSWORD", ""),
            kafka_ssl_ca=env.get("KAFKA_SSL_CA", ""),
            kafka_group=get("TRYON_KAFKA_GROUP", "apparule-tryon"),
            storage_driver=driver,
            storage_prefix=get("STORAGE_PREFIX").strip("/"),
            storage_endpoint=get("STORAGE_ENDPOINT"),
            storage_access_key=get("STORAGE_ACCESS_KEY"),
            storage_secret_key=env.get("STORAGE_SECRET_KEY", ""),
            storage_use_ssl=_flag(get("STORAGE_USE_SSL", "true")),
            storage_local_dir=get("STORAGE_LOCAL_DIR"),
            contract_dir=get("CONTRACT_DIR", str(DEFAULT_CONTRACT)),
            store=get("TRYON_STORE", "store"),
            dlq_topic=get("TRYON_DLQ_TOPIC", "apparule.tryon.dead_letter"),
            attempts=max(1, number("TRYON_ATTEMPTS", 3, int)),
            backoff=number("TRYON_BACKOFF", 1.0),
            transient_wait=number("TRYON_TRANSIENT_WAIT", 30.0),
            job_timeout=number("TRYON_JOB_TIMEOUT", 3000.0),
            render_timeout=number("TRYON_RENDER_TIMEOUT", 300.0),
            max_data_bytes=max(1, number("TRYON_MAX_DATA_BYTES", 1 << 20, int)),
            render_provider=provider,
            base_clothing_dir=get("TRYON_BASE_CLOTHING_DIR"),
            fashn_api_key=env.get("FASHN_API_KEY", "").strip(),
            cancel_grace=number("TRYON_CANCEL_GRACE", 20.0),
            port=number("PORT", 8087, int),
            idle_exit=number("TRYON_IDLE_EXIT", 0.0),
            keepalive=number("TRYON_KEEPALIVE", 240.0),
            settle_budget=number("TRYON_SETTLE_BUDGET", 20.0),
            wake_common_url=get("WAKE_COMMON_URL"),
            k_service=get("K_SERVICE"),
            log_level=get("LOG_LEVEL", "INFO"),
            pose_model=get("POSE_MODEL"),
            drape=drape,
            jobs=jobs,
            vision=VisionConfig(
                model=get("VISION_MODEL", "claude-sonnet-5-5"),
                vertex_project=get("ANTHROPIC_VERTEX_PROJECT_ID"),
                vertex_region=get("CLOUD_ML_REGION"),
                max_tokens=number("VISION_MAX_TOKENS", 4096, int),
                timeout=number("VISION_TIMEOUT", 120.0),
                gemini_model=env.get("VISION_GEMINI_MODEL", VisionConfig.gemini_model).strip(),
                gemini_location=get("VISION_GEMINI_LOCATION", VisionConfig.gemini_location),
                gemini_project=get("VISION_GEMINI_PROJECT"),
                gemini_thinking=get("VISION_GEMINI_THINKING", VisionConfig.gemini_thinking),
                isolate_model=env.get("VISION_ISOLATE_MODEL", VisionConfig.isolate_model).strip(),
            ),
        )
