"""The rules: which checks an upload gets and how scores become outcomes."""

from collections.abc import Sequence
from dataclasses import dataclass

from app.config import UNSAFE_CATEGORIES, Policy
from classifier import FrameScores

ALLOWED = "allowed"
NOT_FASHION = "refused_not_fashion"
UNSURE = "refused_unsure"
UNSAFE = "refused_unsafe"

# Worst first: one unsafe file refuses the upload however fashionable the rest.
SEVERITY = (UNSAFE, NOT_FASHION, UNSURE, ALLOWED)

# Routing by upload kind (ruling C25). The two measurement photos (`capture`)
# get the safety check only: C25 lets them skip the fashion check, never safety.
CHECKS: dict[str, tuple[str, ...]] = {
    "post": ("fashion", "safety"),
    "video": ("fashion", "safety"),
    "show": ("fashion", "safety"),
    "product": ("fashion", "safety"),
    "avatar": ("safety",),
    "attachment": ("safety",),
    "capture": ("safety",),
    # A frame api/media takes from a live output every 10 s (flows/trust-safety.md §5): safety only, one still image.
    "live_frame": ("safety",),
}
# Kinds that may carry a video.
VIDEO_KINDS = frozenset({"video", "show"})


@dataclass(frozen=True)
class ItemResult:
    index: int
    media: str
    frames: int
    outcome: str
    fashion_score: float | None
    unsafe_scores: dict[str, float]
    # The highest category, when the item is unsafe (audit only).
    unsafe_category: str | None = None


def as_capture(frame: FrameScores) -> FrameScores:
    """The frame with its nudity score on the capture cut, where the model has one."""
    if frame.capture_nudity is None:
        return frame
    return FrameScores(frame.fashion, {**frame.unsafe, "nudity_sexual": max(frame.unsafe["nudity_sexual"], frame.capture_nudity)})


def frame_unsafe(frame: FrameScores, policy: Policy) -> str | None:
    """The worst category at or over the threshold, if any."""
    over = {name: score for name, score in frame.unsafe.items() if score >= policy.unsafe_refuse_min}
    return max(over, key=lambda name: over[name]) if over else None


def frame_fashion(frame: FrameScores, policy: Policy) -> str:
    if frame.fashion >= policy.fashion_allow_min:
        return "fashion"
    if frame.fashion <= policy.fashion_refuse_max:
        return "not_fashion"
    return "unsure"


def judge_item(index: int, media: str, frames: Sequence[FrameScores], checks: tuple[str, ...], policy: Policy, cuts: int = 0, capture: bool = False) -> ItemResult:
    """Any unsafe frame refuses the item. For fashion, a strict majority of
    clearly-not-fashion frames refuses it, a strict majority of fashion frames
    allows it, and anything between is unsure. The last `cuts` frames are
    safety-only: they are not counted, voted or averaged for fashion. A
    measurement photo (`capture`) is judged on the model's capture nudity cut."""
    if capture:
        frames = [as_capture(f) for f in frames]
    unsafe_scores = {name: max(f.unsafe[name] for f in frames) for name in UNSAFE_CATEGORIES}
    sampled = frames[: len(frames) - cuts]
    n = len(sampled)
    fashion_score = round(sum(f.fashion for f in sampled) / n, 4) if "fashion" in checks else None

    def result(outcome: str, category: str | None = None) -> ItemResult:
        return ItemResult(index, media, n, outcome, fashion_score, unsafe_scores, category)

    hits = [c for c in (frame_unsafe(f, policy) for f in frames) if c]
    if hits:
        return result(UNSAFE, max(set(hits), key=lambda c: unsafe_scores[c]))
    if "fashion" not in checks:
        return result(ALLOWED)
    votes = [frame_fashion(f, policy) for f in sampled]
    if votes.count("not_fashion") * 2 > n:
        return result(NOT_FASHION)
    if votes.count("fashion") * 2 > n:
        return result(ALLOWED)
    return result(UNSURE)


def overall(items: Sequence[ItemResult]) -> ItemResult:
    """The item that decides the upload: the worst outcome, earliest first."""
    return min(items, key=lambda item: (SEVERITY.index(item.outcome), item.index))


REASON = {NOT_FASHION: "not_fashion", UNSURE: "unsure"}
