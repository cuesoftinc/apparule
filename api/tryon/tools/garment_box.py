# ruff: noqa: E402
"""GarmentCode pattern and box mesh from a design json for an Anny body (GarmentCode frame, cm).
usage: garment_box.py <name> <body> <design.json> [--res CM]   (env GARMENTCODE_DIR, TRYON_G3D_ROOT)
design.json: {"settings": {"meta.upper": ...}, "floor_param": "pencil-skirt.length" | null, "hem_gap": cm,
"length_param": "shirt.length", "hem_extra": cm, "cuff_extra": cm, "hem_girth": cm, "cuff_girth": cm}
`hem_extra` and `cuff_extra` lengthen a hem (a free one through `length_param`, a floor-length one past the floor) and the sleeves by what a drape of this pattern
showed them to rise (tools/drape_open.py `free_ends`); a negative `cuff_extra` shortens the sleeves.
Needs bodies/anny_<body>.{obj,yaml} and root/system.json under TRYON_G3D_ROOT; writes patterns/ and box/ there.
Box meshes finer than 1.0 cm are the reliable ones; 2.0 fails on garments with short seams."""

import argparse
import json
import os
import shutil
import sys
from pathlib import Path

import yaml

SRC = Path(os.environ.get("GARMENTCODE_DIR", Path.home() / "work/apparule-ml/garment-ai/src/GarmentCode"))
sys.path.insert(0, str(SRC))
import pygarment.data_config as data_config
from assets.bodies.body_params import BodyParameters
from assets.garment_programs.meta_garment import MetaGarment
from pygarment.meshgen.boxmeshgen import BoxMesh
from pygarment.meshgen.sim_config import PathCofig

ROOT = Path(os.environ.get("TRYON_G3D_ROOT", Path.home() / "work/tryon-g3d"))
ap = argparse.ArgumentParser()
ap.add_argument("name")
ap.add_argument("body")
ap.add_argument("design")
ap.add_argument("--res", type=float, default=1.0)
a = ap.parse_args()
D = json.load(open(a.design))
os.chdir(ROOT / "root")
body = BodyParameters(str(ROOT / "bodies" / f"anny_{a.body}.yaml"))
design = yaml.safe_load(open(SRC / "assets/design_params/default.yaml"))["design"]


def put(path, v):
    n = design
    ks = path.split(".")
    for k in ks[:-1]:
        n = n[k]
    n[ks[-1]]["v"] = v


SLEEVE_ANGLE = 50  # the arm's angle below the shoulder line that a sleeve to the wrist is drafted for: the drape bodies stand with their arms about 50 degrees
# down; GarmentCode's default of 10 drafts for an arm held out, and the spare cloth over the top of the arm crumpled from shoulder to cuff. A short sleeve keeps
# the default: drafted at 50 one slipped off a man's arm and hung under it
for k, v in D["settings"].items():
    put(k, v)
if design["sleeve"]["length"]["v"] >= 1.0 and "sleeve.sleeve_angle" not in D["settings"]:
    put("sleeve.sleeve_angle", SLEEVE_ANGLE)
fp = D.get("floor_param")
gap = D.get("hem_gap", 8.0)
ext_param, ext_cm = D.get("length_param"), float(D.get("hem_extra") or 0.0)
cuff_cm = float(D.get("cuff_extra") or 0.0)
hem_girth = float(D.get("hem_girth") or 0.0)
cuff_girth = float(D.get("cuff_girth") or 0.0)
FLOOR = body["height"] - body["head_l"]
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import numpy as np  # noqa: E402

from tryon.hem import MAX_PASSES, corrected_floor, lift_lower, panel_of_each_vertex  # noqa: E402

# GarmentCode's ranges stop short of what a floor-length hem is drafted to (the drape lifts it 5 to 10 cm, so it starts that far below the floor): trousers end
# 7 cm off the floor, a long skirt's 144 cm at 0.95 reaches only the floor and a shirt-cut kaftan's 129 cm at 3.5 ends 16 cm above it. The patterns draft longer as well.
PAST_RANGE = {"pants.length": 1.2, "skirt.length": 1.3, "pencil-skirt.length": 1.3, "shirt.length": 5.0}


def setting_range(path):
    n = design
    for k in path.split("."):
        n = n[k]
    low, high = n["range"][:2]
    return [low, max(high, PAST_RANGE.get(path, high))]


