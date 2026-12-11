"""Copy the landing body glb with its cloth material renamed to `garment`, the
name the Try On live retint looks for (TEST_MODE mock). Usage: make_garment_glb.py"""
from pathlib import Path

import pygltflib

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "public/landing/models/chosen.glb"
DST = ROOT / "public/dev-assets/chosen-garment.glb"

glb = pygltflib.GLTF2().load(str(SRC))
cloth = [m for m in glb.materials if m.name == "cloth"]
assert len(cloth) == 1, f"expected one cloth material, found {len(cloth)}"
cloth[0].name = "garment"
glb.save(str(DST))
print(f"wrote {DST.relative_to(ROOT)}")
