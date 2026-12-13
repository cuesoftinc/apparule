"""post3d.preview_png and the real processor wired to fake stages. Needs numpy, scipy, Pillow and pygltflib (the tryon venv)."""

from __future__ import annotations

import io
import json

import pytest

np = pytest.importorskip("numpy")
pytest.importorskip("scipy")
pytest.importorskip("pygltflib")
Image = pytest.importorskip("PIL.Image")

from test_post3d import tube  # noqa: E402

from tryon import post3d  # noqa: E402
from worker.processor import GarmentProcessor  # noqa: E402
from worker.runner import Runner  # noqa: E402


def decode(png: bytes):
    assert png[:8] == b"\x89PNG\r\n\x1a\n"
    return Image.open(io.BytesIO(png)).convert("RGBA")


def test_the_preview_is_a_front_view_with_the_garment_over_the_body():
    body_v, body_f = tube(15)
    cloth_v, cloth_f = tube(17)
    img = decode(post3d.preview_png(cloth_v, cloth_f, body_v, body_f, "#b8592f", (240, 360)))
    assert img.size == (240, 360)
    r, g, b, a = img.getpixel((120, 180))
    assert a == 255 and r > g > b and r > 100  # the cloth's orange at the middle, not the skin or the ground
    assert img.getpixel((2, 2))[3] == 0  # transparent ground
    alpha = np.asarray(img)[:, :, 3]
    ys, xs = np.nonzero(alpha)
    assert ys.min() >= 0 and ys.max() < 360 and (ys.max() - ys.min()) > 300  # the figure fills the frame's height


def test_the_body_shows_where_the_cloth_does_not_reach():
    body_v, body_f = tube(15)
    cloth_v, cloth_f = tube(17, h=85.0)  # the lower half of the body only
    img = decode(post3d.preview_png(cloth_v, cloth_f, body_v, body_f, "#2040c0", (240, 360)))
    low, high = img.getpixel((120, 300)), img.getpixel((120, 120))
    assert low[2] > low[0] and high[0] > high[2]  # blue cloth below, skin colour above


def test_the_preview_follows_the_colour():
    body_v, body_f = tube(15)
    cloth_v, cloth_f = tube(17)
    red = decode(post3d.preview_png(cloth_v, cloth_f, body_v, body_f, "#d02020", (120, 180))).getpixel((60, 90))
    green = decode(post3d.preview_png(cloth_v, cloth_f, body_v, body_f, "#20d020", (120, 180))).getpixel((60, 90))
    assert red[0] > red[1] and green[1] > green[0]


class FakeDrape:
    def __init__(self):
        self.last_body = None

    def __call__(self, reading, job_id):
        body_v, body_f = tube(15)
        cloth_v, _ = tube(17)
        self.last_body = (body_v, body_f)
        return cloth_v, tube(17)[1], body_v


def test_the_processor_writes_the_glb_preview_design_and_cloth(tmp_path):
    reading = {"design": {"settings": {"meta.upper": "Shirt"}}, "wearer": "female", "base_colour": "#336699", "summary": "a shirt"}
    p = GarmentProcessor(lambda images, hint: reading, FakeDrape(), Runner())
    out = tmp_path / "out"
    result = p.process({"job_id": "j1", "post_id": "p1"}, [], out)
    assert result["status"] == "ready" and result["wearer"] == "female"
    assert sorted(f.name for f in out.iterdir()) == ["j1.cloth.npz", "j1.design.json", "j1.glb", "j1.preview.png"]
    assert decode((out / "j1.preview.png").read_bytes()).size == (480, 720)
    assert json.loads((out / "j1.design.json").read_text())["base_colour"] == "#336699"
    z = np.load(out / "j1.cloth.npz")
    assert set(z.files) == {"v", "f", "ref"}


def test_a_failed_reading_is_a_failed_result_with_the_plain_reason(tmp_path):
    def read(images, hint):
        raise ValueError("No garment found in the picture.")

    result = GarmentProcessor(read, FakeDrape(), Runner()).process({"job_id": "j2", "sketch_id": "s"}, [], tmp_path)
    assert result["status"] == "failed" and "No garment found" in result["reason"] and result["sketch_id"] == "s"
    assert not list(tmp_path.glob("j2.*"))


def test_the_side_view_turns_the_body_and_the_cloth_stays_over_the_skin_it_lies_on():
    body_v, body_f = tube(15)
    cloth_v, cloth_f = tube(15.2)  # lies on the skin, so the sort of their centroids alone would mix the two
    front = decode(post3d.preview_png(cloth_v, cloth_f, body_v, body_f, "#2040c0", (120, 180)))
    side = decode(post3d.preview_png(cloth_v, cloth_f, body_v, body_f, "#2040c0", (120, 180), yaw=90.0))
    for img in (front, side):
        px = np.asarray(img)[:, :, :3].astype(int)
        covered = np.asarray(img)[:, :, 3] > 0
        skin = (px[:, :, 0] > px[:, :, 2] + 30) & covered
        assert skin.sum() < 0.01 * covered.sum()  # no skin speckles through cloth that lies on it
    assert post3d.preview_png(cloth_v, cloth_f, body_v, body_f, "#2040c0", (120, 180), yaw=180.0) != post3d.preview_png(cloth_v, cloth_f, body_v, body_f, "#2040c0", (120, 180))