def fit_length(target, fp):
    """The setting `fp` whose garment is `target` cm long, found by bisection."""
    low, high = setting_range(fp)
    lo, hi = max(D.get("floor_lo", 0.2), low), min(D.get("floor_hi", high), high)  # a fixed 3.6 stopped a shirt-cut kaftan 16 cm above the floor

    def total(v):
        put(fp, v)
        try:
            return MetaGarment(a.name, body, design).length()
        except BaseException:
            return 1e9

    if abs(total(lo) - total(hi)) < 1e-6:
        sys.exit(f"floor param {fp} does not move this garment's hem; name the length setting of the skirt, trousers or top it uses")
    for _ in range(26):
        mid = (lo + hi) / 2
        if total(mid) > target:
            hi = mid
        else:
            lo = mid
    put(fp, lo)
    print("floor param", fp, round(lo, 4))


def lowest_y(obj_path):
    ys = [float(line.split()[2]) for line in open(obj_path) if line.startswith("v ")]
    return min(ys)


def lift_lower_garment(obj_path):
    """Moves the lower garment's vertices in the box mesh up so its waist ring starts at the body's waist level (see tryon.hem.lift_lower)."""
    folder, name = Path(obj_path).parent, Path(obj_path).name.removesuffix("_boxmesh.obj")
    labels = yaml.safe_load((folder / f"{name}_vertex_labels.yaml").read_text()) or {}
    ring = [int(i) for i in labels.get("lower_interface") or []]
    if not ring:
        return 0.0
    lines = open(obj_path).read().split("\n")
    verts = np.array([[float(t) for t in ln.split()[1:4]] for ln in lines if ln.startswith("v ")])
    segments = [ln.split(",")[0].strip() for ln in (folder / f"{name}_sim_segmentation.txt").read_text().splitlines()]
    moved, lift = lift_lower(verts, panel_of_each_vertex(verts, segments, ring), ring, body["_waist_level"])
    if lift:
        it = iter(moved)
        lines = ["v {:.6f} {:.6f} {:.6f}".format(*next(it)) if ln.startswith("v ") else ln for ln in lines]
        open(obj_path, "w").write("\n".join(lines))
    print("lower garment raised to the waist by", round(lift, 2))
    return lift


def label_lapels(obj_path):
    """Names a notched collar's parts in the box mesh's vertex labels for the drape, which turns them: `lapel` (the front panels, folded back over the chest)
    and `collar_fall` (the back panel, folded down over the neckline unless it stands)."""
    collar = design["collar"]["component"]
    if collar["style"]["v"] != "SimpleLapel":
        return
    folder, name = Path(obj_path).parent, Path(obj_path).name.removesuffix("_boxmesh.obj")
    segments = [ln.split(",")[0].strip() for ln in (folder / f"{name}_sim_segmentation.txt").read_text().splitlines()]
    path = folder / f"{name}_vertex_labels.yaml"
    labels = yaml.safe_load(path.read_text()) or {}
    labels["lapel"] = [i for i, seg in enumerate(segments) if seg.endswith("collar_front")]
    if not collar["lapel_standing"]["v"]:
        labels["collar_fall"] = [i for i, seg in enumerate(segments) if seg.endswith("collar_back")]
    path.write_text(yaml.safe_dump(labels))
    print("lapel vertices", len(labels["lapel"]), "collar fall vertices", len(labels.get("collar_fall", [])))


def widen_hem():
    """A shirt's hem is `shirt.flare` times its bust width: widened to the girth it must go over, never narrowed."""
    if hem_girth and design["meta"]["upper"]["v"] == "Shirt":
        low, high = setting_range("shirt.flare")
        base = design["shirt"]["width"]["v"] * body["bust"]
        put("shirt.flare", min(high, max(low, design["shirt"]["flare"]["v"], hem_girth / base)))
        print("shirt flare", round(design["shirt"]["flare"]["v"], 4))


MAX_CUFF_OVER_WRIST = 1.6
WRIST_CUFF = 1.2  # a cuff that ends at the wrist closes round it this loosely, narrower than the hand: at 1.6 times the wrist one sleeve of a symmetric shirt
# slid over the hand and ended 4 cm past the wrist while the other caught on the forearm 4 cm short; at 1.2 both stopped within a centimetre of it


