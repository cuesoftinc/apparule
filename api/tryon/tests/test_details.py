import io

import numpy as np
from PIL import Image

from tryon import details, post3d


def _jacket():
    """A tube (a torso, 0.55 m across, 0.7 m tall, 12 rings of 16) standing at the floor with its top at 1.3 m."""
    ring = np.linspace(0, 2 * np.pi, 16, endpoint=False)
    v = np.array([[0.27 * np.sin(a), 0.6 + 0.7 * i / 11, 0.15 * np.cos(a)] for i in range(12) for a in ring])
    f = [(i * 16 + j, i * 16 + (j + 1) % 16, (i + 1) * 16 + j) for i in range(11) for j in range(16)] + [
        ((i + 1) * 16 + (j + 1) % 16, (i + 1) * 16 + j, i * 16 + (j + 1) % 16) for i in range(11) for j in range(16)
    ]
    return v, np.array(f)


def test_the_halves_split_the_cloth_without_moving_it():
    v, f = _jacket()
    n = post3d.vertex_normals(v, f)
    nv, nf, nn, half = details.split_halves(v, f, n)
    assert len(nf) == len(f) and set(np.unique(half)) == {0, 1}
    assert len(nv) > len(v)
    assert {tuple(np.round(p, 6)) for p in nv} == {tuple(np.round(p, 6)) for p in v}


def test_only_what_the_pattern_cannot_draw_is_painted_and_it_shows_in_the_texture():
    assert details.painted(["buttons", "drawstring", "pockets", "nonsense"]) == ["buttons", "pockets"]
    v, _ = _jacket()
    png, lay = details.atlas(v, ["placket", "buttons", "hem_band"])
    px = np.asarray(Image.open(io.BytesIO(png)).convert("L"))
    assert px.shape == (details.HALF_PX, 2 * details.HALF_PX) and px.min() < 100 and (px == 255).mean() > 0.9
    assert px[:, details.HALF_PX :].min() > 170  # the back has a hem band's line, no buttons


def test_a_plain_garment_carries_its_marks_and_a_printed_one_does_not():
    v, f = _jacket()

    class G:
        def __init__(self):
            self.prims, self.imgs, self.extras = [], [], {}

        asset_extras: dict = {}

        def add_image(self, data, mime, name):
            self.imgs.append(mime)
            return 0

        def add_texture(self, image):
            return 0

        def add_material(self, spec):
            return 0

        def add_mesh(self, name, prims):
            self.prims = prims
            return 0

        def add_node(self, name, mesh):
            return 0

    g = G()
    g.asset_extras = {}
    post3d.garment_nodes(v * 100, f, 0.0, "#585e54", {}, {"colour": "#585e54", "swatch": None, "fabric": "nylon", "printed": False}, ["buttons", "pockets"])(g)
    assert g.imgs == ["image/png"] and "TEXCOORD_0" in g.prims[0]["attributes"] and g.prims[0]["indices"].max() < len(g.prims[0]["attributes"]["POSITION"])
    p = G()
    p.asset_extras = {}
    post3d.garment_nodes(v * 100, f, 0.0, "#585e54", {}, {"colour": "#585e54", "swatch": "AAAA", "fabric": "wax", "printed": True}, ["buttons"])(p)
    assert p.imgs == ["image/jpeg"]
