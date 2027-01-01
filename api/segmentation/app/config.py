"""Typed environment config (CueLABS standard: fail fast on missing settings).

Variable names follow system-design.md §10.3. Nothing else in the service
reads os.environ. The QC and measurement constants live here too, in one
block each (capture-qc.md §5).
"""

from dataclasses import dataclass
from functools import lru_cache
from typing import Literal

from pydantic import AliasChoices, Field, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore", populate_by_name=True)

    port: int = 8081
    log_level: str = "INFO"

    # Model assets. MODEL_PATH is still read as a fallback for the pose model.
    pose_model_path: str = Field(
        default="pose_landmarker.task",
        validation_alias=AliasChoices("POSE_MODEL_PATH", "MODEL_PATH"),
    )
    segmentation_model_path: str = Field(
        default="selfie_segmenter.tflite",
        validation_alias=AliasChoices("SEGMENTATION_MODEL_PATH"),
    )

    # The estimator behind capture.ready (estimators.METHODS): mediapipe_2d_v2, mediapipe_2d_v3 (the corrected formulas), or anny_fit_v1 (needs the ML image and ANNY_FIT_MODELS).
    measure_method: str = Field(default="mediapipe_2d_v3", validation_alias=AliasChoices("MEASURE_METHOD"))
    # The check that refuses a loose hem or loose trouser legs (capture-qc.md §2); false turns only that check off.
    loose_clothes_check: bool = Field(default=True, validation_alias=AliasChoices("LOOSE_CLOTHES_CHECK"))
    # torch threads for the Anny fit: the vCPUs the service has (Cloud Run's quota is not what torch counts). 0 leaves torch's default.
    model_threads: int = Field(default=0, ge=0, validation_alias=AliasChoices("MODEL_THREADS"))

    # Which message bus carries the work. kafka: compose, Helm and self-host (consumers in this process, drained by
    # /internal/settle). pubsub: Google Pub/Sub on GCP (publisher only; Pub/Sub pushes work to POST /internal/pubsub).
    # Anything else fails at startup.
    bus_driver: Literal["kafka", "pubsub"] = "kafka"

    @field_validator("bus_driver", mode="before")
    @classmethod
    def _blank_driver_is_kafka(cls, value: object) -> object:
        """A blank BUS_DRIVER (set but empty) means the default, as in api/common and api/uploads."""
        return "kafka" if isinstance(value, str) and not value.strip() else value

    # Kafka: required only when bus_driver is kafka.
    kafka_brokers: str = ""
    kafka_username: str = ""
    kafka_password: str = ""
    kafka_ssl_ca: str = ""
    kafka_group: str = "apparule-segmentation"

    # Pub/Sub: used only when bus_driver is pubsub. Topics are <prefix>-uploads|requests|results|dead-letter. The project falls
    # back to GOOGLE_CLOUD_PROJECT. The push subscriptions' service account(s) (comma-separated) may call POST /internal/pubsub
    # with a Google ID token for INTERNAL_AUDIENCE. PUBSUB_EMULATOR_HOST is read by the Google client itself.
    pubsub_project: str = ""
    google_cloud_project: str = ""
    pubsub_topic_prefix: str = "apparule"
    pubsub_push_invokers: str = ""

    # K_SERVICE is set on Cloud Run, where CPU is allocated only while a
    # request runs (S-14): consumers then drain inside POST /internal/settle.
    k_service: str = ""
    # POST /internal/settle: a Google ID token for this audience (this
    # service's URL) from one of these comma-separated service accounts
    # (api/common's). Unset refuses every call.
    internal_audience: str = ""
    internal_invokers: str = ""
    # api/common's URL: after it publishes a capture result the service settles common (POST /internal/settle, wake.py), so the result is
    # read while the app still waits. Unset in compose and Helm, where common runs all the time.
    wake_common_url: str = ""

    # Object storage. gcs in cloud (ADC); s3 for MinIO in compose/self-host.
    storage_driver: Literal["gcs", "s3"] = "gcs"
    storage_bucket: str = Field(min_length=1)
    storage_prefix: str = Field(min_length=1, description="e.g. apparule/stg")
    storage_endpoint: str = ""
    storage_access_key: str = ""
    storage_secret_key: str = ""
    storage_use_ssl: bool = True

    # JSON Schemas copied from api/common/contract at build time.
    contract_dir: str = "contract"

    @model_validator(mode="after")
    def _bus_settings(self) -> "Settings":
        if self.bus_driver == "kafka" and not self.kafka_broker_list:
            raise ValueError("KAFKA_BROKERS is required when BUS_DRIVER=kafka")
        if self.bus_driver == "pubsub":
            if not self.pubsub_project_id:
                raise ValueError("PUBSUB_PROJECT (or GOOGLE_CLOUD_PROJECT) is required when BUS_DRIVER=pubsub")
            if not self.pubsub_topic_prefix.strip():
                raise ValueError("PUBSUB_TOPIC_PREFIX must not be empty")
        return self

    @property
    def pubsub_project_id(self) -> str:
        return self.pubsub_project.strip() or self.google_cloud_project.strip()

    @property
    def pubsub_push_invoker_list(self) -> list[str]:
        return [i.strip() for i in self.pubsub_push_invokers.split(",") if i.strip()]

    @property
    def kafka_broker_list(self) -> list[str]:
        return [b.strip() for b in self.kafka_brokers.split(",") if b.strip()]

    @property
    def on_cloud_run(self) -> bool:
        return bool(self.k_service)

    @property
    def internal_invoker_list(self) -> list[str]:
        return [i.strip() for i in self.internal_invokers.split(",") if i.strip()]


