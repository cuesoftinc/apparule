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
    # Where the real model's weights are cached (empty: the Hugging Face
    # default), whether it may only read that cache (never fetch at start), and
    # how many CPU threads one forward pass uses.
    model_cache_dir: str = ""
    model_offline: bool = False
    model_threads: int = 4

    # Thresholds on the classifier's 0..1 scores. Starting values until the
    # model is calibrated on Nigerian fashion and known-bad images.
    fashion_allow_min: float = 0.70
    fashion_refuse_max: float = 0.30
    unsafe_refuse_min: float = 0.35

    max_items: int = 10
    # A whole request's body is refused (413) past this before it is read, and
    # the decodes of all its videos together may take no more than
    # request_deadline_seconds; each file is also held to its own limit below.
    max_request_bytes: int = 128 * 1024 * 1024
    request_deadline_seconds: float = 90.0
    max_image_bytes: int = 12 * 1024 * 1024
    # An image is refused before decoding when its header says it is wider x
    # taller than this (the same bound api/uploads re-encodes under).
    image_max_pixels: int = 50_000_000
    max_video_bytes: int = 100 * 1024 * 1024
    # A clip is scored at one random time in every 1/video_sample_fps seconds
    # (at most video_max_frames of them, so every 0.5 s of a 120 s clip) and at
    # every cut. A cut is a 16 x 16 thumbnail that differs from the last frame's
    # by video_cut_threshold (mean of 0 to 255). One new on the thumbnail (more
    # than video_cut_distinct from every scored frame) counts against
    # video_max_cuts; one that matches a scored thumbnail is left out only when it
    # is the same picture at the size the classifier sees (gate/decode_worker.py),
    # else it is scored against what is left of max_request_frames. More cuts than
    # either budget refuse the clip. Frames are scored at no more than
    # video_frame_edge pixels on the long side (the model takes 256), and one
    # request may score no more than max_request_frames in all.
    video_max_frames: int = 240
    video_sample_fps: float = 2.0
    video_max_cuts: int = 120
    video_cut_threshold: float = 8.0
    video_cut_distinct: float = 3.0
    video_frame_edge: int = 512
    max_request_frames: int = 480
    video_max_seconds: int = 120
    # A clip is refused before decoding when a frame is over video_max_pixels
    # (width x height), by the decoder when a picture size in the stream is far
    # over it, and while decoding when the frames so far hold more than
    # video_max_decoded_pixels or decoding runs past video_decode_seconds. The
    # decoding child may use no more than video_decode_memory_bytes of address
    # space (0: no cap). The decoded budget is the worst clip api/uploads
    # produces: 120 s x 30 fps x 1280 x 1280.
    video_max_pixels: int = 1920 * 1080
    video_max_decoded_pixels: int = 6_000_000_000
    video_decode_seconds: float = 30.0
    video_decode_memory_bytes: int = 1536 * 1024 * 1024
    # How far a frame's spacing may stray from the clip's median spacing
    # (0.2 is 20 %); a variable frame rate beyond it is refused.
    video_fps_jitter: float = 0.2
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
        if self.model_threads < 1:
            raise ValueError("MODEL_THREADS must be positive")
        if self.video_max_frames < 1 or self.video_sample_fps <= 0 or self.classify_concurrency < 1:
            raise ValueError("VIDEO_MAX_FRAMES, VIDEO_SAMPLE_FPS and CLASSIFY_CONCURRENCY must be positive")
        if self.video_max_cuts < 0 or self.video_cut_threshold <= 0 or self.video_cut_distinct <= 0 or self.video_frame_edge < 64:
            raise ValueError("VIDEO_MAX_CUTS must not be negative, VIDEO_CUT_THRESHOLD and VIDEO_CUT_DISTINCT must be positive, VIDEO_FRAME_EDGE at least 64")
        if self.max_request_frames < self.video_max_frames + self.video_max_cuts:
            raise ValueError("MAX_REQUEST_FRAMES must hold at least one clip: VIDEO_MAX_FRAMES plus VIDEO_MAX_CUTS")
        if self.video_max_pixels < 1 or self.video_max_decoded_pixels < 1 or self.video_decode_seconds <= 0 or self.image_max_pixels < 1:
            raise ValueError("IMAGE_MAX_PIXELS, VIDEO_MAX_PIXELS, VIDEO_MAX_DECODED_PIXELS and VIDEO_DECODE_SECONDS must be positive")
        if self.max_request_bytes < 1 or self.request_deadline_seconds <= 0:
            raise ValueError("MAX_REQUEST_BYTES and REQUEST_DEADLINE_SECONDS must be positive")
        if self.video_decode_memory_bytes < 0:
            raise ValueError("VIDEO_DECODE_MEMORY_BYTES must not be negative (0 is no cap)")
        if not 0 <= self.video_fps_jitter < 1:
            raise ValueError("VIDEO_FPS_JITTER must be within 0 to 1")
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
    image_max_pixels: int
    video_max_frames: int
    video_sample_fps: float
    video_max_cuts: int
    video_cut_threshold: float
    video_cut_distinct: float
    video_frame_edge: int
    max_request_frames: int
    video_max_seconds: int
    video_max_pixels: int
    video_max_decoded_pixels: int
    video_decode_seconds: float
    video_decode_memory_bytes: int
    video_fps_jitter: float

    @property
    def version(self) -> str:
        raw = json.dumps(self.__dict__, sort_keys=True).encode()
        return f"gate-1-{hashlib.sha256(raw).hexdigest()[:8]}"


def policy_of(settings: Settings) -> Policy:
    return Policy(
        fashion_allow_min=settings.fashion_allow_min,
        fashion_refuse_max=settings.fashion_refuse_max,
        unsafe_refuse_min=settings.unsafe_refuse_min,
        image_max_pixels=settings.image_max_pixels,
        video_max_frames=settings.video_max_frames,
        video_sample_fps=settings.video_sample_fps,
        video_max_cuts=settings.video_max_cuts,
        video_cut_threshold=settings.video_cut_threshold,
        video_cut_distinct=settings.video_cut_distinct,
        video_frame_edge=settings.video_frame_edge,
        max_request_frames=settings.max_request_frames,
        video_max_seconds=settings.video_max_seconds,
        video_max_pixels=settings.video_max_pixels,
        video_max_decoded_pixels=settings.video_max_decoded_pixels,
        video_decode_seconds=settings.video_decode_seconds,
        video_decode_memory_bytes=settings.video_decode_memory_bytes,
        video_fps_jitter=settings.video_fps_jitter,
    )


@lru_cache
def get_settings() -> Settings:
    return Settings()
