"""Typed environment config (CueLABS standard: fail fast on missing settings).

Variable names follow system-design.md §10.3. Nothing else in the service
reads os.environ.
"""

from functools import lru_cache
from typing import Literal

from pydantic import Field, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    port: int = 8085
    log_level: str = "INFO"

    # Which message bus carries the work. kafka: compose, Helm and self-host (a consumer in this process, drained by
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
    kafka_group: str = "apparule-media"

    # Pub/Sub: used only when bus_driver is pubsub. Topics are <prefix>-uploads|requests|results|dead-letter. The project falls
    # back to GOOGLE_CLOUD_PROJECT. The push subscriptions' service account(s) (comma-separated) may call POST /internal/pubsub
    # with a Google ID token for INTERNAL_AUDIENCE (not the Transcoder's push account below). PUBSUB_EMULATOR_HOST is read by
    # the Google client itself.
    pubsub_project: str = ""
    google_cloud_project: str = ""
    pubsub_topic_prefix: str = "apparule"
    pubsub_push_invokers: str = ""

    storage_driver: Literal["gcs", "s3"] = "gcs"
    storage_bucket: str = Field(min_length=1)
    storage_prefix: str = Field(min_length=1, description="e.g. apparule/stg")
    storage_endpoint: str = ""
    storage_access_key: str = ""
    storage_secret_key: str = ""
    storage_use_ssl: bool = True

    # The adapter that makes the ladder: ffmpeg here (compose, self-host);
    # the Google Transcoder API in cloud (ruling C66) once its adapter lands.
    transcoder: Literal["ffmpeg", "gcp"] = "ffmpeg"
    ffmpeg: str = "ffmpeg"
    ffprobe: str = "ffprobe"
    # TRANSCODER=gcp: the Google Transcoder API. The clip is copied to the raw bucket, the job (from the template) writes the
    # ladder to the HLS bucket and reports to Pub/Sub, whose push (POST /internal/transcoder/events, an OIDC token of
    # TRANSCODER_PUSH_ACCOUNT for INTERNAL_AUDIENCE) makes the worker copy the ladder under media/video/ and answer.
    transcoder_project: str = Field("", description="Defaults to the project of the application default credentials")
    transcoder_location: str = "us-central1"
    # The landscape template sizes each rung by its height, the portrait one by its width, so either keeps the clip's aspect
    # ratio; with no portrait template named every clip takes the landscape one.
    transcoder_template: str = "apparule-hls"
    transcoder_template_portrait: str = ""
    # The same ladders with a 1080 rung on top, for a clip 1080 or more on its short edge; unset, every clip takes the
    # template above (which tops out at 720).
    transcoder_template_hd: str = ""
    transcoder_template_portrait_hd: str = ""
    # The templates production ran before the r2 ladder: a job whose template above is missing (NOT_FOUND, the code
    # deployed before cuesoft-iac applied the r2 templates) starts from these, with a warning, rather than failing.
    transcoder_template_fallback: str = "apparule-hls-landscape"
    transcoder_template_portrait_fallback: str = "apparule-hls-portrait"
    transcoder_raw_bucket: str = ""
    transcoder_hls_bucket: str = ""
    # The Pub/Sub push's OIDC account (the push subscription's service account); POST /internal/transcoder/events refuses any other.
    transcoder_push_account: str = ""
    # K_SERVICE is set on Cloud Run, where CPU is allocated only while a request runs (R75): the consumer then drains inside
    # POST /internal/settle, which api/common calls (a Google ID token for INTERNAL_AUDIENCE, this service's URL, from one of
    # INTERNAL_INVOKERS) after it publishes a transcode request.
    k_service: str = ""
    internal_audience: str = ""
    internal_invokers: str = ""
    # api/common's URL: after a result is published the service settles common (wake.py), so the result is read while the app
    # waits. Unset in compose and Helm, where common runs all the time.
    wake_common_url: str = ""
    # One job, both passes; a job past it fails as transcode_failed.
    transcode_timeout_seconds: float = 300.0
    # Reels are at most 20 s (ruling C64); a source past it is refused, not trimmed.
    reel_max_seconds: float = 20.0
    # The top rung's short edge in pixels (1080p, never above the clip's own); lower rungs are 720, 540 and 360.
    top_rung: int = 1080

    # Live frames (flows/trust-safety.md §5): one still to api/moderation this often, and a gate silent for the second
    # value while frames wait is a cut. MODERATION_URL is api/moderation's address; on Cloud Run the call carries
    # a Google ID token for it (that service lists this one in its INTERNAL_INVOKERS).
    live_frame_seconds: float = Field(10.0, gt=0)
    live_gate_silence_seconds: float = Field(60.0, gt=0)
    moderation_url: str = ""
    # One request from the live provider watches a stream this long; it asks again when the window ends (Cloud Run's request limit is longer).
    live_sample_window_seconds: float = Field(240.0, gt=0, le=3000)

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

    @model_validator(mode="after")
    def _gcp_needs_its_estate(self) -> "Settings":
        if self.transcoder == "gcp":
            missing = [
                name
                for name, value in (
                    ("TRANSCODER_RAW_BUCKET", self.transcoder_raw_bucket),
                    ("TRANSCODER_HLS_BUCKET", self.transcoder_hls_bucket),
                    ("INTERNAL_AUDIENCE", self.internal_audience),
                    ("TRANSCODER_PUSH_ACCOUNT", self.transcoder_push_account),
                )
                if not value
            ]
            if missing:
                raise ValueError("TRANSCODER=gcp needs " + ", ".join(missing))
        return self

    @property
    def on_cloud_run(self) -> bool:
        return bool(self.k_service)

    @property
    def invokers(self) -> list[str]:
        return [e.strip() for e in self.internal_invokers.split(",") if e.strip()]

    @property
    def kafka_broker_list(self) -> list[str]:
        return [b.strip() for b in self.kafka_brokers.split(",") if b.strip()]


@lru_cache
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]  # values come from the environment
