"""Photoreal Cycles renders of one person in their garments: the 3D body exporter's skin, strand hair and eyes under cloth.

    bpy python render_look.py PREFIX --hdri studio.hdr [--clothes CLOTHES.glb] [--views front,side,back] [--samples 192]

PREFIX names PREFIX_body.glb and PREFIX_hair.npz (tools/photoreal.py); `--clothes` defaults to PREFIX_clothes.glb and may
hold garments draped by drape.py. Runs under `bpy` (Python 3.13). The scene, skin, hair and eye materials are the 3D
body exporter's (api/segmentation/body3d/tools, or TRYON_BODY3D).
"""

from __future__ import annotations

import argparse
import math
import os
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

HERE = Path(__file__).resolve().parent
BODY3D = Path(os.environ.get("TRYON_BODY3D", HERE.parents[1] / "segmentation"))
sys.path[:0] = [str(BODY3D / "body3d" / "tools"), str(BODY3D)]

import pr_materials as pm  # noqa: E402
import pr_scene as ps  # noqa: E402
from body3d.params import SKIN_TONES  # noqa: E402

VIEWS = {"front": 0.0, "side": -90.0, "back": 180.0, "three_quarter": -35.0}


def luminance(rgb: tuple[int, int, int]) -> float:
    lin = [(c / 255.0) ** 2.2 for c in rgb]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def eye_fit(mesh: bpy.types.Object) -> list[tuple[Vector, float, float]]:
    co = np.array([tuple(v.co) for v in mesh.data.vertices])
    fits = []
    for sign in (1.0, -1.0):
        pts = co[co[:, 0] * sign > 0]
        radius = float((pts[:, 0].max() - pts[:, 0].min()) / 2)
        front = float(pts[:, 1].min())
        centre = Vector(((pts[:, 0].max() + pts[:, 0].min()) / 2, front + radius, (pts[:, 2].max() + pts[:, 2].min()) / 2))
        fits.append((centre, radius, front))
    return fits


def dress_fabric(mat: bpy.types.Material, thickness: float) -> None:
    """Cloth shading on the imported glTF material: soft sheen, weave normal kept, a hair of subsurface for thin cotton."""
    mat.use_backface_culling = False
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is None:
        return
    bsdf.inputs["Sheen Weight"].default_value = 0.3
    bsdf.inputs["Sheen Roughness"].default_value = 0.4
    bsdf.inputs["Specular IOR Level"].default_value = 0.35
    bsdf.inputs["Subsurface Weight"].default_value = 0.04
    bsdf.inputs["Subsurface Scale"].default_value = thickness


