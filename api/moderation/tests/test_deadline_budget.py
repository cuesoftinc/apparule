"""The frame and decode budgets are sized from the deadline: the worst request they accept finishes inside it, with its margin.

A request spends its time decoding every pixel of its clips and then scoring every frame, one at a time. The figures are measured
on the deploy's own limits (docs/flows/upload-gate.md section 7, api/moderation/scripts/measure_gate_time.py); these tests fail
when a budget is raised past what the deadline holds, when a figure is lowered to make a budget fit, or when a clip could still be
accepted that the budgets do not cover.
"""

import pytest

from app.config import Settings, policy_of
from classifier import FrameScores
from classifier.fake import FakeClassifier
from gate import media
from gate import service as service_mod
from gate.service import Gate, GateError
from tests.images import frame, video

MARGIN = 0.10  # the margin the owner asked for (ruling C55): the worst accepted request leaves a tenth of the deadline unspent


def test_the_worst_request_the_default_budgets_accept_fits_the_deadline_with_its_margin():
    s = Settings()
    decoding = s.decode_seconds_per_gpx * s.video_max_decoded_pixels / 1e9
    scoring = s.model_seconds_per_frame * s.max_request_frames
    assert decoding + scoring <= (1 - MARGIN) * s.request_deadline_seconds
    assert s.deadline_margin >= MARGIN
    assert s.worst_case_seconds == pytest.approx(decoding + scoring)
    assert s.seconds_allowed == pytest.approx((1 - s.deadline_margin) * s.request_deadline_seconds)


def test_the_measured_figures_are_not_lowered_to_make_a_budget_fit():
    # Homebox, 2 CPU, 2 GiB, MODEL_THREADS=2, the real model: 0.983 to 0.995 s a frame on two sibling threads and 1.6 to 2.4 s a
    # billion decoded pixels. A faster host is measured again and these change together with the budgets and the docs.
    s = Settings()
    assert s.model_seconds_per_frame >= 0.98
    assert s.decode_seconds_per_gpx >= 2.4
    assert s.request_deadline_seconds == 90


@pytest.mark.parametrize(
    "raised",
    [
        {"max_request_frames": 78},
        {"max_request_frames": 480},
        {"video_max_decoded_pixels": 6_000_000_000},
        {"model_seconds_per_frame": 1.1},
        {"decode_seconds_per_gpx": 5.0},
        {"request_deadline_seconds": 60},
        {"deadline_margin": 0.2},
    ],
)
def test_a_budget_raised_past_the_deadline_stops_the_service_from_starting(raised):
    with pytest.raises(ValueError, match="REQUEST_DEADLINE_SECONDS"):
        Settings(**raised)


def test_the_largest_budget_that_fits_is_allowed_and_one_frame_more_is_not():
    Settings(max_request_frames=77)  # 3.75 s of decoding and 77 s of scoring: 80.75 s of 90
    with pytest.raises(ValueError):
        Settings(max_request_frames=78)


def test_what_the_child_may_keep_adds_up_to_the_request_budget_and_covers_nothing_longer_than_the_budget_holds():
    s = Settings()
    limits = media.decode_limits(policy_of(s))
    assert limits["max_frames"] + limits["max_cuts"] + limits["max_lookalikes"] == s.max_request_frames
    assert limits["max_seconds"] * limits["sample_fps"] <= limits["max_frames"]
    assert limits["max_seconds"] < s.video_max_seconds  # the gateway's 120 s is more than the budget holds
    assert limits["max_decoded_pixels"] == s.video_max_decoded_pixels
    assert media.decode_limits(policy_of(s), pixels_left=7)["max_decoded_pixels"] == 7


class Clock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now


class Metered(FakeClassifier):
    """Scores a frame in as long as the model takes for one."""

    def __init__(self, clock: Clock, seconds: float):
        super().__init__()
        self.clock, self.seconds = clock, seconds

    def classify(self, frames) -> list[FrameScores]:
        self.clock.now += self.seconds * len(frames)
        return super().classify(frames)


def test_a_request_at_every_budget_finishes_inside_the_deadline_with_its_margin(monkeypatch):
    settings = Settings()
    policy = policy_of(settings)
    clock = Clock()
    monkeypatch.setattr(service_mod, "time", type("T", (), {"monotonic": staticmethod(clock)}))
    start = clock.now

    def widest_clip(data, policy, sample_phase=None, seconds_left=None, pixels_left=None):
        """What a clip at every budget costs: every pixel the request may decode, then the most frames a clip may keep."""
        clock.now += settings.decode_seconds_per_gpx * pixels_left / 1e9
        kept = [frame("fashion")] * policy.max_request_frames
        cuts = policy.max_request_frames - policy.video_max_frames
        return media.Frames("video", kept, cuts=cuts, decoded_pixels=pixels_left)

    monkeypatch.setattr(media, "decode_video", widest_clip)
    gate = Gate(Metered(clock, settings.model_seconds_per_frame), policy, settings)
    verdict = gate.moderate("video", [video(["fashion"] * 2)])
    assert verdict["outcome"] == "allowed"  # not a 503: the deadline was never reached
    assert verdict["items"][0]["frames"] == policy.video_max_frames
    assert clock.now - start <= (1 - MARGIN) * settings.request_deadline_seconds


def test_a_frame_past_the_request_budget_is_refused_before_it_is_scored(monkeypatch):
    settings = Settings()
    policy = policy_of(settings)
    scored = []

    def one_over(data, policy, sample_phase=None, seconds_left=None, pixels_left=None):
        return media.Frames("video", [frame("fashion")] * (policy.max_request_frames + 1), cuts=0, decoded_pixels=1)

    monkeypatch.setattr(media, "decode_video", one_over)

    class Spy(FakeClassifier):
        def classify(self, frames):
            scored.append(len(frames))
            return super().classify(frames)

    with pytest.raises(GateError) as caught:
        Gate(Spy(), policy, settings).moderate("video", [video(["fashion"] * 2)])
    assert (caught.value.status, caught.value.code, caught.value.details["reason"]) == (422, "video_too_large", "frames")
    assert scored == []


def test_the_decode_budget_is_one_requests_not_each_clips(monkeypatch):
    settings = Settings()
    seen = []

    def spend(data, policy, sample_phase=None, seconds_left=None, pixels_left=None):
        seen.append(pixels_left)
        return media.Frames("video", [frame("fashion")], decoded_pixels=pixels_left // 4)

    monkeypatch.setattr(media, "decode_video", spend)
    clip = video(["fashion"] * 2)
    Gate(FakeClassifier(), policy_of(settings), settings).moderate("video", [clip, clip, clip])
    total = settings.video_max_decoded_pixels
    assert seen == [total, total - total // 4, total - total // 4 - (total - total // 4) // 4]


def test_a_clip_that_decodes_past_what_the_request_has_left_is_refused(monkeypatch):
    settings = Settings()
    one_clip = video(["fashion"] * 2)

    def greedy(data, policy, sample_phase=None, seconds_left=None, pixels_left=None):
        if pixels_left <= 0:
            raise media.VideoTooLarge("decoded_pixels")
        return media.Frames("video", [frame("fashion")], decoded_pixels=pixels_left)

    monkeypatch.setattr(media, "decode_video", greedy)
    with pytest.raises(GateError) as caught:
        Gate(FakeClassifier(), policy_of(settings), settings).moderate("video", [one_clip, one_clip])
    assert (caught.value.status, caught.value.code, caught.value.details["reason"], caught.value.details["index"]) == (422, "video_too_large", "decoded_pixels", 1)
