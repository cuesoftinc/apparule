"""Garments on real Anny bodies. Run with `make test-anny` in an environment that has Anny and the CC0 assets."""

import os
from pathlib import Path

import numpy as np
import pytest

from tryon.anny_body import PRESETS, build_anny_body
from tryon.fit import fit_report
from tryon.measure import MEN, WOMEN, measure_body
from tryon.mesh import BodyField
from tryon.pipeline import make_outfit, write_outfit

ASSETS = Path(os.environ.get("TRYON_ASSETS", ""))


@pytest.fixture(scope="module", params=["f_average", "m_average"])
def body(request):
    sex, params = PRESETS[request.param]
    return build_anny_body(request.param, sex, params, 36.0 if sex == "male" else 28.0)


def test_body_is_an_adult_in_range(body):
    assert 150.0 < body.height < 195.0 and len(body.faces) > 20000


def test_measures_are_plausible(body):
    m = measure_body(body)
    assert set(WOMEN if body.sex == "female" else MEN) <= set(m)
    assert 60.0 < m["waist"] < 100.0 and 85.0 < m["hip"] < 110.0 and 30.0 < m["thigh"] < 62.0


def test_outfit_clears_the_skin_and_reads_fits(body, tmp_path):
    outfit = make_outfit(body, ASSETS)
    field = BodyField(body)
    for g in outfit.garments:
        used = np.unique(g.mesh.faces)
        assert field.signed(g.mesh.vertices[used]).min() >= 0.3
        rep = fit_report(g, body)
        assert {z.label for z in rep if z.zone != "length"} <= {"fits", "loose"}
    info = write_outfit(outfit, tmp_path, ASSETS)
    assert info["bytes"] > 1_000_000 and (tmp_path / f"{body.name}_readout.json").exists()
