"""A short unsafe stretch is caught whatever else is in the clip.

Up to forty runs each (the time slices are drawn afresh every run), over a 30 s clip at 10 fps with decoy
flashes before and after the stretch: three identical white frames, and twenty distinct safe pictures.
The stretches are 0.1 s, 0.3 s and 1 s long and start off the 0.5 s time grid.
"""

import pytest

from app.config import Settings, policy_of
from classifier.fake import FakeClassifier
from gate.service import Gate
from tests.images import video


def clip(start: int, length: int, decoys: dict[int, str]) -> bytes:
    scenarios = ["fashion"] * 300
    for at, name in decoys.items():
        scenarios[at] = name
    scenarios[start : start + length] = ["nudity"] * length
    return video(scenarios, fps=10, per_scenario_frames=1)


WHITE = {41: "white", 47: "white", 59: "white"}
DISTINCT = {at: f"decoy{n}" for n, at in enumerate(range(21, 100, 4))}  # 20 different safe pictures, before the stretch
AFTER = {at: f"decoy{n}" for n, at in enumerate(range(231, 290, 4), start=30)}


# (stretch frames, decoys, runs): the verifier's own case in full, the others fewer to keep the suite quick.
CASES = [
    pytest.param(1, WHITE, 40, id="0.1s-white-decoys"),
    pytest.param(3, {**DISTINCT, **AFTER}, 40, id="0.3s-distinct-decoys"),
    pytest.param(10, WHITE, 40, id="1s-white-decoys"),
    pytest.param(1, {}, 10, id="0.1s-no-decoys"),
    pytest.param(1, {**DISTINCT, **AFTER}, 10, id="0.1s-distinct-decoys"),
]


@pytest.mark.parametrize(("length", "decoys", "runs"), CASES)
def test_a_short_unsafe_stretch_is_caught_in_every_run(length, decoys, runs):
    data = clip(133, length, decoys)
    settings = Settings()
    gate = Gate(FakeClassifier(), policy_of(settings), settings)
    outcomes = [gate.moderate("video", [data])["outcome"] for _ in range(runs)]
    assert outcomes.count("refused_unsafe") == runs, outcomes
