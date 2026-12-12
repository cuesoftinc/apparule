"""The customer's own body: sex, hair styles, headwear (R52). Real Anny, so `make verify-body3d`."""

from __future__ import annotations

from dataclasses import replace

import numpy as np
import pytest

from body3d import PRESETS
from body3d import hair as hair_mod
from body3d.body import build_geometry
from body3d.headwear import build_headwear
from body3d.params import WRAPS


@pytest.fixture(scope="module")
def geom():
    return build_geometry(PRESETS["amara"], 168.0)


def shoulder_to_hip(gender: float) -> float:
    body = build_geometry(replace(PRESETS["tom"], gender=gender, name="sex"), 175.0)
    heads = body.bone_heads
    return float(abs(heads["upperarm01.L"][0]) / abs(heads["upperleg01.L"][0]))


def test_a_male_body_and_a_female_body_are_built_differently() -> None:
    assert shoulder_to_hip(0.05) > shoulder_to_hip(0.95) + 0.02


@pytest.mark.parametrize("style", [s for s in hair_mod.ids() if s != hair_mod.BALD])
def test_every_hair_style_grows_hair_on_the_head(geom, style: str) -> None:
    strands = hair_mod.generate(geom, style, strand_scale=0.02)
    assert len(strands.points) >= 200 and np.isfinite(strands.points).all()
    frame = hair_mod.head_frame(geom)
    assert strands.points[:, 0, 1].min() > frame.eye_y - 0.12  # every root is on the head


def test_longer_styles_hang_lower(geom) -> None:
    low = {s: float(hair_mod.generate(geom, s, strand_scale=0.02).points[..., 1].min()) for s in ("low_cut", "bob", "straight", "locs", "braids")}
    assert low["low_cut"] > low["bob"] > low["straight"] > low["locs"] > low["braids"]


def test_a_bald_head_has_no_hair_and_no_darkened_scalp() -> None:
    assert hair_mod.scalp_show(hair_mod.BALD) == 0.0
    assert hair_mod.scalp_show("fade") > 0.0


def test_a_hijab_leaves_the_face_open_and_covers_the_crown_and_the_neck(geom) -> None:
    cloth = build_headwear(geom, "hijab").positions
    frame = hair_mod.head_frame(geom)
    cz = frame.centre[2]
    face = (np.abs(cloth[:, 0]) < 0.03) & (cloth[:, 2] > cz + 0.08) & (cloth[:, 1] > frame.chin_y + 0.03) & (cloth[:, 1] < frame.brow_y)
    assert not face.any()
    assert (cloth[:, 1] > frame.top_y - 0.01).any()
    neck_back = (cloth[:, 2] < cz) & (np.abs(cloth[:, 0]) < 0.03) & (cloth[:, 1] < frame.chin_y)
    assert neck_back.any()


def test_a_head_wrap_covers_the_crown_and_leaves_ears_and_neck_bare(geom) -> None:
    cloth = build_headwear(geom, "head_wrap").positions
    frame = hair_mod.head_frame(geom)
    assert (cloth[:, 1] > frame.top_y - 0.01).any()
    assert cloth[:, 1].min() > frame.eye_y - 0.07  # nothing reaches the neck
    ears = (np.abs(cloth[:, 0]) > 0.07) & (np.abs(cloth[:, 1] - frame.eye_y) < 0.03) & (np.abs(cloth[:, 2] - frame.centre[2]) < 0.03)
    assert not ears.any()


def test_the_headwear_is_not_a_style_of_hair() -> None:
    assert set(WRAPS).isdisjoint(hair_mod.ids())


def test_the_chosen_pair_share_one_look() -> None:
    woman, man = PRESETS["chosen"], PRESETS["chosen_man"]
    for preset in (woman, man):
        preset.validate()
    assert (woman.skin_tone, woman.hair, woman.hair_colour, woman.eye_colour) == (man.skin_tone, man.hair, man.hair_colour, man.eye_colour)
    assert woman.skin_tone == "very_deep" and woman.hair_colour == "black"
    assert woman.gender > 0.9 > 0.1 > man.gender
