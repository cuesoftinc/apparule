"""Anny bodies in GarmentCode's frame (y up, +z front, cm) with their tailor measures, as `assets/g3d/bodies` holds them: anny_<name>.obj and anny_<name>.yaml.

usage: make_gc_bodies.py --out DIR --garmentcode DIR [name ...]   (names of BODIES; default all)
f_avg and m_avg are the first reference mannequins; f1 and m1 carry the baseline characters' Anny phenotype (R154, R155; api/segmentation/body3d/params.py,
presets f1 and m1), so the cloth is cut and draped on the body those characters have. The tailor measures are read off the mesh the way GarmentCode's mean body
is measured. Needs requirements-anny.txt and requirements-garmentcode.txt (trimesh, PyYAML)."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

BODIES = {
    "f_avg": dict(gender=1.0, age=0.5, muscle=0.5, weight=0.5, height=0.5, proportions=0.5),
    "m_avg": dict(gender=0.0, age=0.5, muscle=0.5, weight=0.5, height=0.6, proportions=0.5),
    "f1": dict(gender=1.0, age=0.67, muscle=0.45, weight=0.55, height=0.62, proportions=0.55, cupsize=0.5, african=1.0, asian=0.0, caucasian=0.0),
    "m1": dict(gender=0.0, age=0.7, muscle=0.72, weight=0.42, height=0.82, proportions=0.5, cupsize=0.5, african=1.0, asian=0.0, caucasian=0.0),
}
STATURE_CM = {
    "f1": 172.0,
    "m1": 178.0,
}  # the heights the characters were fitted and baked at (sculpt run_char F1 172, M1 178); the height phenotype is solved to them, as body3d does
KEPT = ("arm_pose_angle", "hip_inclination", "shoulder_incl", "crotch_hip_diff")  # angles of the mean body, not scaled with height
SHOULDER_JOINT_TO_ACROMION = 1.1


def loops_at(mesh, y):
    import numpy as np

    section = mesh.section(plane_origin=[0, y, 0], plane_normal=[0, 1, 0])
    if section is None:
        return []
    out = []
    for d in section.discrete:
        d = np.asarray(d)
        out.append((float(np.linalg.norm(np.diff(d[:, [0, 2]], axis=0), axis=1).sum()), float(d[:, 0].min()), float(d[:, 0].max())))
    return out


def torso_perimeter(mesh, y, maxw=None):
    best = None
    for per, x0, x1 in loops_at(mesh, y):
        if x0 < 0 < x1 and (maxw is None or (x1 - x0) < maxw) and (best is None or per > best):
            best = per
    return best


def measures(mesh, heads: dict, base: dict) -> dict:
    """GarmentCode's body measures of an Anny mesh (cm) and of its bone heads, from the mean body `base` scaled to its height."""
    import numpy as np

    height = float(mesh.vertices[:, 1].max())

    def band(lo, hi, pick, maxw=None):
        found = [(torso_perimeter(mesh, y, maxw), y) for y in np.linspace(lo * height, hi * height, 60)]
        return pick([(p, y) for p, y in found if p])

    p_waist, z_waist = band(0.58, 0.70, min)
    for lo, hi in ((0.485, 0.50), (0.47, 0.52), (0.45, 0.54)):  # the widest loop above the crotch, the band widened for bodies whose legs split higher
        try:
            p_hip, z_hip = band(lo, hi, max)
            break
        except ValueError:
            continue
    else:
        raise ValueError("no hip loop found")
    p_bust, z_bust = band(0.70, 0.77, max, maxw=0.2 * height)
    p_under = torso_perimeter(mesh, z_bust - 0.075 * height)
    thigh = [per for per, x0, x1 in loops_at(mesh, 0.40 * height) if x1 < 2 or x0 > -2]
    shoulders = float(np.linalg.norm(heads["upperarm01.L"] - heads["upperarm01.R"]))
    arm = sum(float(np.linalg.norm(heads[a] - heads[b])) for a, b in (("upperarm01.L", "lowerarm01.L"), ("lowerarm01.L", "wrist.L")))
    scale = height / base["height"]
    m = {k: v * scale for k, v in base.items()}
    for k in KEPT:
        m[k] = base[k]
    neck_base = height - m["head_l"]
    m.update(height=height, waist=p_waist, hips=p_hip, bust=p_bust, underbust=p_under or base["underbust"] * (p_bust / base["bust"]))
    if thigh:
        m["leg_circ"] = max(thigh)
    m.update(shoulder_w=shoulders * SHOULDER_JOINT_TO_ACROMION, arm_length=arm, waist_line=neck_base - z_waist, hips_line=z_waist - z_hip, bust_line=neck_base - z_bust)
    return {k: round(float(v), 3) for k, v in m.items()}


def solve_stature(phenotype: dict, target_cm: float, tolerance_cm: float = 0.2) -> dict:
    """The phenotype with its height setting bisected so the body stands `target_cm` tall."""
    from tryon import gc_body

    lo, hi = 0.0, 1.0
    mid = phenotype["height"]
    for _ in range(30):
        mid = (lo + hi) / 2
        stature = float(gc_body.build({**phenotype, "height": mid})[0][:, 1].max())
        if abs(stature - target_cm) <= tolerance_cm:
            break
        lo, hi = (mid, hi) if stature < target_cm else (lo, mid)
    return {**phenotype, "height": mid}


def build(name: str, garmentcode: Path, out: Path) -> dict:
    import trimesh
    import yaml

    from tryon import gc_body

    phenotype = solve_stature(BODIES[name], STATURE_CM[name]) if name in STATURE_CM else BODIES[name]
    vertices, faces = gc_body.build(phenotype)
    heads = gc_body._heads(phenotype)
    mesh = trimesh.Trimesh(vertices=vertices, faces=faces, process=False)
    base = yaml.safe_load((garmentcode / "assets" / "bodies" / "mean_female.yaml").read_text())["body"]
    m = measures(mesh, heads, base)
    trimesh.Trimesh(vertices=vertices / 100.0, faces=faces, process=False).export(out / f"anny_{name}.obj")
    (out / f"anny_{name}.yaml").write_text(yaml.safe_dump({"body": m}))
    return m


def main(argv=None) -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("names", nargs="*", default=list(BODIES))
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--garmentcode", type=Path, required=True)
    a = ap.parse_args(argv)
    a.out.mkdir(parents=True, exist_ok=True)
    for name in a.names:
        m = build(name, a.garmentcode, a.out)
        print(name, {k: m[k] for k in ("height", "bust", "waist", "hips", "waist_line", "arm_length")}, flush=True)


if __name__ == "__main__":
    main()
