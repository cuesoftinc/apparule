"""The capture guide traced from a silhouette keeps a constant gap to it."""

from pathlib import Path

import cv2
import numpy as np

from body3d.tools.capture_guide import HEIGHT, WIDTH, trace


def test_traced_outline_keeps_the_margin_all_round(tmp_path: Path) -> None:
    alpha = np.zeros((HEIGHT, WIDTH), np.uint8)
    cv2.ellipse(alpha, (1200, 640), (140, 420), 0, 0, 360, 255, -1)  # a torso
    cv2.rectangle(alpha, (500, 500), (1900, 540), 255, -1)  # arms held out
    image = np.zeros((HEIGHT, WIDTH, 4), np.uint8)
    image[:, :, 3] = alpha
    cv2.imwrite(str(tmp_path / "mask.png"), image)
    guide = trace(str(tmp_path / "mask.png"), 20.0)
    assert guide["gap_min"] > 20.0 - 2.0
    assert guide["gap_max"] < 20.0 + 2.0
    assert abs(guide["box"][0] - (1400 + 40)) < 4
    assert abs(guide["box"][1] - (840 + 40)) < 4