def cuff_circumference():
    """The cuff band's circumference in the pattern: twice its longest side, cm; 0 when the pattern has no cuff."""
    pat = MetaGarment(a.name, body, design).assembly()
    sizes = []
    for name, panel in pat.pattern["panels"].items():
        if "cuff" in name:
            v = np.array(panel["vertices"])
            sizes.append(float((v.max(0) - v.min(0)).max()))
    return 2.0 * max(sizes) if sizes else 0.0


def widen_cuffs():
    """The sleeve end widened (`sleeve.end_width`) until the cuff closes round the arm where it sits, never narrowed; a sleeve to the wrist no wider than `WRIST_CUFF`."""
    if not cuff_girth or design["sleeve"]["sleeveless"]["v"] or not design["sleeve"]["cuff"]["type"]["v"]:
        return
    at_wrist = design["sleeve"]["length"]["v"] >= 1.0
    target = min(cuff_girth, (WRIST_CUFF if at_wrist else MAX_CUFF_OVER_WRIST) * body["wrist"])  # a slice that caught the hand or a hip is not the arm
    low, high = design["sleeve"]["end_width"]["v"], setting_range("sleeve.end_width")[1]
    if cuff_circumference() >= target:
        return
    for _ in range(14):
        mid = (low + high) / 2
        put("sleeve.end_width", mid)
        if cuff_circumference() >= target:
            high = mid
        else:
            low = mid
    put("sleeve.end_width", high)
    print("sleeve end width", round(high, 4))


def lengthen_sleeves():
    """The sleeves drafted longer (shorter when negative) by what the drape showed their cuffs to rise."""
    if cuff_cm and not design["sleeve"]["sleeveless"]["v"]:
        low, high = setting_range("sleeve.length")
        put("sleeve.length", min(high, max(low, design["sleeve"]["length"]["v"] + cuff_cm / body["arm_length"])))
        print("sleeve length", round(design["sleeve"]["length"]["v"], 4))


def draft(target):
    if fp:
        fit_length(target, fp)
    elif ext_param and ext_cm:
        fit_length(MetaGarment(a.name, body, design).length() + ext_cm, ext_param)
    g = MetaGarment(a.name, body, design)
    pat = g.assembly()
    print("length", round(g.length(), 1), "floor", round(FLOOR, 1), "self-intersecting", g.is_self_intersecting())
    out = ROOT / "patterns"
    out.mkdir(exist_ok=True)
    el = out / a.name
    if el.exists():
        shutil.rmtree(el)
    folder = Path(pat.serialize(out, tag="", to_subfolder=True, with_3d=False, with_text=False, view_ids=False, with_printable=False))
    if folder != el:
        folder.rename(el)
    body.save(el)
    yaml.safe_dump({"design": design}, open(el / f"{a.name}_design_params.yaml", "w"))
    props = data_config.Properties(str(SRC / "assets/Sim_props/default_sim_props.yaml"))
    props["render"]["config"]["uv_texture"]["fabric_grain_texture_path"] = str(SRC / "assets/img/fabric_texture.png")
    bx = ROOT / "box"
    bx.mkdir(exist_ok=True)
    paths = PathCofig(in_element_path=el, out_path=str(bx) + "/", in_name=a.name, out_name=a.name, body_name=f"anny_{a.body}", smpl_body=False, add_timestamp=False)
    box = BoxMesh(paths.in_g_spec, a.res)
    box.load()
    box.serialize(paths, store_panels=False, uv_config=props["render"]["config"]["uv_texture"])
    lift_lower_garment(paths.g_box_mesh)
    label_lapels(paths.g_box_mesh)
    return g, paths.g_box_mesh


widen_hem()
widen_cuffs()
lengthen_sleeves()
box_gap = gap - ext_cm if fp else gap  # a floor-length hem the drape showed to hang short is drafted as much further down; the drape squeezes it off the floor
target = FLOOR - box_gap - (0.0 if design["meta"]["upper"]["v"] else body["waist_line"])  # a bottom alone starts at the waist, not the neck
for _ in range(MAX_PASSES if fp else 1):
    g, mesh_path = draft(target)
    if not fp:
        break
    low = lowest_y(mesh_path)
    print("hem lowest", round(low, 2), "wanted", box_gap)
    wanted = corrected_floor(target + box_gap, box_gap, low)
    if wanted is None:
        break
    target = wanted - box_gap
if fp and low > box_gap + 10.0:
    print("WARNING: the hem stops more than 10 cm short of the floor; the setting is at the end of its range")
print("box", mesh_path)
