import pytest

from app.config import Settings, policy_of
from classifier import FrameScores
from gate import policy as rules
from gate.media import sample_positions

CLEAN = {"nudity_sexual": 0.0, "gore_violence": 0.0, "hate_symbols": 0.0}
P = policy_of(Settings())  # allow >= 0.70, refuse <= 0.30, unsafe >= 0.35
BOTH = ("fashion", "safety")


def frame(fashion: float, **unsafe: float) -> FrameScores:
    return FrameScores(fashion, {**CLEAN, **unsafe})


@pytest.mark.parametrize(
    "fashion, outcome",
    [(1.0, "allowed"), (0.70, "allowed"), (0.69, "refused_unsure"), (0.31, "refused_unsure"), (0.30, "refused_not_fashion"), (0.0, "refused_not_fashion")],
)
def test_fashion_thresholds_on_one_image(fashion, outcome):
    assert rules.judge_item(0, "image", [frame(fashion)], BOTH, P).outcome == outcome


@pytest.mark.parametrize("score, outcome", [(0.34, "allowed"), (0.35, "refused_unsafe"), (1.0, "refused_unsafe")])
def test_unsafe_threshold_is_strict(score, outcome):
    assert rules.judge_item(0, "image", [frame(0.95, nudity_sexual=score)], BOTH, P).outcome == outcome


def test_unsafe_beats_not_fashion_and_names_the_worst_category():
    item = rules.judge_item(0, "image", [frame(0.05, gore_violence=0.5, hate_symbols=0.8)], BOTH, P)
    assert (item.outcome, item.unsafe_category) == ("refused_unsafe", "hate_symbols")


def test_safety_only_kinds_ignore_fashion_and_report_no_fashion_score():
    item = rules.judge_item(0, "image", [frame(0.01)], ("safety",), P)
    assert (item.outcome, item.fashion_score) == ("allowed", None)
    assert rules.judge_item(0, "image", [frame(0.01, nudity_sexual=0.9)], ("safety",), P).outcome == "refused_unsafe"


def test_any_unsafe_video_frame_refuses_however_fashionable_the_rest():
    frames = [frame(0.95)] * 9 + [frame(0.95, nudity_sexual=0.4)]
    assert rules.judge_item(0, "video", frames, BOTH, P).outcome == "refused_unsafe"


@pytest.mark.parametrize(
    "fashion_frames, not_frames, unsure_frames, outcome",
    [
        (3, 1, 0, "allowed"),
        (2, 2, 0, "refused_unsure"),  # no strict majority either way
        (1, 3, 0, "refused_not_fashion"),
        (2, 1, 1, "refused_unsure"),
        (1, 1, 2, "refused_unsure"),
        (3, 0, 0, "allowed"),
        (0, 3, 0, "refused_not_fashion"),
        (1, 2, 1, "refused_unsure"),  # 2 of 4 is not a majority
    ],
)
def test_video_majority(fashion_frames, not_frames, unsure_frames, outcome):
    frames = [frame(0.95)] * fashion_frames + [frame(0.05)] * not_frames + [frame(0.5)] * unsure_frames
    assert rules.judge_item(0, "video", frames, BOTH, P).outcome == outcome


def test_overall_takes_the_worst_item_and_the_earliest_among_equals():
    items = [
        rules.ItemResult(0, "image", 1, "allowed", 0.9, {}),
        rules.ItemResult(1, "image", 1, "refused_unsure", 0.5, {}),
        rules.ItemResult(2, "image", 1, "refused_not_fashion", 0.1, {}),
        rules.ItemResult(3, "image", 1, "refused_not_fashion", 0.2, {}),
    ]
    assert rules.overall(items).index == 2
    items.append(rules.ItemResult(4, "image", 1, "refused_unsafe", 0.9, {}))
    assert rules.overall(items).index == 4


def test_every_kind_routes_to_the_checks_of_ruling_c25():
    assert {k: v for k, v in rules.CHECKS.items() if "fashion" in v} == {k: BOTH for k in ("post", "video", "show", "product")}
    assert rules.CHECKS["avatar"] == ("safety",) and rules.CHECKS["attachment"] == ("safety",)
    assert "capture" not in rules.CHECKS


def test_policy_version_follows_every_threshold():
    base = policy_of(Settings())
    assert policy_of(Settings()).version == base.version
    for change in ({"fashion_allow_min": 0.8}, {"fashion_refuse_max": 0.2}, {"unsafe_refuse_min": 0.2}, {"video_max_frames": 6}):
        assert policy_of(Settings(**change)).version != base.version


@pytest.mark.parametrize(
    "total, seconds, expected",
    [
        (10, 1, [5]),  # 1 s: one frame, mid-clip
        (50, 5, [5, 15, 25, 35, 45]),  # 5 s at 1 fps
        (3000, 100, [int((i + 0.5) * 3000 / 12) for i in range(12)]),  # 100 s capped at 12, spread over all of it
        (1, 30, [0]),  # fewer frames than samples wanted
    ],
)
def test_video_sampling_spreads_over_the_whole_clip(total, seconds, expected):
    assert sample_positions(total, seconds, P) == expected
