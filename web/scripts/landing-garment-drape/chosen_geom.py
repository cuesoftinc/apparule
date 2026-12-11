"""Step 1, on a machine with anny: the chosen body (rest pose, 172 cm) from the body3d pipeline, written to <work>/chosen_geom.npz.
usage: chosen_geom.py <work dir holding src/body3d> 172"""

import sys
import numpy as np

sys.path.insert(0, sys.argv[1] + "/src")
from body3d.params import PRESETS
from body3d.body import build_geometry

g = build_geometry(PRESETS["chosen"], float(sys.argv[2]))
print("verts", g.vertices.shape, "faces", g.faces.shape, "height_cm", g.height_cm, "parts", np.bincount(g.part))
print("bbox", g.vertices.min(0), g.vertices.max(0))
np.savez(
    sys.argv[1] + "/chosen_geom.npz",
    v=g.vertices,
    f=g.faces,
    part=g.part,
    base=g.base_index,
    heads=np.array([g.bone_heads[k] for k in sorted(g.bone_heads)]),
    names=np.array(sorted(g.bone_heads)),
)
