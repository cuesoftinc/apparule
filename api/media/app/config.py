"""Typed environment config (CueLABS standard: fail fast on missing settings).

Variable names follow system-design.md §10.3. Nothing else in the service
reads os.environ.
"""

from functools import lru_cache
from typing import Literal

from pydantic import Field, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    port: int = 8085
    log_level: str = "INFO"

    kafka_brokers: str = Field(min_length=1)
    kafka_username: str = ""
    kafka_password: str = ""
    kafka_ssl_ca: str = ""
    kafka_group: str = "apparule-media"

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
    # ladder to the HLS bucket and reports to Pub/Sub, whose push (POST /internal/transcoder/events, an OIDC token of one of
    # INTERNAL_INVOKERS for INTERNAL_AUDIENCE) makes the worker copy the ladder under media/video/ and answer.
    transcoder_project: str = Field("", description="Defaults to the project of the application default credentials")
    transcoder_location: str = "us-central1"
    transcoder_template: str = "apparule-hls"
    transcoder_raw_bucket: str = ""
    transcoder_hls_bucket: str = ""
    internal_audience: str = ""
    internal_invokers: str = Field("", description="Comma separated service account emails that may push events")
    # One job, both passes; a job past it fails as transcode_failed.
    transcode_timeout_seconds: float = 300.0
    # Reels are at most 20 s (ruling C64); a source past it is refused, not trimmed.
    reel_max_seconds: float = 20.0
    # The top rung's short edge in pixels (720p); lower rungs are 480 and 360.
    top_rung: int = 720

    contract_dir: str = "contract"

    @model_validator(mode="after")
    def _gcp_needs_its_estate(self) -> "Settings":
        if self.transcoder == "gcp":
            missing = [
                name
                for name, value in (
                    ("TRANSCODER_RAW_BUCKET", self.transcoder_raw_bucket),
                    ("TRANSCODER_HLS_BUCKET", self.transcoder_hls_bucket),
                    ("INTERNAL_AUDIENCE", self.internal_audience),
                    ("INTERNAL_INVOKERS", self.invokers),
                )
                if not value
            ]
            if missing:
                raise ValueError("TRANSCODER=gcp needs " + ", ".join(missing))
        return self

    @property
    def invokers(self) -> list[str]:
        return [e.strip() for e in self.internal_invokers.split(",") if e.strip()]

    @property
    def kafka_broker_list(self) -> list[str]:
        return [b.strip() for b in self.kafka_brokers.split(",") if b.strip()]


@lru_cache
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]  # values come from the environment
