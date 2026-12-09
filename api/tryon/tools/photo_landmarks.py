"""Pose landmarks and facing of photos, for tryon.texture: photo_landmarks.py <pose_landmarker.task> <out.json> <photo>... (needs mediapipe)."""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from PIL import Image  # noqa: E402

from tryon import texture  # noqa: E402

model, out, *photos = sys.argv[1:]
res = {}
for p in photos:
    v = texture.pose_view(Image.open(p), model)
    res[Path(p).name] = None if v is None else {"landmarks": v.landmarks, "facing": v.facing}
Path(out).write_text(json.dumps(res, indent=1))
print(sum(r is not None for r in res.values()), "of", len(res), "photos have a person")
