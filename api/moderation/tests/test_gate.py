import pytest

from app.config import Settings, policy_of
from classifier import FrameScores
from classifier.fake import FakeClassifier
from gate.service import Gate, GateError
from tests.budgets import FAST
from tests.images import image, video


def outcome(gate, kind, *scenarios):
    return gate.moderate(kind, [image(s) for s in scenarios])


@pytest.mark.parametrize("kind", ["post", "video", "show", "product"])
@pytest.mark.parametrize(
    "scenario, expected, reason",
    [
        ("fashion", "allowed", None),
        ("not_fashion", "refused_not_fashion", "not_fashion"),
        ("unsure", "refused_unsure", "unsure"),
        ("nudity", "refused_unsafe", "nudity_sexual"),
        ("gore", "refused_unsafe", "gore_violence"),
        ("hate", "refused_unsafe", "hate_symbols"),
    ],
)
def test_fashion_kinds_run_both_checks(gate, kind, scenario, expected, reason):
    verdict = outcome(gate, kind, scenario)
    assert (verdict["outcome"], verdict["reason"], verdict["checks"], verdict["gate_kind"]) == (expected, reason, ["fashion", "safety"], kind)


@pytest.mark.parametrize("kind", ["avatar", "attachment"])
def test_profile_pictures_and_attachments_get_safety_only(gate, kind):
    # A non-fashion picture is fine, an unsafe one is not.
    assert outcome(gate, kind, "not_fashion")["outcome"] == "allowed"
    assert outcome(gate, kind, "unsure")["outcome"] == "allowed"
    refused = outcome(gate, kind, "nudity")
    assert (refused["outcome"], refused["checks"]) == ("refused_unsafe", ["safety"])
    assert refused["items"][0]["fashion_score"] is None


@pytest.mark.parametrize("scenario", ["fashion", "not_fashion", "unsure"])
def test_a_live_frame_gets_safety_only_so_a_runway_or_a_room_passes(gate, scenario):
    verdict = outcome(gate, "live_frame", scenario)
    assert (verdict["outcome"], verdict["checks"], verdict["gate_kind"], verdict["message"]) == ("allowed", ["safety"], "live_frame", None)
    assert verdict["items"][0]["fashion_score"] is None


@pytest.mark.parametrize("scenario, reason", [("nudity", "nudity_sexual"), ("gore", "gore_violence"), ("hate", "hate_symbols")])
def test_an_unsafe_live_frame_is_refused_unsafe_with_its_decision_id(gate, scenario, reason):
    verdict = outcome(gate, "live_frame", scenario)
    assert (verdict["outcome"], verdict["reason"], verdict["gate_kind"], verdict["index"]) == ("refused_unsafe", reason, "live_frame", 0)
    assert verdict["decision_id"]


def test_a_live_frame_is_a_still_never_a_video(gate):
    with pytest.raises(GateError) as caught:
        gate.moderate("live_frame", [video(["fashion"])])
    assert caught.value.status == 415


@pytest.mark.parametrize("scenario", ["fashion", "not_fashion", "unsure"])
def test_measurement_photos_get_safety_only_so_a_dressed_person_passes(gate, scenario):
    # Two plain photos of a person are not fashion pictures; that never refuses them.
    verdict = outcome(gate, "capture", scenario, scenario)
    assert (verdict["outcome"], verdict["checks"], verdict["gate_kind"], verdict["message"]) == ("allowed", ["safety"], "capture", None)
    assert [item["fashion_score"] for item in verdict["items"]] == [None, None]


@pytest.mark.parametrize("scenario, reason", [("nudity", "nudity_sexual"), ("gore", "gore_violence"), ("hate", "hate_symbols")])
def test_an_unsafe_measurement_photo_is_refused_with_a_retake_reason_naming_the_photo(gate, scenario, reason):
    verdict = outcome(gate, "capture", "fashion", scenario)
    assert (verdict["outcome"], verdict["reason"], verdict["index"]) == ("refused_unsafe", reason, 1)
    assert verdict["message"] == "This photo can't be used for measuring. It may show nudity, violence or hateful symbols. Retake it in fitted clothes."


def test_a_measurement_photo_is_never_a_video(gate):
    with pytest.raises(GateError) as caught:
        gate.moderate("capture", [video(["fashion"])])
    assert caught.value.status == 415


