"""Texture the packed seed garments from their post photos.

texture_seed.py <work dir> <photos dir> <landmarks.json> <seed out dir>
<work dir>/out/<key>.cloth.npz is the drape; <photos dir>/post-<key>.jpg the post photo; landmarks.json from photo_landmarks.py.
Writes <seed out dir>/<key>.glb with the photo projected on the garment (front and back), replacing the flat colour.
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from tryon import gc_body, post3d, texture  # noqa: E402

PHENOTYPE = {
    "female": dict(gender=1.0, age=0.5, muscle=0.5, weight=0.5, height=0.5, proportions=0.5),
    "male": dict(gender=0.0, age=0.5, muscle=0.5, weight=0.5, height=0.5, proportions=0.5),
}

work, photos, lm_json, seed = (Path(a) for a in sys.argv[1:5])
marks = json.loads(lm_json.read_text())
designs = Path(__file__).resolve().parent.parent / "seed" / "designs"
bodies = {w: gc_body.landmarks(p) for w, p in PHENOTYPE.items()}
seed.mkdir(parents=True, exist_ok=True)
done, skipped = [], []
for f in sorted(designs.glob("*.json")):
    d = json.loads(f.read_text())
    cloth, photo = work / "out" / f"{f.stem}.cloth.npz", photos / f"post-{f.stem}.jpg"
    if not cloth.exists() or not photo.exists():
        continue
    z = np.load(cloth)
    m = marks.get(photo.name)
    lm = {k: tuple(v) for k, v in m["landmarks"].items()} if m else {}
    views = [texture.View(Image.open(photo).convert("RGB"), lm, d.get("photo_view") or texture.facing_of(lm))] if m else []
    res = texture.texture_mesh(z["v"].astype(float), z["f"], bodies[d["wearer"]], views)
    if res is None:
        skipped.append(f.stem)
        continue
    v2, f2, uv, jpeg = res
    post3d.write_glb(
        seed / f"{f.stem}.glb", v2, f2, z["ref"].astype(float), z["bf"], d["colour"], {"summary": d["summary"], "textured": True}, d.get("fabric", "plain-cotton"), (uv, jpeg)
    )
    done.append(f.stem)
print(len(done), "textured:", ", ".join(done), "| not aligned:", ", ".join(skipped) or "none")
