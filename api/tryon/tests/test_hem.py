"""Where the hem is drafted so it hangs just above the floor."""

from __future__ import annotations

import numpy as np
import pytest

from tryon.hem import MAX_PASSES, corrected_floor, lift_lower, panel_of_each_vertex


def test_a_hem_that_reaches_below_the_floor_is_drafted_shorter_by_the_miss():
    assert corrected_floor(132.0, 2.0, -9.5) == pytest.approx(132.0 - 11.5)


def test_a_hem_that_stops_short_is_drafted_longer():
    assert corrected_floor(130.0, 2.0, 12.0) == pytest.approx(140.0)


def test_a_hem_where_it_is_wanted_is_left_alone():
    assert corrected_floor(130.0, 2.0, 2.0) is None
    assert corrected_floor(130.0, 2.0, 2.9) is None


def test_the_passes_are_bounded():
    assert 1 <= MAX_PASSES <= 4


def test_a_seam_vertex_takes_the_panel_of_its_nearest_neighbour_and_the_lower_garment_is_raised_to_the_waist():
    # a bodice piece (three vertices, the last on a seam) and a skirt piece below it (the first on a seam: the waist ring)
    labels = ["left_ftorso", "left_ftorso", "stitch_3", "stitch_4", "skirt_front", "skirt_front"]
    verts = np.array([[0, 140.0, 0], [1, 120.0, 0], [2, 106.0, 0], [0, 99.0, 0], [1, 50.0, 0], [2, 2.0, 0]], dtype=float)
    panels = panel_of_each_vertex(verts, labels, ring=[3])
    assert panels == ["left_ftorso", "left_ftorso", "left_ftorso", "skirt_ring", "skirt_front", "skirt_front"]
    moved, lift = lift_lower(verts, panels, [3], waist=110.0)
    assert lift == 11.0
    assert moved[:3, 1].tolist() == [140.0, 120.0, 106.0] and moved[3:, 1].tolist() == [110.0, 61.0, 13.0]


def test_a_garment_with_no_waist_ring_or_no_lower_panel_stays_where_it_is():
    verts = np.zeros((3, 3))
    assert lift_lower(verts, ["skirt_front"] * 3, [], waist=110.0)[1] == 0.0
    assert lift_lower(verts, ["left_ftorso"] * 3, [0], waist=110.0)[1] == 0.0
