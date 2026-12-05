"""The refusal probe's frames and pairings (anny_fit/probe.py); the pipeline it drives is covered by test_anny_fit.py."""

from types import SimpleNamespace

import cv2
import numpy as np

from anny_fit import probe


def _jpeg(h: int = 300, w: int = 200) -> bytes:
    image = np.random.default_rng(3).integers(0, 255, size=(h, w, 3)).astype(np.uint8)
    return cv2.imencode(".jpg", image)[1].tobytes()


def _shape(data: bytes) -> tuple[int, int]:
    return cv2.imdecode(np.frombuffer(data, dtype=np.uint8), cv2.IMREAD_COLOR).shape[:2]


def test_variants_are_five_frames_of_the_probe_size_and_repeat_for_a_seed():
    frames = probe.variants(_jpeg(), seed=4)
    assert len(frames) == 5 and {_shape(f) for f in frames} == {(1280, 960)}
    assert frames == probe.variants(_jpeg(), seed=4)
    assert frames != probe.variants(_jpeg(), seed=5)


def test_a_squashed_photo_is_narrower_and_as_tall():
    assert _shape(probe.squash(_jpeg(300, 200), 0.6)) == (300, 120)
    assert _shape(probe.squash(_jpeg(300, 200), 1.0)) == (300, 200)


def test_cross_sex_pairs_are_every_front_with_every_side_of_the_other_sex():
    subjects = [SimpleNamespace(id=f"{i}{sex}", sex=sex) for i, sex in enumerate(["women", "men", "women"])]
    pairs = probe.cross_sex_pairs(subjects)
    assert [(a.id, b.id) for a, b in pairs] == [("0women", "1men"), ("1men", "0women"), ("1men", "2women"), ("2women", "1men")]


def test_a_turned_photo_swaps_its_sides_for_a_quarter_turn_and_keeps_the_picture_whole_for_any_angle():
    assert _shape(probe.turn(_jpeg(300, 200), 90)) == (200, 300) and _shape(probe.turn(_jpeg(300, 200), 180)) == (300, 200)
    assert _shape(probe.turn(_jpeg(300, 200), 0)) == (300, 200)
    h, w = _shape(probe.turn(_jpeg(300, 200), 45))
    assert h > 300 * 0.7 and w > 200 * 0.7 and h * w > 300 * 200
