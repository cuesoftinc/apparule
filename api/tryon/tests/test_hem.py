"""Where the hem is drafted so it hangs just above the floor."""

from __future__ import annotations

import pytest

from tryon.hem import MAX_PASSES, corrected_floor


def test_a_hem_that_reaches_below_the_floor_is_drafted_shorter_by_the_miss():
    assert corrected_floor(132.0, 2.0, -9.5) == pytest.approx(132.0 - 11.5)


def test_a_hem_that_stops_short_is_drafted_longer():
    assert corrected_floor(130.0, 2.0, 12.0) == pytest.approx(140.0)


def test_a_hem_where_it_is_wanted_is_left_alone():
    assert corrected_floor(130.0, 2.0, 2.0) is None
    assert corrected_floor(130.0, 2.0, 2.9) is None


def test_the_passes_are_bounded():
    assert 1 <= MAX_PASSES <= 4