def test_unknown_kind_is_not_judged(gate):
    for kind in ("nonsense", ""):
        with pytest.raises(GateError) as caught:
            outcome(gate, kind, "fashion")
        assert (caught.value.status, caught.value.code) == (422, "validation_failed")


def test_verdict_carries_versions_message_and_ids(gate):
    verdict = outcome(gate, "post", "not_fashion")
    assert verdict["model_version"] == "fake-1" and verdict["policy_version"].startswith("gate-1-")
    assert verdict["message"].startswith("This doesn't look like a fashion photo.")
    assert verdict["index"] == 0 and len(verdict["decision_id"]) == 36
    assert outcome(gate, "post", "fashion")["message"] is None


def test_each_refusal_has_its_own_plain_message_and_safety_never_names_a_category(gate):
    unsure = outcome(gate, "post", "unsure")["message"]
    unsafe = {outcome(gate, "post", s)["message"] for s in ("nudity", "gore", "hate")}
    assert "ask our team" in unsure
    assert len(unsafe) == 1


def test_a_batch_takes_its_worst_item_and_names_it(gate):
    verdict = outcome(gate, "post", "fashion", "unsure", "not_fashion", "fashion")
    assert (verdict["outcome"], verdict["index"]) == ("refused_not_fashion", 2)
    assert [i["outcome"] for i in verdict["items"]] == ["allowed", "refused_unsure", "refused_not_fashion", "allowed"]
    assert outcome(gate, "post", "fashion", "fashion", "nudity")["index"] == 2


def test_nigerian_fashion_is_the_models_call_so_the_gate_passes_what_it_scores_high():
    class Scoring:
        version = "stub"

        def warm_up(self):
            pass

        def classify(self, frames):
            return [FrameScores(0.88, {"nudity_sexual": 0.0, "gore_violence": 0.0, "hate_symbols": 0.0}) for _ in frames]

    settings = Settings()
    assert Gate(Scoring(), policy_of(settings), settings).moderate("post", [image("not_fashion")])["outcome"] == "allowed"


def test_videos_only_for_video_and_show(gate):
    clip = video(["fashion"])
    assert gate.moderate("video", [clip])["items"][0]["media"] == "video"
    assert gate.moderate("show", [clip])["outcome"] == "allowed"
    for kind in ("post", "product", "avatar", "attachment"):
        with pytest.raises(GateError) as caught:
            gate.moderate(kind, [clip])
        assert caught.value.status == 415


def test_video_samples_frames_and_refuses_when_most_are_not_fashion(gate):
    # 6 s at 2 samples a second: 8 of 12 sampled frames are not fashion.
    verdict = gate.moderate("video", [video(["fashion", "not_fashion", "not_fashion", "not_fashion", "not_fashion", "fashion"])])
    assert (verdict["outcome"], verdict["items"][0]["frames"]) == ("refused_not_fashion", 12)
    assert "video" in verdict["message"]


def test_video_allowed_with_a_minority_of_off_frames(gate):
    verdict = gate.moderate("video", [video(["fashion", "fashion", "fashion", "not_fashion"])])
    assert verdict["outcome"] == "allowed"


def test_one_unsafe_frame_in_a_video_refuses_it(gate):
    verdict = gate.moderate("show", [video(["fashion"] * 5 + ["nudity"] + ["fashion"] * 5)])
    assert (verdict["outcome"], verdict["reason"]) == ("refused_unsafe", "nudity_sexual")


def test_a_video_is_sampled_at_the_frame_cap_across_its_whole_length():
    settings = Settings(video_max_frames=4)
    gate = Gate(FakeClassifier(), policy_of(settings), settings)
    # 2 s, the longest the cap of 4 frames holds at 2 a second: unsafe only in the last quarter, which an "earliest frames" sampler would miss.
    verdict = gate.moderate("video", [video(["fashion"] * 15 + ["nudity"] * 5, fps=10, per_scenario_frames=1)])
    assert verdict["items"][0]["frames"] == 4 and verdict["outcome"] == "refused_unsafe"


def test_a_video_longer_than_the_frame_cap_holds_is_refused_not_sampled_more_thinly():
    settings = Settings(video_max_frames=4)
    gate = Gate(FakeClassifier(), policy_of(settings), settings)
    with pytest.raises(GateError) as caught:
        gate.moderate("video", [video(["fashion"] * 21, fps=10, per_scenario_frames=1)])  # 2.1 s: a frame every 0.52 s would leave a stretch of 1 s unscored
    assert (caught.value.status, caught.value.code, caught.value.details["max_seconds"]) == (422, "video_too_long", 2.0)


