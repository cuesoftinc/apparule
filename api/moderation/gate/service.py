"""One upload in, one verdict out (schema: api/common/contract/moderation.verdict.schema.json)."""

import logging
import time
import uuid
from collections.abc import Sequence

from app.config import Policy, Settings
from classifier import FashionClassifier, FrameScores
from gate import media as media_mod
from gate import policy as rules
from gate.copy import message_for

log = logging.getLogger("moderation")

# Frames scored per classifier call; the request deadline is checked between calls.
CHUNK = 8


def message_for_large(reason: str) -> str:
    if reason == "cuts":
        return "This video changes scene too often for us to check. Trim it or use fewer cuts, then try again."
    if reason == "frames":
        return "Those videos are too long to check together. Send fewer or shorter clips."
    return "That video is too large to check"


class GateError(Exception):
    """A request the gate cannot judge, in the ecosystem error envelope's terms."""

    def __init__(self, status: int, code: str, message: str, details: dict | None = None):
        super().__init__(message)
        self.status, self.code, self.message, self.details = status, code, message, details or {}


class Gate:
    def __init__(self, classifier: FashionClassifier, policy: Policy, settings: Settings, contract=None):
        self.classifier = classifier
        self.policy = policy
        self.settings = settings
        self.contract = contract

    def moderate(self, kind: str, files: Sequence[bytes]) -> dict:
        checks = rules.CHECKS.get(kind)
        if checks is None:
            raise GateError(422, "validation_failed", f"kind must be one of {', '.join(sorted(rules.CHECKS))}", {"field": "kind"})
        if not 1 <= len(files) <= self.settings.max_items:
            raise GateError(422, "validation_failed", f"Send 1 to {self.settings.max_items} files", {"field": "items"})

        if sum(len(data) for data in files) > self.settings.max_request_bytes:
            raise GateError(413, "file_too_large", "That upload is too large", {"max_bytes": self.settings.max_request_bytes})
        deadline = time.monotonic() + self.settings.request_deadline_seconds
        decoded, budget, pixels_left = [], self.policy.max_request_frames, self.policy.video_max_decoded_pixels
        for index, data in enumerate(files):
            item = self._decode(kind, index, data, deadline, pixels_left)
            budget -= len(item.frames)
            pixels_left -= item.decoded_pixels
            if budget < 0:
                raise GateError(422, "video_too_large", message_for_large("frames"), {"index": index, "reason": "frames"})
            decoded.append(item)
        flat = [frame for item in decoded for frame in item.frames]
        scores = self._classify(flat, deadline)

        results, offset = [], 0
        for index, item in enumerate(decoded):
            chunk = scores[offset : offset + len(item.frames)]
            offset += len(item.frames)
            results.append(rules.judge_item(index, item.media, chunk, checks, self.policy, item.cuts, capture=kind == "capture"))

        decider = rules.overall(results)
        outcome = decider.outcome
        reason = None
        if outcome == rules.UNSAFE:
            reason = decider.unsafe_category
        elif outcome != rules.ALLOWED:
            reason = rules.REASON[outcome]
        verdict = {
            "decision_id": str(uuid.uuid4()),
            "outcome": outcome,
            "reason": reason,
            "message": message_for(outcome, decider.media, kind),
            "gate_kind": kind,
            "checks": list(checks),
            "model_version": self.classifier.version,
            "policy_version": self.policy.version,
            "index": None if outcome == rules.ALLOWED else decider.index,
            "items": [
                {
                    "index": r.index,
                    "media": r.media,
                    "frames": r.frames,
                    "outcome": r.outcome,
                    "fashion_score": r.fashion_score,
                    "unsafe_scores": r.unsafe_scores,
                }
                for r in results
            ],
        }
        if self.contract is not None:
            self.contract.validate_data("apparule.moderation.verdict", verdict)
        log.info(
            "gate decided",
            extra={
                "step": "moderate",
                "decision_id": verdict["decision_id"],
                "kind": kind,
                "outcome": outcome,
                "reason": reason,
                "items": len(results),
                "frames": len(flat),
                "model_version": verdict["model_version"],
                "policy_version": verdict["policy_version"],
            },
        )
        return verdict

    def _decode(self, kind: str, index: int, data: bytes, deadline: float, pixels_left: int) -> media_mod.Frames:
        where = {"index": index}
        found = media_mod.sniff(data)
        if found is None:
            raise GateError(415, "unsupported_type", "Upload a JPEG, PNG or WebP photo", where)
        if found == "video" and kind not in rules.VIDEO_KINDS:
            raise GateError(415, "unsupported_type", "Videos are not accepted here", where)
        limit = self.settings.max_video_bytes if found == "video" else self.settings.max_image_bytes
        if len(data) > limit:
            raise GateError(413, "file_too_large", "That file is too large", {**where, "max_bytes": limit})
        try:
            if found == "video":
                return media_mod.decode_video(data, self.policy, seconds_left=deadline - time.monotonic(), pixels_left=pixels_left)
            return media_mod.decode_image(data, self.policy.image_max_pixels)
        except media_mod.ImageTooLarge as exc:
            raise GateError(413, "file_too_large", "That file is too large", {**where, "max_pixels": self.policy.image_max_pixels}) from exc
        except media_mod.VideoTooLong as exc:
            raise GateError(422, "video_too_long", "That video is too long", {**where, "max_seconds": self.policy.clip_seconds}) from exc
        except media_mod.VideoTooLarge as exc:
            raise GateError(422, "video_too_large", message_for_large(exc.reason), {**where, "reason": exc.reason}) from exc
        except media_mod.UnreadableMedia as exc:
            raise GateError(422, "undecodable_image", "That file couldn't be read", where) from exc

    def _classify(self, frames: list, deadline: float) -> list[FrameScores]:
        """Scores in chunks, so a request that runs out of its deadline is
        refused as busy between chunks and never holds the classifier past it."""
        try:
            scores: list[FrameScores] = []
            for start in range(0, len(frames), CHUNK):
                if scores and time.monotonic() > deadline:
                    raise TimeoutError("request deadline passed while scoring")
                scores.extend(self.classifier.classify(frames[start : start + CHUNK]))
            if len(scores) != len(frames):
                raise ValueError("classifier returned a different number of scores than frames")
            return [s.checked() for s in scores]
        except TimeoutError as exc:
            raise GateError(503, "busy", "The photo check is busy; try again shortly", {"retry_after": 5}) from exc
        except Exception as exc:
            log.exception("classifier failed", extra={"step": "classify", "frames": len(frames)})
            raise GateError(503, "classifier_unavailable", "The photo check is unavailable; try again shortly", {"retry_after": 30}) from exc
