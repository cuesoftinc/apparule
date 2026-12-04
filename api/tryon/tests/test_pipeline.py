import numpy as np

from tryon.measure import measure_body
from tryon.pipeline import TAPE_ERROR_CM, make_outfit, tape_measures


def test_tape_measures_move_every_measure_within_the_tape_error_and_repeat(man):
    exact, a, b = measure_body(man), tape_measures(man), tape_measures(man)
    assert a == b and set(a) == set(exact)
    diffs = np.array([a[k] - exact[k] for k in exact])
    assert np.abs(diffs).max() <= TAPE_ERROR_CM + 0.06 and np.abs(diffs).max() > 0.3


def test_zero_tape_error_gives_the_exact_measures_and_without_drops_them(woman):
    assert tape_measures(woman, 0.0) == measure_body(woman)
    assert "hip" not in tape_measures(woman, without=("hip",))


def test_an_outfit_says_what_it_was_drafted_from_and_what_it_was_read_on(woman, tmp_path):
    o = make_outfit(woman, tmp_path, without=("hip",))
    dress = o.readout["garments"][0]
    assert "tape measures" in o.readout["basis"] and "estimated" in o.readout["basis"]
    assert dress["sources"] == {"hip": "estimated"} and dress["drafted_from_measures"].get("hip") is None
    hip = {z["zone"]: z for z in dress["fit"]}["hip"]
    assert hip["note"] and hip["body_cm"] == o.measures["hip"]
    assert dress["min_clearance_cm"] > 0.0
