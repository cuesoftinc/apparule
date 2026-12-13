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
    # every cut. A cut is a 64 x 64 picture that differs from the last frame's by
    # video_cut_threshold (mean of 0 to 255) or by video_cut_adapt times the
    # median of the last 15 differences, whichever is more, but never by more
    # than video_cut_ceiling (a change that large is always a cut). One new on the
    # 16 x 16 thumbnail (more than video_cut_distinct from every scored frame)
    # counts against video_max_cuts; one that matches a scored thumbnail is left
    # out only when it is near-identical to a scored frame as scored
    # (gate/decode_worker.py), else it is scored against what is left of
    # max_request_frames. More cuts than
    # either budget refuse the clip. Frames are scored at no more than
    # video_frame_edge pixels on the long side (the model takes 256), and one
    # request may score no more than max_request_frames in all.
    video_max_frames: int = 40
    video_sample_fps: float = 2.0
    video_max_cuts: int = 17
    video_cut_threshold: float = 2.0
    video_cut_adapt: float = 3.0
    video_cut_ceiling: float = 8.0
    video_cut_distinct: float = 3.0
    video_frame_edge: int = 512
    max_request_frames: int = 76
    video_max_seconds: int = 120
    # A clip is refused before decoding when a frame is over video_max_pixels
    # (width x height), by the decoder when a picture size in the stream is far
    # over it, and while decoding when the frames so far hold more than
    # video_max_decoded_pixels or decoding runs past video_decode_seconds. The
    # decoding child may use no more than video_decode_memory_bytes of address
    # space (0: no cap). The decoded budget is one request's, all its clips
    # together: the longest clip the frame budget accepts (video_max_frames /
    # video_sample_fps, 20 s) at 30 fps and 1920 x 1080 is 1.24 Gpx.
    video_max_pixels: int = 1920 * 1080
    video_max_decoded_pixels: int = 1_500_000_000
    video_decode_seconds: float = 30.0
    video_decode_memory_bytes: int = 1536 * 1024 * 1024
    # How far a frame's spacing may stray from the clip's median spacing
    # (0.2 is 20 %); a variable frame rate beyond it is refused.
    video_fps_jitter: float = 0.2
    # Classifier calls running at once; more wait, then are refused as busy.
    classify_concurrency: int = 1
    classify_queue_seconds: float = 8.0
    # What the budgets above are sized from, measured on the deploy's own limits (2 CPU, 2 GiB, MODEL_THREADS=2) on an
    # x86-64 host with the real model: seconds the model takes per frame (0.98 to 1.00 over 2 sibling threads), seconds
    # decoding takes per billion decoded pixels (1.6 to 2.4, rounded up), and the share of request_deadline_seconds a
    # request must leave unspent. Settings refuses to start when the worst request the budgets allow (decode_seconds_per_gpx
    # x video_max_decoded_pixels plus model_seconds_per_frame x max_request_frames) needs more than the rest of the deadline.
    model_seconds_per_frame: float = 1.0
    decode_seconds_per_gpx: float = 2.5
    deadline_margin: float = 0.10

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
        if self.video_max_cuts < 0 or self.video_cut_distinct <= 0 or self.video_frame_edge < 64:
            raise ValueError("VIDEO_MAX_CUTS must not be negative, VIDEO_CUT_DISTINCT must be positive, VIDEO_FRAME_EDGE at least 64")
        if self.video_cut_threshold <= 0 or self.video_cut_adapt < 0 or self.video_cut_ceiling < self.video_cut_threshold:
            raise ValueError("VIDEO_CUT_THRESHOLD must be positive, VIDEO_CUT_ADAPT not negative, VIDEO_CUT_CEILING at least VIDEO_CUT_THRESHOLD")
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
        if self.model_seconds_per_frame <= 0 or self.decode_seconds_per_gpx < 0 or not 0 <= self.deadline_margin < 1:
            raise ValueError("MODEL_SECONDS_PER_FRAME must be positive, DECODE_SECONDS_PER_GPX not negative, DEADLINE_MARGIN within 0 to 1")
        if self.worst_case_seconds > self.seconds_allowed:
            raise ValueError(
                f"the budgets allow a request of {self.worst_case_seconds:.1f} s ({self.max_request_frames} frames at {self.model_seconds_per_frame:g} s, "
                f"{self.video_max_decoded_pixels / 1e9:g} Gpx decoded at {self.decode_seconds_per_gpx:g} s); "
                f"REQUEST_DEADLINE_SECONDS {self.request_deadline_seconds:g} less a {self.deadline_margin:.0%} margin leaves {self.seconds_allowed:.1f} s: "
                "lower MAX_REQUEST_FRAMES or VIDEO_MAX_DECODED_PIXELS"
            )
        return self

    @property
    def worst_case_seconds(self) -> float:
        """The longest a request the budgets accept can take: decoding every pixel the decode budget allows, then scoring every frame the request budget allows."""
        return self.decode_seconds_per_gpx * self.video_max_decoded_pixels / 1e9 + self.model_seconds_per_frame * self.max_request_frames

    @property
    def seconds_allowed(self) -> float:
        return self.request_deadline_seconds * (1 - self.deadline_margin)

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
    video_cut_adapt: float
    video_cut_ceiling: float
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
    def clip_seconds(self) -> float:
        """The longest clip that is scored: the frame budget holds one frame per 1/video_sample_fps seconds, so a longer clip is refused rather than sampled more thinly."""
        return min(float(self.video_max_seconds), self.video_max_frames / self.video_sample_fps)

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
        video_cut_adapt=settings.video_cut_adapt,
        video_cut_ceiling=settings.video_cut_ceiling,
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
