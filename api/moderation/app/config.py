"""Typed environment config (CueLABS standard: fail fast on bad settings).

Variable names follow docs/system-design.md §10.3. Nothing else in the
service reads os.environ. The thresholds are one block, `Policy`, and its
`version` changes whenever any value does, so every decision says which
rules it was made under.
"""

import hashlib
import json
from dataclasses import dataclass
from functools import lru_cache

from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

UNSAFE_CATEGORIES = ("nudity_sexual", "gore_violence", "hate_symbols")


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore", populate_by_name=True)

    port: int = 8084
    log_level: str = "INFO"

    # The classifier: "fake" (needs TEST_MODE) or "package.module:factory",
    # where factory(settings) returns a classifier.FashionClassifier.
    classifier: str = ""
    test_mode: bool = False

    # Thresholds on the classifier's 0..1 scores. Starting values until the
    # model is calibrated on Nigerian fashion and known-bad images.
    fashion_allow_min: float = 0.70
    fashion_refuse_max: float = 0.30
    unsafe_refuse_min: float = 0.35

    max_items: int = 10
    max_image_bytes: int = 12 * 1024 * 1024
    max_video_bytes: int = 100 * 1024 * 1024
    video_max_frames: int = 12
    video_sample_fps: float = 1.0
    video_max_seconds: int = 120
    # Classifier calls running at once; more wait, then are refused as busy.
    classify_concurrency: int = 1
    classify_queue_seconds: float = 8.0

    # K_SERVICE is set on Cloud Run. There, POST /v1/moderate needs a Google
    # ID token for INTERNAL_AUDIENCE (this service's URL) from one of
    # INTERNAL_INVOKERS (api/uploads' service account); unset refuses every
    # call. Elsewhere (compose, Helm) the service is reachable only inside
    # the network and checks nothing.
    k_service: str = ""
    internal_audience: str = ""
    internal_invokers: str = ""

    # JSON Schemas copied from api/common/contract at build time.
    contract_dir: str = "contract"

    @model_validator(mode="after")
    def _sane(self) -> "Settings":
        if not 0 <= self.fashion_refuse_max < self.fashion_allow_min <= 1:
            raise ValueError("FASHION_REFUSE_MAX must be below FASHION_ALLOW_MIN, both within 0 to 1")
        if not 0 < self.unsafe_refuse_min <= 1:
            raise ValueError("UNSAFE_REFUSE_MIN must be within 0 (exclusive) to 1")
        if not 1 <= self.max_items <= 10:
            raise ValueError("MAX_ITEMS is 1 to 10")
        if self.video_max_frames < 1 or self.video_sample_fps <= 0 or self.classify_concurrency < 1:
            raise ValueError("VIDEO_MAX_FRAMES, VIDEO_SAMPLE_FPS and CLASSIFY_CONCURRENCY must be positive")
        return self

    @property
    def on_cloud_run(self) -> bool:
        return bool(self.k_service)

    @property
    def internal_invoker_list(self) -> list[str]:
        return [i.strip() for i in self.internal_invokers.split(",") if i.strip()]


@dataclass(frozen=True)
class Policy:
    fashion_allow_min: float
    fashion_refuse_max: float
    unsafe_refuse_min: float
    video_max_frames: int
    video_sample_fps: float
    video_max_seconds: int

    @property
    def version(self) -> str:
        raw = json.dumps(self.__dict__, sort_keys=True).encode()
        return f"gate-1-{hashlib.sha256(raw).hexdigest()[:8]}"


def policy_of(settings: Settings) -> Policy:
    return Policy(
        fashion_allow_min=settings.fashion_allow_min,
        fashion_refuse_max=settings.fashion_refuse_max,
        unsafe_refuse_min=settings.unsafe_refuse_min,
        video_max_frames=settings.video_max_frames,
        video_sample_fps=settings.video_sample_fps,
        video_max_seconds=settings.video_max_seconds,
    )


@lru_cache
def get_settings() -> Settings:
    return Settings()
