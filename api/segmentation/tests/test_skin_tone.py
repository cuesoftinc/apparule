"""The skin tone read from a front photo (measurement/skin_tone.py): found by landmarks, graded by lightness, steady under warm and dim light."""

from dataclasses import dataclass

import numpy as np
import pytest

from body3d.params import SKIN_TONES
from measurement import skin_tone

W, H = 400, 600
ORDER = list(SKIN_TONES)


@dataclass
class Lm:
    x: float
    y: float
    z: float = 0.0
    visibility: float = 1.0


def landmarks(**moved) -> list[Lm]:
    """33 pose landmarks with the face of a person standing in the frame's top third, the rest out of view."""
    lm = [Lm(0.5, 0.5, 0, 0.0) for _ in range(33)]
    face = {0: (0.5, 0.17), 3: (0.44, 0.145), 6: (0.56, 0.145), 7: (0.38, 0.16), 8: (0.62, 0.16), 9: (0.47, 0.21), 10: (0.53, 0.21)}
    for i, (x, y) in face.items():
        lm[i] = Lm(x, y)
    for i, p in moved.items():
        lm[int(i[1:])] = p
    return lm


def photo(srgb: tuple[int, int, int], light=(1.0, 1.0, 1.0), noise=6.0, seed=1) -> tuple[np.ndarray, np.ndarray]:
    """A grey wall, a head of skin in `srgb` under a light that scales linear R, G, B, and the person's mask."""
    rng = np.random.default_rng(seed)
    lin = ((np.array(srgb) / 255.0 + 0.055) / 1.055) ** 2.4 * np.array(light)
    out = np.clip(np.where(lin <= 0.0031308, lin * 12.92, 1.055 * np.clip(lin, 0, None) ** (1 / 2.4) - 0.055), 0, 1) * 255
    image = np.full((H, W, 3), 120.0)
    yy, xx = np.mgrid[:H, :W]
    head = ((xx - 200) / 62) ** 2 + ((yy - 100) / 80) ** 2 <= 1
    image[head] = out + rng.normal(0, noise, (int(head.sum()), 3))
    image = np.clip(image, 0, 255).astype(np.uint8)
    return image[..., ::-1].copy(), head  # BGR, as cv2 decodes


@pytest.mark.parametrize("light", [(1, 1, 1), (1.15, 1.0, 0.78), (0.72, 0.72, 0.72)], ids=["neutral", "warm", "dim"])
@pytest.mark.parametrize("tone", ORDER)
def test_each_tone_is_read_within_one_step_under_neutral_warm_and_dim_light(tone, light):
    image, mask = photo(SKIN_TONES[tone], light)
    got = skin_tone.sample(image, landmarks(), mask)
    assert got is not None
    assert abs(ORDER.index(got) - ORDER.index(tone)) <= (0 if light == (1, 1, 1) else 1), f"{tone} read as {got}"


def test_deep_skin_in_warm_light_that_a_colour_filter_misses_reads_deep():
    # The grey-brown of N331's #504d44: a YCbCr skin filter calls it not skin, so the wall or the hair would decide.
    image, mask = photo((0x50, 0x4D, 0x44))
    assert skin_tone.sample(image, landmarks(), mask) in ("deep", "very_deep")
    warm, mask = photo((0x68, 0x46, 0x2E), (1.25, 1.0, 0.7))
    assert skin_tone.sample(warm, landmarks(), mask) in ("deep", "very_deep", "medium_deep")


def test_the_wall_and_the_hair_around_the_face_do_not_move_the_reading():
    image, mask = photo(SKIN_TONES["deep"])
    image[:, :150] = (250, 250, 250)  # a bright window left of the head
    image[:40, :] = (10, 10, 10)  # dark hair above it
    assert skin_tone.sample(image, landmarks(), mask) == "deep"


def test_a_patch_that_mixes_skin_and_something_dark_is_not_read():
    image, mask = photo(SKIN_TONES["light"])
    image[60:140, 150:185] = (15, 15, 15)  # a beard and a scarf over the outer half of each cheek
    image[60:140, 215:250] = (15, 15, 15)
    assert skin_tone.sample(image, landmarks(), mask) is None


def test_a_face_off_the_person_mask_or_too_small_gives_nothing():
    image, mask = photo(SKIN_TONES["medium"])
    assert skin_tone.sample(image, landmarks(), np.zeros_like(mask)) is None
    tiny = np.zeros_like(mask)
    tiny[95:99, 195:199] = True
    assert skin_tone.sample(image, landmarks(), tiny) is None


def test_a_colour_far_from_every_tone_gives_nothing():
    image, mask = photo((40, 90, 220))  # blue
    assert skin_tone.sample(image, landmarks(), mask) is None


def test_the_hand_is_read_when_the_face_is_hidden():
    image, mask = photo(SKIN_TONES["very_light"])
    image[:] = 120
    yy, xx = np.mgrid[:H, :W]
    hand = ((xx - 100) / 30) ** 2 + ((yy - 400) / 34) ** 2 <= 1
    image[hand] = SKIN_TONES["medium_deep"][::-1]
    mask = hand | mask
    lm = landmarks(**{"l3": Lm(0.44, 0.145, 0, 0.0), "l6": Lm(0.56, 0.145, 0, 0.0), "l0": Lm(0.5, 0.17, 0, 0.0)})
    lm[15], lm[19] = Lm(0.25, 0.64), Lm(0.25, 0.70)
    assert skin_tone.sample(image, lm, mask) == "medium_deep"


