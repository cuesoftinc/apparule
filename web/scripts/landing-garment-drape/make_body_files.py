"""Step 2, in the tryon venv, run from the work dir: anny_chosen.obj (m) and anny_chosen.yaml (cm) in g3d/bodies for the chosen body,
tailor measures scaled from the f_avg reference by mesh girth ratios. Needs chosen_geom.npz and armmask.npy (tryon.gc_body.arm_mask()).
Then: step 3 garment_box.py (api/tryon/tools) with design mermaid.json, step 4 drape_warp.py on the GPU host, step 5 bake_garment.py."""

import sys
from pathlib import Path

import numpy as np
import trimesh
import yaml

API = str(Path(__file__).resolve().parents[3] / "api" / "tryon")
sys.path.insert(0, API)
from tryon import post3d

mask = np.load("armmask.npy")
ref = trimesh.load(f"{API}/assets/g3d/bodies/anny_f_avg.obj", process=False)
z = np.load("chosen_geom.npz")
v, f = z["v"], z["f"]
assert np.array_equal(f, np.asarray(ref.faces)), "topology differs"
rm = post3d.body_measures(np.asarray(ref.vertices) * 100, mask)
cm = post3d.body_measures(v * 100, mask)
r = {k: cm[k] / rm[k] for k in rm}
print("ratios", r)
y = yaml.safe_load(open(f"{API}/assets/g3d/bodies/anny_f_avg.yaml"))["body"]
H, B, W, P = r["height"], r["bust"], r["waist"], r["hips"]
scale = dict(
    height=H,
    head_l=H,
    arm_length=H,
    armscye_depth=H,
    bust_line=H,
    vert_bust_line=H,
    waist_line=H,
    waist_over_bust_line=H,
    hips_line=H,
    crotch_hip_diff=H,
    bum_points=P,
    bust_points=B,
    neck_w=H,
    shoulder_w=H,
    wrist=P,
    leg_circ=P,
    bust=B,
    underbust=B,
    back_width=B,
    waist=W,
    waist_back_width=W,
    hips=P,
    hip_back_width=P,
)
out = {k: (round(val * scale[k], 3) if k in scale else val) for k, val in y.items()}
out["height"] = round(float(cm["height"]), 3)
print({k: (y[k], out[k]) for k in y})
yaml.safe_dump({"body": out}, open("g3d/bodies/anny_chosen.yaml", "w"), sort_keys=True)
with open("g3d/bodies/anny_chosen.obj", "w") as fh:
    fh.write("# chosen body, rest pose, metres, y up, +z front\n")
    for p in v:
        fh.write("v %.8f %.8f %.8f\n" % tuple(p))
    for t in f + 1:
        fh.write("f %d %d %d\n" % tuple(t))
