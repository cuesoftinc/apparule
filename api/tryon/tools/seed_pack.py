"""Collect the finished seed garments: seed_pack.py <work dir> <seed out dir> <tryon store dir>.

<work dir>/out/<id>.glb and .cloth.npz come from the drape (see seed_garments.sh and drape_warp.py). The seed out dir gets
<post key>.glb and .json for `make seed-local` (SEED_GARMENTS_DIR); the store dir gets <post key>.cloth.npz and .design.json for the re-fit service.
"""

import json
import shutil
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from tryon import post3d  # noqa: E402

work, seed, store = (Path(a) for a in sys.argv[1:4])
designs = Path(__file__).resolve().parent.parent / "seed" / "designs"
seed.mkdir(parents=True, exist_ok=True)
store.mkdir(parents=True, exist_ok=True)
done = []
for f in sorted(designs.glob("*.json")):
    d = json.loads(f.read_text())
    glb, cloth = work / "out" / f"{f.stem}.glb", work / "out" / f"{f.stem}.cloth.npz"
    if not glb.exists() or not cloth.exists():
        continue
    z = np.load(cloth)
    post3d.write_glb(seed / f"{f.stem}.glb", z["v"].astype(float), z["f"], z["ref"].astype(float), z["bf"], d["colour"], {"summary": d["summary"]}, d.get("fabric", "plain-cotton"))
    (seed / f"{f.stem}.json").write_text(json.dumps({"wearer": d["wearer"], "colour": d["colour"]}))
    shutil.copy(cloth, store / f"{f.stem}.cloth.npz")
    (store / f"{f.stem}.design.json").write_text(json.dumps({"base_colour": d["colour"], "wearer": d["wearer"], "summary": d["summary"]}))
    done.append(f.stem)
print(len(done), "garments:", ", ".join(done))
if not done:
    raise SystemExit(3)
