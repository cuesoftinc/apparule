"""Stage 1 of the character fit, run in the venv that has mediapipe: face landmarks and body-part masks of the three reference photos and of the CG head.

    python character_lms.py REF_DIR CHARACTER MODELS_DIR OUT.npz [CG_IMAGE.png]

Writes <name>_lm (478 x 3: x px, y px, z px), <name>_seg (H x W labels: 0 background, 1 hair, 2 body skin, 3 face skin, 4 clothes, 5 other) for name
in front, three_quarter, side and cg.
"""

from __future__ import annotations

import sys
from pathlib import Path

import mediapipe as mp
import numpy as np
from mediapipe.tasks import python as mpp
from mediapipe.tasks.python import vision


def main() -> None:
    ref, character, models, out = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3]), Path(sys.argv[4])
    cg = sys.argv[5] if len(sys.argv) > 5 else None
    landmarker = vision.FaceLandmarker.create_from_options(
        vision.FaceLandmarkerOptions(
            base_options=mpp.BaseOptions(model_asset_path=str(models / "face_landmarker.task")),
            num_faces=1,
            min_face_detection_confidence=0.1,
            min_face_presence_confidence=0.1,
        )
    )
    segmenter = vision.ImageSegmenter.create_from_options(
        vision.ImageSegmenterOptions(base_options=mpp.BaseOptions(model_asset_path=str(models / "selfie_seg.tflite")), output_category_mask=True)
    )
    jobs = {"front": ref / f"{character} front.png", "three_quarter": ref / f"{character} three-quarter.png", "side": ref / f"{character} side.png"}
    if cg:
        jobs["cg"] = Path(cg)
    result: dict[str, np.ndarray] = {}
    for name, path in jobs.items():
        image = mp.Image.create_from_file(str(path))
        w, h = image.width, image.height
        detection = landmarker.detect(image)
        if not detection.face_landmarks:
            raise SystemExit(f"no face found in {path}")
        pts = np.array([[p.x * w, p.y * h, p.z * w] for p in detection.face_landmarks[0]])
        result[f"{name}_lm"] = pts
        result[f"{name}_size"] = np.array([w, h])
        if name != "cg":
            labels = segmenter.segment(image).category_mask.numpy_view()
            result[f"{name}_seg"] = np.array(labels, dtype=np.uint8).reshape(h, w)
        print(name, pts.shape, flush=True)
    np.savez_compressed(out, **result)


if __name__ == "__main__":
    main()