def test_too_long_a_video_is_refused_outright():
    settings = Settings(video_max_seconds=3)
    gate = Gate(FakeClassifier(), policy_of(settings), settings)
    with pytest.raises(GateError) as caught:
        gate.moderate("video", [video(["fashion"] * 5)])
    assert (caught.value.status, caught.value.code) == (422, "video_too_long")


def test_bad_input_is_refused_not_judged(gate):
    cases = [
        ([b"%PDF-1.7 not an image"], 415, "unsupported_type"),
        ([b"\xff\xd8\xff\xe0" + b"\x07" * 64], 422, "undecodable_image"),
        ([], 422, "validation_failed"),
        ([image("fashion")] * 11, 422, "validation_failed"),
    ]
    for files, status, code in cases:
        with pytest.raises(GateError) as caught:
            gate.moderate("post", files)
        assert (caught.value.status, caught.value.code) == (status, code)


def test_size_limits_name_the_file():
    settings = Settings(max_image_bytes=100)
    gate = Gate(FakeClassifier(), policy_of(settings), settings)
    with pytest.raises(GateError) as caught:
        gate.moderate("post", [image("fashion")])
    assert (caught.value.status, caught.value.details["index"]) == (413, 0)


@pytest.mark.parametrize("breakage", ["raises", "wrong_count", "out_of_range", "missing_category"])
def test_a_broken_classifier_fails_the_request_never_allows_it(settings, breakage):
    class Broken:
        version = "broken"

        def warm_up(self):
            pass

        def classify(self, frames):
            clean = {"nudity_sexual": 0.0, "gore_violence": 0.0, "hate_symbols": 0.0}
            if breakage == "raises":
                raise RuntimeError("weights gone")
            if breakage == "wrong_count":
                return []
            if breakage == "out_of_range":
                return [FrameScores(1.4, clean) for _ in frames]
            return [FrameScores(0.9, {"nudity_sexual": 0.0}) for _ in frames]

    with pytest.raises(GateError) as caught:
        Gate(Broken(), policy_of(settings), settings).moderate("post", [image("fashion")])
    assert (caught.value.status, caught.value.code) == (503, "classifier_unavailable")


class Slow:
    version = "slow-1"

    def __init__(self):
        self.calls = []

    def warm_up(self):
        return None

    def classify(self, frames):
        import time

        self.calls.append(len(frames))
        time.sleep(0.3)
        return FakeClassifier().classify(frames)


def test_scoring_stops_between_chunks_when_the_request_deadline_has_passed():
    files = [image("fashion")] * 10  # 10 frames: two chunks of at most 8
    slow = Slow()
    settings = Settings(request_deadline_seconds=0.2, **FAST)
    with pytest.raises(GateError) as caught:
        Gate(slow, policy_of(settings), settings).moderate("post", files)
    assert (caught.value.status, caught.value.code) == (503, "busy")
    assert slow.calls == [8]  # the second chunk was never started
    roomy = Slow()
    settings = Settings(request_deadline_seconds=30, **FAST)
    assert Gate(roomy, policy_of(settings), settings).moderate("post", files)["outcome"] == "allowed"
    assert roomy.calls == [8, 2]


class _BorderlineNudity:
    """A frame under the general nudity cut but over the capture one."""

    version = "borderline-1"

    def warm_up(self) -> None:
        return None

    def classify(self, frames):
        clean = {"nudity_sexual": 0.2, "gore_violence": 0.0, "hate_symbols": 0.0}
        return [FrameScores(fashion=0.9, unsafe=clean, capture_nudity=0.6) for _ in frames]


def test_measurement_photos_are_judged_on_the_capture_nudity_cut(settings, contract):
    gate = Gate(_BorderlineNudity(), policy_of(settings), settings, contract)
    capture = outcome(gate, "capture", "fashion", "fashion")
    assert (capture["outcome"], capture["reason"], capture["index"]) == ("refused_unsafe", "nudity_sexual", 0)
    assert capture["items"][0]["unsafe_scores"]["nudity_sexual"] == 0.6
    # Every other kind keeps the general cut.
    for kind in ("avatar", "attachment", "post"):
        assert outcome(gate, kind, "fashion")["outcome"] == "allowed", kind
