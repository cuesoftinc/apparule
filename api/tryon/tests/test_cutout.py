"""tryon.cutout: the person mask becomes a transparent ground around the person with no backdrop halo; no clear person leaves the picture alone."""

from __future__ import annotations

import io

import pytest

np = pytest.importorskip("numpy")
Image = pytest.importorskip("PIL.Image")
ndi = pytest.importorskip("scipy.ndimage")

from PIL import ImageDraw, ImageFilter  # noqa: E402

from tryon import cutout  # noqa: E402

BACKDROP = (248, 248, 246)
SKIN = (150, 90, 60)
W, H = 120, 200


def person_picture(floor: bool = False) -> tuple[bytes, np.ndarray]:
    """A skin-coloured figure on a near-white backdrop, its edge blurred as a photo's is; the mask a segmenter gives is two pixels too generous."""
    image = Image.new("RGB", (W, H), BACKDROP)
    draw = ImageDraw.Draw(image)
    draw.ellipse((40, 10, 80, 50), fill=SKIN)
    draw.rectangle((45, 45, 75, 175), fill=SKIN)
    if floor:
        draw.ellipse((30, 172, 90, 196), fill=(215, 215, 215))  # the floor's shadow under the feet
    image = image.filter(ImageFilter.GaussianBlur(1.5))
    person = np.zeros((H, W), dtype=bool)
    person[10:176, 38:82] = True
    mask = ndi.binary_dilation(person, iterations=2).astype(np.float32)
    if floor:
        mask[172:196, 30:90] = 1.0  # the segmenter took the shadow as person
    out = io.BytesIO()
    image.save(out, format="PNG")
    return out.getvalue(), mask


def cut(floor: bool = False) -> np.ndarray:
    picture, mask = person_picture(floor)
    out = cutout.cut_out(picture, lambda im: mask)
    return np.asarray(Image.open(io.BytesIO(out)).convert("RGBA"))


def test_the_person_is_opaque_and_the_backdrop_transparent():
    rgba = cut()
    assert rgba[100, 60, 3] == 255 and rgba[100, 5, 3] == 0 and rgba[2, 60, 3] == 0


def test_the_edge_is_feathered_not_a_hard_step():
    assert any(0 < v < 255 for v in cut()[100, :, 3])


def test_no_near_white_pixel_stays_within_three_pixels_of_the_edge():
    rgba = cut()
    visible = rgba[:, :, 3] > 255 * 0.2
    near_edge = visible & (ndi.distance_transform_edt(visible) <= 3)
    whitish = rgba[:, :, :3].min(axis=2) > 235
    assert near_edge.sum() > 100  # the edge ring was read
    assert not (near_edge & whitish).any()


def test_the_floor_and_its_shadow_under_the_feet_are_dropped():
    rgba = cut(floor=True)
    assert rgba[185, 60, 3] == 0 and rgba[185, 40, 3] == 0
    assert rgba[150, 60, 3] == 255  # the legs stay


def test_grey_clothing_over_the_feet_is_kept_with_the_feet():
    """Grey leggings reach into the feet band: only the floor below and beside the feet goes, so the legs and feet stay joined to the body."""
    image = Image.new("RGB", (W, H), BACKDROP)
    draw = ImageDraw.Draw(image)
    draw.ellipse((40, 10, 80, 50), fill=SKIN)
    draw.rectangle((45, 45, 75, 150), fill=SKIN)
    draw.rectangle((45, 150, 75, 172), fill=(170, 170, 172))  # grey leggings down to the ankles
    draw.rectangle((50, 172, 70, 184), fill=SKIN)  # the feet
    draw.ellipse((36, 182, 84, 190), fill=(215, 215, 215))  # the floor's shadow, over the soles
    person = np.zeros((H, W), dtype=bool)
    person[10:173, 45:76] = True
    person[172:185, 50:71] = True
    mask = ndi.binary_dilation(person, iterations=2).astype(np.float32)
    mask[182:190, 36:84] = 1.0  # the segmenter took the shadow as person
    out = io.BytesIO()
    image.save(out, format="PNG")
    rgba = np.asarray(Image.open(io.BytesIO(cutout.cut_out(out.getvalue(), lambda im: mask))).convert("RGBA"))
    assert rgba[170, 60, 3] == 255 and rgba[177, 60, 3] == 255  # the leggings in the feet band, and the feet
    assert rgba[188, 60, 3] == 0 and rgba[186, 40, 3] == 0  # the floor under and beside them


@pytest.mark.parametrize("fill", [0.0, 1.0])
def test_a_picture_with_no_clear_person_is_left_alone(fill):
    picture, _ = person_picture()
    assert cutout.cut_out(picture, lambda im: np.full((im.height, im.width), fill, dtype=np.float32)) is None


def test_a_fault_in_the_segmenter_leaves_the_picture_alone():
    picture, _ = person_picture()

    def broken(image):
        raise RuntimeError("no model")

    assert cutout.cut_out(picture, broken) is None