@dataclass(frozen=True)
class QCThresholds:
    """capture-qc.md §1-§2. Changing any value bumps `version`, which every
    result echoes as `thresholds_version` so old sessions stay interpretable."""

    version: str = "qc-2026-12-31"
    # §1 image pre-checks
    min_short_edge_px: int = 480
    min_luma: float = 40.0
    max_luma: float = 215.0
    min_laplacian_var: float = 60.0
    # §1 person found: a pose is a person only with a silhouette of this share of the frame, both shoulders on it (within this share of the
    # longer side) and the nose this share of the frame height from the farther ankle (pixel distance, any direction); a figure tilted past
    # max_tilt_degrees needs min_body_height_fraction instead.
    min_person_area_fraction: float = 0.005
    person_edge_tolerance: float = 0.02
    min_figure_height_fraction: float = 0.2
    # §2 pose QC
    min_key_visibility: float = 0.5
    margin: float = 0.02
    frontal_ratio_min: float = 0.9
    frontal_ratio_max: float = 2.2
    shoulder_z_delta: float = 0.15
    # Shoulder span over torso length: below it the body is in profile.
    profile_span_max: float = 0.4
    max_tilt_degrees: float = 15.0
    arms_clearance: float = 0.05
    min_body_height_fraction: float = 0.4
    # The outline's ends against the pose, as shares of the nose to ankle distance. Clean photos of ten synthetic bodies gave 0.07 to 0.11 above
    # the nose and -0.01 to 0.06 below the lowest foot point; a mirrored floor gave 0.11 and more below it. The room above the nose is for hair.
    outline_above_nose_min: float = 0.04
    outline_above_nose_max: float = 0.20
    outline_below_foot_min: float = -0.06
    outline_below_foot_max: float = 0.08
    # The widest piece of outline at a knee or mid shin in the front photo, as a share of the nose to ankle distance. On 24 synthetic bodies one
    # leg was at most 0.12; robes gave 0.43 and more, long skirts 0.27 and more. A loose top is as wide as a larger body: its hem gives it away, below.
    max_leg_width: float = 0.26
    # The biggest sudden inward step of the front outline below the waist, same share: a hem. 850 synthetic bodies in close clothes, the largest
    # included, gave at most 0.007; wide shirts 0.042 and more, long tunics 0.023 and more.
    max_hem_step: float = 0.015
    # A leg's width a little above the ankle as a share of its width at the knee. The same bodies gave at most 0.70; all
    # 40 synthetic bodies in loose trousers lay above the limit.
    max_leg_taper: float = 0.80
    # §4 confidence
    confident_ratio_min: float = 1.2
    confident_ratio_max: float = 1.9
    sharp_laplacian_var: float = 120.0


@dataclass(frozen=True)
class Calibration:
    """mediapipe_2d_v2 constants (capture-qc.md §3). Uncalibrated defaults:
    the two-view method still owes its re-benchmark against tape measurements
    (pending recalibration), so these are tuning knobs, not findings."""

    # Nose-to-ankle is ~80% of stature (0.79 on BodyM silhouettes, 0.81 on synthetic photos); the stand-in scale for a view with no mask.
    stature_correction: float = 0.80
    # Height-plausibility band for shoulder-to-hip over stature.
    torso_ratio_min: float = 0.17
    torso_ratio_max: float = 0.33
    # Body rows as fractions of the shoulder-to-hip span, measured down from
    # the shoulder line (negative = above it, beyond 1 = below the hips).
    neck_row: float = -0.12
    bust_row: float = 0.35
    under_bust_row: float = 0.5
    waist_row: float = 0.75
    hip_row: float = 1.1
    top_length_row: float = 1.35
    # Girth rows as a share of the stature above the sole, read off the mask's head and sole (standing-height proportions: Drillis and
    # Contini 1966): the bust at the nipple line, the natural waist at the navel, the hip at the fullest buttocks, the thigh at its middle.
    neck_height: float = 0.85
    bust_height: float = 0.72
    under_bust_height: float = 0.68
    waist_height: float = 0.62
    hip_height: float = 0.52
    thigh_height: float = 0.36
    # The crotch's share of the stature above the sole (0.47 on our synthetic bodies) and the band a mask-read crotch must fall in.
    crotch_height: float = 0.47
    crotch_height_band: tuple[float, float] = (0.42, 0.50)
    # A girth modelled on the person's weight keeps this share of its confidence when no weight was given.
    no_weight_confidence: float = 0.85
    # Bust points sit this fraction of the front chest width apart.
    bust_span_fraction: float = 0.45


QC = QCThresholds()
CALIBRATION = Calibration()


@lru_cache
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]  # values come from the environment
