"""tryon.cutout: the person mask becomes a transparent ground around the person; no clear person leaves the picture alone."""

from __future__ import annotations

import io

import pytest

np = pytest.importorskip("numpy")
Image = pytest.importorskip("PIL.Image")

from tryon import cutout  # noqa: E402


def photo() -> bytes:
    b = io.BytesIO()
    Image.new("RGB", (80, 120), (140, 140, 140)).save(b, format="JPEG")
    return b.getvalue()


def person_in_the_middle(image) -> "np.ndarray":
    mask = np.zeros((image.height, image.width), dtype=np.float32)
    mask[10:110, 25:55] = 1.0
    return mask


def test_the_person_is_opaque_and_the_backdrop_transparent():
    out = cutout.cut_out(photo(), person_in_the_middle)
    alpha = np.asarray(Image.open(io.BytesIO(out)).convert("RGBA"))[:, :, 3]
    assert out[:4] == b"\x89PNG" and alpha[60, 40] == 255 and alpha[60, 2] == 0 and alpha[2, 40] == 0


def test_the_edge_is_feathered_not_a_hard_step():
    out = cutout.cut_out(photo(), person_in_the_middle)
    row = np.asarray(Image.open(io.BytesIO(out)).convert("RGBA"))[60, :, 3]
    assert any(0 < v < 255 for v in row)


@pytest.mark.parametrize("fill", [0.0, 1.0])
def test_a_picture_with_no_clear_person_is_left_alone(fill):
    assert cutout.cut_out(photo(), lambda im: np.full((im.height, im.width), fill, dtype=np.float32)) is None


def test_a_fault_in_the_segmenter_leaves_the_picture_alone():
    def broken(image):
        raise RuntimeError("no model")

    assert cutout.cut_out(photo(), broken) is None
