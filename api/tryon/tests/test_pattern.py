import xml.etree.ElementTree as ET

import numpy as np
import pytest

from tryon.fit import zone_level
from tryon.pattern import FABRIC_WIDTH, SA_HEM, SA_SIDE, SA_TOP, Piece, fabric_length, group_pieces, sheet_svg


@pytest.fixture(scope="module")
def dress_pieces(dress, woman):
    zones = {n: zone_level(woman, n) for n in ("bust", "waist", "hip")}
    return group_pieces(dress.mesh.pieces, zones)


def test_dress_has_six_panels_in_four_pattern_pieces(dress, dress_pieces):
    assert len(dress.mesh.pieces) == 6
    assert sorted(p.name for p in dress_pieces) == ["Centre back", "Centre front", "Side back", "Side front"]
    assert sum(p.copies for p in dress_pieces) == 6
    assert {p.name: p.copies for p in dress_pieces}["Side front"] == 2


def test_kaftan_and_trouser_pieces(kaftan, trousers, man):
    zones = {n: zone_level(man, n) for n in ("waist", "hip")}
    k = {p.name: p.copies for p in group_pieces(kaftan.mesh.pieces, zones)}
    assert k == {"Front": 1, "Back": 1, "Sleeve": 2}
    t = {p.name: p.copies for p in group_pieces(trousers.mesh.pieces, zones)}
    assert t == {"Front leg": 2, "Back leg": 2}


def test_panel_widths_add_up_to_the_garment_girth(dress, woman, dress_pieces):
    for zone in ("bust", "waist", "hip"):
        total = sum(p.widths_at[zone] * p.copies for p in dress_pieces)
        sh = dress.shells[0]
        pts = sh.P[int(np.abs(np.asarray(sh.levels) - zone_level(woman, zone)).argmin())]
        ring = float(np.linalg.norm(np.roll(pts, -1, axis=0) - pts, axis=1).sum())
        assert total == pytest.approx(ring, rel=0.04)


def _seg_dist(pt, poly):
    a, b = poly, np.roll(poly, -1, axis=0)
    ab = b - a
    t = np.clip(((pt - a) * ab).sum(1) / np.maximum((ab * ab).sum(1), 1e-12), 0.0, 1.0)
    return float(np.linalg.norm(a + t[:, None] * ab - pt, axis=1).min())


def _inside(pt, poly):
    x, y = pt
    xs, ys = poly[:, 0], poly[:, 1]
    x2, y2 = np.roll(xs, -1), np.roll(ys, -1)
    crosses = ((ys > y) != (y2 > y)) & (x < (x2 - xs) * (y - ys) / np.where(y2 == ys, 1e-12, y2 - ys) + xs)
    return bool(crosses.sum() % 2)


def test_seam_allowance_is_added_outside_the_sewing_line(dress_pieces):
    for p in dress_pieces:
        d = np.array([_seg_dist(q, p.cut) for q in p.seam[::6]])
        assert all(_inside(q, p.cut) for q in p.seam[::6])
        assert d.min() > SA_SIDE * 0.7 and d.max() < SA_HEM + 1.0  # corners cut a little under the allowance
        assert d.max() > SA_HEM - 1.0  # the hem allowance is the deepest


def test_the_flattened_panel_keeps_the_3d_length(dress, dress_pieces):
    cf = next(p for p in dress_pieces if p.name == "Centre front")
    assert cf.height - (SA_HEM + SA_TOP) > dress.draft.lengths["gown_length"] * 0.9


def test_fabric_length_shelf_packs_every_copy():
    p = Piece("a", "x", 3, np.zeros((1, 2)), np.zeros((1, 2)), [], 50.0, 100.0, {})
    q = Piece("b", "x", 1, np.zeros((1, 2)), np.zeros((1, 2)), [], 50.0, 40.0, {})
    assert fabric_length([p]) == 202.0  # two 50 cm pieces fit a 114 cm shelf, the third needs another
    assert fabric_length([p, q]) >= fabric_length([p])
    assert fabric_length([Piece("w", "x", 1, np.zeros((1, 2)), np.zeros((1, 2)), [], FABRIC_WIDTH - 2, 10.0, {})]) == 11.0


def test_svg_is_well_formed_and_complete(dress, dress_pieces, measures_w):
    svg = sheet_svg("Dress pattern", "mermaid", dress_pieces, {"bust": 79.3}, dress.draft.ease, dress.draft.notes)
    root = ET.fromstring(svg)
    polys = [e for e in root.iter() if e.tag.endswith("polygon")]
    assert len(polys) == 2 * len(dress_pieces)
    assert "Cut 2" in svg and "Seam allowance" in svg and "10 cm" in svg
    assert float(root.attrib["width"]) > 100.0
