# ruff: noqa: E402,E401,E702
"""GPU drape of the gown with GarmentCode's Warp sim, keeping every frame's vertices.

usage: drape_warp.py <box dir> <name> <body root> <body name> <out.npz> [--steps N] [--set a.b.c=v ...] [--every K]
Writes frames (F, V, 3) float32 in cm, y up, the pattern box position first, the same shift the sim applies to the body,
plus faces and the body mesh the cloth rests on.
"""

import argparse
import json
import os
import sys
import time
from pathlib import Path
from unittest import mock

ROOT = Path(os.environ.get("GARMENT_DRAPE_DIR", Path.home() / "work" / "garment-drape"))
sys.path.insert(0, str(ROOT / "src" / "GarmentCode"))
sys.modules["pyrender"] = mock.MagicMock()  # headless box: rendering is done on the Mac

ap = argparse.ArgumentParser()
ap.add_argument("box")
ap.add_argument("name")
ap.add_argument("body_root")
ap.add_argument("body")
ap.add_argument("out")
ap.add_argument("--steps", type=int, default=None)
ap.add_argument("--set", nargs="*", default=[])
ap.add_argument("--every", type=int, default=1)
a = ap.parse_args()
a.box = str(Path(a.box).resolve())
a.out = str(Path(a.out).resolve())
a.body_root = str(Path(a.body_root).resolve())
os.chdir(a.body_root)

import numpy as np  # noqa: E402
import warp as wp  # noqa: E402
import yaml  # noqa: E402

wp.init()
import pygarment.data_config as data_config  # noqa: E402
import pygarment.meshgen.simulation as simmod  # noqa: E402
from pygarment.meshgen.sim_config import PathCofig  # noqa: E402

props = data_config.Properties(str(ROOT / "src/GarmentCode/assets/Sim_props/default_sim_props.yaml"))
if a.steps is not None:
    props["sim"]["config"]["max_sim_steps"] = a.steps
for kv in a.set:
    k, v = kv.split("=", 1)
    node = props
    keys = k.split(".")
    for kk in keys[:-1]:
        node = node[kk]
    node[keys[-1]] = yaml.safe_load(v)
props.set_section_stats("sim", fails={}, sim_time={}, spf={}, fin_frame={}, body_collisions={}, self_collisions={})
props.set_section_stats("render", render_time={})

box_dir = Path(a.box) / a.name
paths = PathCofig(in_element_path=box_dir, out_path=str(Path(a.box)) + "/", in_name=a.name, out_name=a.name, body_name=a.body, smpl_body=False, add_timestamp=False)
body_out = {}


def keep_body(paths_, v_body, f_body, cfg):
    body_out["v"] = np.asarray(v_body)
    body_out["f"] = np.asarray(f_body)


simmod.render_images = keep_body

frames = []
times = []


class Recording(simmod.Cloth):
    def run_frame(self):
        t = time.time()
        super().run_frame()
        wp.synchronize()
        times.append(time.time() - t)
        if self.frame % a.every == 0:
            frames.append(np.array(self.current_verts, dtype=np.float32))
        if len(times) % 25 == 0:
            print(f" [frame {len(times)} last {times[-1]:.2f}s elapsed {sum(times):.0f}s]", flush=True)


simmod.Cloth = Recording
t0 = time.time()
simmod.run_sim(a.name, props, paths, save_v_norms=False, store_usd=False, optimize_storage=False, verbose=False)
wall = time.time() - t0
cloth = simmod.Cloth  # noqa: F841
st = props["sim"]["stats"]
box_faces = None
import igl  # noqa: E402

_, box_faces = igl.read_triangle_mesh(str(paths.g_box_mesh))
np.savez_compressed(
    a.out,
    frames=np.stack(frames),
    faces=np.asarray(box_faces, dtype=np.int32),
    body_v=body_out["v"].astype(np.float32),
    body_f=body_out["f"].astype(np.int32),
    frame_s=np.asarray(times, dtype=np.float32),
)
res = dict(
    name=a.name,
    wall_s=round(wall, 1),
    frames=len(frames),
    sim_frames=len(times),
    median_frame_s=round(float(np.median(times)), 3),
    fails=st["fails"],
    body_collisions=st["body_collisions"].get(a.name),
    self_collisions=st["self_collisions"].get(a.name),
    device=str(wp.get_device()),
)
print("RESULT", json.dumps(res, default=str))