def test_a_photo_with_no_person_found_gives_nothing_and_a_failure_is_no_reading():
    image, mask = photo(SKIN_TONES["medium"])
    assert skin_tone.sample(image, [], mask) is None
    assert skin_tone.sample_safely(image, [object()], mask) is None  # landmarks that are not landmarks
    assert skin_tone.sample_safely(None, landmarks(), mask) is None


def test_the_same_photo_reads_the_same_tone_every_time():
    image, mask = photo(SKIN_TONES["medium_deep"], (1.15, 1.0, 0.8))
    assert len({skin_tone.sample(image, landmarks(), mask) for _ in range(5)}) == 1


# -- full-body frames: the face is a tenth of the width, the light is in the room ------------------------------------------------------------

FW, FH = 1080, 1920


def full_body(tone: str, light=(1.0, 1.0, 1.0), wall=(200, 200, 200), face=True, arms=True, seed=3) -> tuple[np.ndarray, np.ndarray, list[Lm]]:
    """A 1080 x 1920 frame: a light wall and a white shirt under `light`, the person's face and forearms in `tone`; BGR image, mask, landmarks."""
    import cv2

    rng = np.random.default_rng(seed)

    def lit(srgb) -> np.ndarray:
        lin = ((np.array(srgb, dtype=float) / 255.0 + 0.055) / 1.055) ** 2.4 * np.array(light)
        lin = np.clip(lin, 0, 1)
        return np.where(lin <= 0.0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - 0.055) * 255

    image = np.empty((FH, FW, 3))
    image[:] = lit(wall)
    mask = np.zeros((FH, FW), dtype=bool)
    yy, xx = np.mgrid[:FH, :FW]
    torso = (abs(xx - 540) < 150) & (yy > 420) & (yy < 1100)
    image[torso] = lit((235, 235, 235))  # a white shirt
    mask |= torso
    skin = lit(SKIN_TONES[tone])
    head = ((xx - 540) / 62) ** 2 + ((yy - 270) / 80) ** 2 <= 1
    image[head] = skin
    mask |= head
    pts = {"le": (0.30, 0.40), "re": (0.70, 0.40), "lw": (0.25, 0.52), "rw": (0.75, 0.52)}
    px = {k: (int(x * FW), int(y * FH)) for k, (x, y) in pts.items()}
    arm = np.zeros((FH, FW), dtype=np.uint8)
    for e, w in (("le", "lw"), ("re", "rw")):
        cv2.line(arm, px[e], px[w], 255, 40)
    arm = arm > 0
    image[arm] = skin
    mask |= arm
    image += rng.normal(0, 5, image.shape)
    image = np.clip(image, 0, 255).astype(np.uint8)
    lm = landmarks()
    face_pts = {0: (0.5, 0.145), 3: (0.47, 0.13), 6: (0.53, 0.13), 7: (0.45, 0.135), 8: (0.55, 0.135), 9: (0.49, 0.16), 10: (0.51, 0.16)}
    for i, (x, y) in face_pts.items():
        lm[i] = Lm(x, y, 0.0, 1.0 if face else 0.0)
    for i, (x, y) in {13: pts["le"], 14: pts["re"], 15: pts["lw"], 16: pts["rw"]}.items():
        lm[i] = Lm(x, y, 0.0, 1.0 if arms else 0.0)
    return image[..., ::-1].copy(), mask, lm


LIGHTS = {"neutral": (1, 1, 1), "warm": (1.15, 1.0, 0.78), "cool": (0.85, 1.0, 1.15), "dim": (0.72, 0.72, 0.72), "studio": (1.35, 1.35, 1.35)}


@pytest.mark.parametrize("light", list(LIGHTS), ids=list(LIGHTS))
@pytest.mark.parametrize("tone", ORDER)
def test_a_full_body_photo_reads_each_tone_within_one_step_in_every_light(tone, light):
    image, mask, lm = full_body(tone, LIGHTS[light])
    got = skin_tone.sample(image, lm, mask)
    assert got is not None, f"{tone} in {light} light gave no reading"
    assert abs(ORDER.index(got) - ORDER.index(tone)) <= 1, f"{tone} in {light} light read as {got}"


@pytest.mark.parametrize("tone", ORDER)
def test_the_forearms_alone_read_the_tone_when_the_face_is_hidden(tone):
    image, mask, lm = full_body(tone, LIGHTS["warm"], face=False)
    got = skin_tone.sample(image, lm, mask)
    assert got is not None and abs(ORDER.index(got) - ORDER.index(tone)) <= 1


def test_a_sleeve_over_the_forearms_does_not_pull_the_face_reading():
    image, mask, lm = full_body("deep")
    import cv2

    arm = np.zeros((FH, FW), dtype=np.uint8)
    for e, w in (((324, 768), (270, 998)), ((756, 768), (810, 998))):
        cv2.line(arm, e, w, 255, 40)
    sleeve = arm > 0
    image[sleeve] = (235, 235, 235)  # white sleeves, BGR
    assert skin_tone.sample(image, lm, mask) == "deep"


def test_a_photo_with_no_neutral_reference_is_read_as_it_is():
    image, mask, lm = full_body("medium_deep", wall=(70, 110, 160))  # a coloured wall, a white shirt still in frame
    got = skin_tone.sample(image, lm, mask)
    assert got is not None and abs(ORDER.index(got) - ORDER.index("medium_deep")) <= 1