def finish_garment(obj: bpy.types.Object, thickness: float) -> None:
    import bmesh

    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-4)
    bm.to_mesh(obj.data)
    bm.free()
    for poly in obj.data.polygons:
        poly.use_smooth = True
    solid = obj.modifiers.new("thickness", "SOLIDIFY")
    solid.thickness = thickness
    solid.offset = -1.0
    solid.use_rim = True
    for slot in obj.material_slots:
        if slot.material is not None:
            dress_fabric(slot.material, thickness)


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
    ap = argparse.ArgumentParser()
    ap.add_argument("prefix")
    ap.add_argument("--hdri", required=True)
    ap.add_argument("--clothes", default=None)
    ap.add_argument("--out", default=None, help="output prefix, defaults to PREFIX")
    ap.add_argument("--drape", default=None, help="settled vertices from drape.py (PREFIX_drape.npz)")
    ap.add_argument("--views", default="front,side,back")
    ap.add_argument("--samples", type=int, default=192)
    ap.add_argument("--size", default="1000x1400")
    ap.add_argument("--hdri-rotation", type=float, default=200.0)
    ap.add_argument("--hdri-strength", type=float, default=0.55)
    ap.add_argument("--exposure", type=float, default=0.0)
    ap.add_argument("--thickness", type=float, default=0.0012)
    ap.add_argument("--zoom", default=None, help="x,y,z (metres, floor 0) of a close-up target; with --zoom-distance")
    ap.add_argument("--zoom-distance", type=float, default=1.0)
    ap.add_argument("--save-blend", default=None)
    args = ap.parse_args(argv)
    width, height = (int(x) for x in args.size.split("x"))
    prefix = Path(args.prefix)
    clothes = Path(args.clothes) if args.clothes else prefix.with_name(prefix.name + "_clothes.glb")
    out_prefix = args.out or args.prefix

    bpy.ops.wm.read_factory_settings(use_empty=True)
    ps.configure_render(args.samples, width, height, args.exposure)
    ps.add_world(args.hdri, args.hdri_rotation, args.hdri_strength)
    bpy.ops.import_scene.gltf(filepath=str(prefix.with_name(prefix.name + "_body.glb")))
    root = bpy.data.objects["apparule_body"]
    root.rotation_mode = "XYZ"
    raw = root.get("apparule")
    params = dict(raw["params"]) if raw is not None else {}
    tone = params.get("skin_tone", "medium")
    deep = float(np.clip(1.0 - luminance(SKIN_TONES.get(tone, SKIN_TONES["medium"])) / 0.45, 0.0, 1.0))

    body = bpy.data.objects["body"]
    verts = np.array([tuple(v.co) for v in body.data.vertices])
    floor_z, top_z = float(verts[:, 2].min()), float(verts[:, 2].max())
    body_h = top_z - floor_z
    pm.build_skin(bpy.data.materials["skin"], tone, deep)
    eye_obj = bpy.data.objects.get("eyes")
    if eye_obj is not None:
        fits = eye_fit(eye_obj)
        bpy.data.objects.remove(eye_obj, do_unlink=True)
        eye_r = 0.0136
        ball_mat, cornea_mat = pm.build_eye_materials(params.get("eye_colour", "brown"), deep, eye_r)
        for label, (centre, _radius, front) in zip(("L", "R"), fits, strict=True):
            pm.make_eye(f"eye_{label}", Vector((centre.x, front + eye_r, centre.z)), eye_r, ball_mat, cornea_mat, parent=root)

    card_hair = bpy.data.objects.get("hair")
    hair_npz = prefix.with_name(prefix.name + "_hair.npz")
    if hair_npz.exists():
        if card_hair is not None:
            bpy.data.objects.remove(card_hair, do_unlink=True)
        data = np.load(hair_npz)
        mat = pm.build_hair_material("hair_strands", params.get("hair_colour", "black"))
        pm.make_curves("hair_curves", pm.gltf_to_blender(data["points"].astype(np.float32)), data["radius"], mat, parent=root)
        if "fuzz_points" in data:
            pm.make_vellus("vellus", data, pm.build_vellus_materials(tone, params.get("hair_colour", "black")), parent=root)

    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(clothes))
    garments = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    draped = np.load(args.drape) if args.drape else None
    for obj in garments:
        if draped is not None:
            obj.data.vertices.foreach_set("co", draped[obj.name].ravel())
            obj.data.update()
        obj.parent = root
        finish_garment(obj, args.thickness)
    for obj in bpy.data.objects:
        if obj not in before and obj.type == "EMPTY" and obj.parent is None:
            obj.parent = root

    ps.add_backdrop(floor_z, back_y=1.5)
    cam = ps.add_camera(85.0)
    ps.add_studio_lights(Vector((0, 0, body_h * 0.5)))
    scene = bpy.context.scene
    for view in args.views.split(","):
        scene.render.resolution_x, scene.render.resolution_y = width, height
        root.rotation_euler = (0, 0, math.radians(VIEWS[view]))
        if args.zoom:
            x, y, z = (float(v) for v in args.zoom.split(","))
            target = Vector((x, y, floor_z + z))
            ps.aim_camera(cam, target, args.zoom_distance, 4.0, focus=target)
        else:
            target = Vector((0, 0, floor_z + body_h * 0.5))
            ps.aim_camera(cam, target, body_h * 2.62, 5.6, focus=Vector((0, 0, floor_z + body_h * 0.62)))
        scene.render.filepath = str(Path(f"{out_prefix}_{view}.png").resolve())
        bpy.ops.render.render(write_still=True)
        ps.finish_image(scene.render.filepath, grain=0.010)
        print("rendered", scene.render.filepath, flush=True)
    if args.save_blend:
        bpy.ops.wm.save_as_mainfile(filepath=args.save_blend)


if __name__ == "__main__":
    main()
