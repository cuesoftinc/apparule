"""Photoreal Cycles renders of a body .glb: strand hair, layered skin, refractive eyes, cloth, studio light.

    python render_blender.py BODY.glb OUT_PREFIX --hdri studio.hdr [--hair BODY_hair.npz] [--views front,side,back,face,face_side,face_back]
        [--samples 192] [--size 1000x1400] [--preview]

Runs under `bpy` (pip install bpy, Python 3.13). The .glb carries the body, brows, lashes and clothes; the hair
strands come from the exporter's .npz (`python -m body3d export --hair-npz`).
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys
from pathlib import Path

import bpy
import numpy as np
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parents[1]))

import pr_materials as pm  # noqa: E402
import pr_scene as ps  # noqa: E402

from body3d.params import SKIN_TONES  # noqa: E402

NECK_YAW = {"neck": 0.0, "neck_three_quarter": math.radians(-40), "neck_side": math.radians(-90)}
BACKDROPS = {"light": (0.42, 0.405, 0.39), "dark": (0.012, 0.012, 0.016), "white": (0.80, 0.79, 0.77)}


def luminance(rgb: tuple[int, int, int]) -> float:
    lin = [(c / 255.0) ** 2.2 for c in rgb]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def read_params(root: bpy.types.Object) -> dict:
    raw = root.get("apparule")
    params = dict(raw["params"]) if raw is not None else {}
    return params


def eye_fit(mesh: bpy.types.Object) -> list[tuple[Vector, float, float]]:
    """(centre, proxy radius, front pole y) of each eye. The proxy is a front cap only, so the sphere centre sits one radius behind its front."""
    co = np.array([tuple(v.co) for v in mesh.data.vertices])
    fits = []
    for sign in (1.0, -1.0):
        pts = co[co[:, 0] * sign > 0]
        radius = float((pts[:, 0].max() - pts[:, 0].min()) / 2)
        front = float(pts[:, 1].min())
        centre = Vector(((pts[:, 0].max() + pts[:, 0].min()) / 2, front + radius, (pts[:, 2].max() + pts[:, 2].min()) / 2))
        fits.append((centre, radius, front))
    return fits


def ring_anchors(scene: bpy.types.Scene, cam: bpy.types.Object) -> dict[str, list[float]]:
    """Where each measurement ring meets the body's outline in the frame: its right-most visible point, as (u, v) in 0..1 from the top left.

    A leader line starts here, so it ends on the ring rather than at a drawn-in guess.
    """
    graph = bpy.context.evaluated_depsgraph_get()
    origin = cam.matrix_world.translation
    anchors: dict[str, list[float]] = {}
    for obj in bpy.data.objects:
        if not obj.name.startswith("ring_"):
            continue
        best: tuple[float, float] | None = None
        for vertex in obj.data.vertices:
            point = obj.matrix_world @ vertex.co
            direction = point - origin
            distance = direction.length
            hit, location, _normal, _index, hit_obj, _matrix = scene.ray_cast(graph, origin, direction / distance, distance=distance + 0.01)
            if hit and not hit_obj.name.startswith("ring_") and (location - point).length > 0.012:
                continue
            view = world_to_camera_view(scene, cam, point)
            if best is None or view.x > best[0]:
                best = (float(view.x), float(1.0 - view.y))
        if best is not None:
            anchors[obj.name.split(".")[0].removeprefix("ring_")] = [round(best[0], 4), round(best[1], 4)]
    return anchors


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
    parser = argparse.ArgumentParser()
    parser.add_argument("glb")
    parser.add_argument("out_prefix")
    parser.add_argument("--hdri", required=True)
    parser.add_argument("--hair", default=None, help="strand .npz from `body3d export --hair-npz`")
    parser.add_argument("--views", default="front,side,back")
    parser.add_argument("--samples", type=int, default=192)
    parser.add_argument("--size", default="1000x1400")
    parser.add_argument("--face-size", default="1000x1000")
    parser.add_argument("--hdri-rotation", type=float, default=200.0)
    parser.add_argument("--hdri-strength", type=float, default=0.9)
    parser.add_argument("--exposure", type=float, default=0.0)
    parser.add_argument("--backdrop", choices=sorted(BACKDROPS), default="light", help="paper colour: light (studio grey), dark (the Dark theme ground), white")
    parser.add_argument("--elevate", type=float, default=0.0, help="metres the camera sits above the body's middle, so rings read as bands wrapping the body")
    parser.add_argument("--camera-x", type=float, default=0.0, help="metres the camera is moved sideways, as `capture_guide.py` works it out")
    parser.add_argument("--camera-z", type=float, default=None, help="metres above the floor the camera looks at (default: the body's middle)")
    parser.add_argument("--distance", type=float, default=None, help="metres from the camera to the body (default: 2.62 body heights)")
    parser.add_argument("--mask-only", action="store_true", help="write only <prefix>_<view>_mask.png: the body's alpha on a transparent ground, for tracing")
    parser.add_argument("--preview", action="store_true", help="fewer samples, no denoise detail")
    parser.add_argument("--keep-card-hair", action="store_true")
    parser.add_argument("--no-vellus", action="store_true")
    parser.add_argument("--neutral", action="store_true", help="a flat white world, no studio lights, standard colour: for measuring skin colour against a photo")
    parser.add_argument("--save-blend", default=None)
    args = parser.parse_args(argv)
    width, height = (int(x) for x in args.size.split("x"))
    fw, fh = (int(x) for x in args.face_size.split("x"))

    bpy.ops.wm.read_factory_settings(use_empty=True)
    ps.configure_render(args.samples, width, height, args.exposure)
    ps.add_world(args.hdri, args.hdri_rotation, args.hdri_strength)
    if args.neutral:
        ps.make_world_neutral()
    bpy.ops.import_scene.gltf(filepath=args.glb)
    root = bpy.data.objects["apparule_body"]
    # RINGS_KEEP=bust,waist keeps only those measurement rings (the rest of
    # the export's rings are removed before the render).
    keep = os.environ.get("RINGS_KEEP")
    if keep:
        wanted = {f"ring_{k}" for k in keep.split(",")}
        for obj in list(bpy.data.objects):
            if obj.name.startswith("ring_") and obj.name.split(".")[0] not in wanted:
                bpy.data.objects.remove(obj, do_unlink=True)
    root.rotation_mode = "XYZ"  # the glTF importer leaves the empty on quaternions, which would ignore rotation_euler
    params = read_params(root)
    tone = params.get("skin_tone", "medium")
    deep = float(np.clip(1.0 - luminance(SKIN_TONES.get(tone, SKIN_TONES["medium"])) / 0.45, 0.0, 1.0))

    body = bpy.data.objects["body"]
    verts = np.array([tuple(v.co) for v in body.data.vertices])
    floor_z, top_z = float(verts[:, 2].min()), float(verts[:, 2].max())
    body_h = top_z - floor_z

    # materials
    head_mat = bpy.data.materials.get("skin_head")
    pm.build_skin(
        bpy.data.materials["skin"], tone, deep, gloss=0.5 if head_mat is not None else 1.0, ior=1.1 if head_mat is not None else 1.4, sheen=0.0 if head_mat is not None else 1.0
    )
    if head_mat is not None:
        pm.build_skin(head_mat, tone, deep, prefix="skin_head_", gloss=0.5, ior=1.1, sheen=0.0, soft_sss=True)
    # eyes: replace the proxy mesh with a modelled eye
    eye_obj = bpy.data.objects.get("eyes")
    if eye_obj is not None:
        fits = eye_fit(eye_obj)
        bpy.data.objects.remove(eye_obj, do_unlink=True)
        eye_r = 0.0136
        ball_mat, cornea_mat = pm.build_eye_materials(params.get("eye_colour", "brown"), deep, eye_r)
        for label, (centre, _radius, front) in zip(("L", "R"), fits, strict=True):
            pm.make_eye(f"eye_{label}", Vector((centre.x, front + eye_r, centre.z)), eye_r, ball_mat, cornea_mat, parent=root)

    # hair
    card_hair = bpy.data.objects.get("hair")
    if os.environ.get("HIDE_HAIR") and card_hair is not None:
        card_hair.hide_render = True
    if args.hair and card_hair is not None and not args.keep_card_hair:
        bpy.data.objects.remove(card_hair, do_unlink=True)
    if args.hair:
        data = np.load(args.hair)
        if "points" in data:
            pts = pm.gltf_to_blender(data["points"].astype(np.float32))
            mat = pm.build_hair_material("hair_strands", params.get("hair_colour", "black"))
            pm.make_curves("hair_curves", pts, data["radius"], mat, parent=root)
        if "fuzz_points" in data and not args.no_vellus:
            pm.make_vellus("vellus", data, pm.build_vellus_materials(tone, params.get("hair_colour", "black")), parent=root)

    for mat in list(bpy.data.materials):
        if mat.name.startswith("cloth"):
            pm.build_cloth(mat)
    for name in ("tee", "shorts"):
        garment = bpy.data.objects.get(name)
        if garment is not None:
            import bmesh

            bm = bmesh.new()
            bm.from_mesh(garment.data)
            bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
            bm.to_mesh(garment.data)
            bm.free()
            for poly in garment.data.polygons:
                poly.use_smooth = True
            thick = garment.modifiers.new("thickness", "SOLIDIFY")
            thick.thickness = 0.0011
            thick.offset = -1.0
            thick.use_rim = True

    # studio
    # BACKDROP_Y moves the paper wall back (the wide 2400x1280 frames).
    ps.add_backdrop(floor_z, back_y=float(os.environ.get("BACKDROP_Y", "1.5")), colour=BACKDROPS[args.backdrop])
    cam = ps.add_camera(85.0)
    lights = ps.add_studio_lights(Vector((0, 0, body_h * 0.5)))
    portrait_lights = ps.add_studio_lights(Vector((0, 0, floor_z + body_h * 0.93)), portrait=True)
    for light in portrait_lights:
        light.hide_render = True
    # The studio lights light the body but never show in the frame.
    for obj in bpy.data.objects:
        if obj.type == "LIGHT":
            obj.visible_camera = False

    eyes = [o for o in bpy.data.objects if o.name.startswith("eye_") and o.name.endswith("_ball")]
    eye_mid = Vector((0, 0, 0))
    if eyes:
        eye_mid = sum((o.location for o in eyes), Vector()) / len(eyes)
    else:
        eye_mid = Vector((0, -0.11, floor_z + body_h * 0.935))

    for view in args.views.split(","):
        scene = bpy.context.scene
        portrait = view.startswith(("face", "neck"))
        for light in lights:
            light.hide_render = portrait or args.neutral
        for light in portrait_lights:
            light.hide_render = not portrait or args.neutral
        if portrait:
            scene.render.resolution_x, scene.render.resolution_y = fw, fh
            root.rotation_euler = (
                0,
                0,
                {
                    "face": 0.0,
                    "face_eyes": 0.0,
                    "face_three_quarter": math.radians(-30),
                    "face_side": math.radians(-90),
                    "face_back": math.pi,
                    "neck": 0.0,
                    "neck_three_quarter": math.radians(-40),
                    "neck_side": math.radians(-90),
                    "neck_back": math.pi,
                }[view],
            )
            target = Vector((0, 0, eye_mid.z - (0.0 if view == "face_eyes" else 0.05 if view.startswith("face") else 0.15)))
            ps.aim_camera(cam, target, 0.34 if view == "face_eyes" else 0.86, 5.6 if view == "face_eyes" else 8.0, focus=Vector((0, eye_mid.y, eye_mid.z)))
        else:
            scene.render.resolution_x, scene.render.resolution_y = width, height
            root.rotation_euler = (0, 0, {"front": 0.0, "side": math.radians(-90), "back": math.pi, "three_quarter": math.radians(-35)}[view])
            target = Vector((args.camera_x, 0, floor_z + body_h * 0.5 if args.camera_z is None else args.camera_z))
            ps.aim_camera(cam, target, args.distance or body_h * 2.62, 5.6, focus=Vector((0, 0, floor_z + body_h * 0.62)), height_offset=args.elevate)
        if args.mask_only:
            bpy.data.objects["backdrop"].hide_render = True
            scene.render.film_transparent = True
            scene.cycles.samples = 4
            scene.cycles.use_denoising = False
            scene.render.filepath = str(Path(f"{args.out_prefix}_{view}_mask.png").resolve())
            scene.render.image_settings.color_mode = "RGBA"
            bpy.ops.render.render(write_still=True)
            continue
        scene.render.filepath = str(Path(f"{args.out_prefix}_{view}.png").resolve())
        bpy.ops.render.render(write_still=True)
        ps.finish_image(scene.render.filepath, grain=0.012 if portrait else 0.010)
        print("rendered", scene.render.filepath, flush=True)
        if any(o.name.startswith("ring_") for o in bpy.data.objects) and not portrait:
            Path(f"{args.out_prefix}_{view}.json").write_text(json.dumps({"view": view, "size": [width, height], "anchors": ring_anchors(scene, cam)}, indent=1))
    if args.save_blend:
        bpy.ops.wm.save_as_mainfile(filepath=args.save_blend)


if __name__ == "__main__":
    main()
