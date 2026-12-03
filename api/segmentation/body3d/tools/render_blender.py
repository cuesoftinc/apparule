"""Render a body .glb front, side and back with Cycles and an HDRI studio. Runs under `bpy` (pip install bpy, Python 3.13).

    python render_blender.py BODY.glb OUT_PREFIX --hdri studio.hdr [--views front,side,back] [--samples 192] [--size 1000x1400]

Skin gets subsurface scattering in Blender (glTF has no such material); everything else is the file as exported.
"""

from __future__ import annotations

import argparse
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector


def setup_scene(hdri: str, samples: int, width: int, height: int, hdri_rotation_deg: float, exposure: float) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    cycles = scene.cycles
    cycles.samples = samples
    cycles.use_denoising = True
    cycles.max_bounces = 10
    cycles.transparent_max_bounces = 16
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for device in prefs.devices:
            device.use = device.type == "METAL"
        cycles.device = "GPU"
    except Exception:  # noqa: BLE001 - fall back to CPU
        cycles.device = "CPU"
    scene.render.resolution_x, scene.render.resolution_y = width, height
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.view_settings.exposure = exposure

    world = bpy.data.worlds.new("studio")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    env.image = bpy.data.images.load(hdri)
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Rotation"].default_value[2] = math.radians(hdri_rotation_deg)
    coord = nt.nodes.new("ShaderNodeTexCoord")
    nt.links.new(coord.outputs["Generated"], mapping.inputs["Vector"])
    nt.links.new(mapping.outputs["Vector"], env.inputs["Vector"])
    bg = nt.nodes.new("ShaderNodeBackground")
    nt.links.new(env.outputs["Color"], bg.inputs["Color"])
    out = nt.nodes.new("ShaderNodeOutputWorld")
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])


def tune_materials(skin_subsurface: float, skin_radius: tuple[float, float, float]) -> None:
    for mat in bpy.data.materials:
        if not mat.use_nodes:
            continue
        principled = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if principled is None:
            continue
        if mat.name == "skin":
            principled.inputs["Subsurface Weight"].default_value = skin_subsurface
            principled.inputs["Subsurface Radius"].default_value = skin_radius
            principled.inputs["Subsurface Scale"].default_value = 0.012
            principled.subsurface_method = "RANDOM_WALK_SKIN" if hasattr(principled, "subsurface_method") else principled.subsurface_method
        if mat.name in ("hair", "eyebrows", "eyelashes"):
            mat.blend_method = "HASHED" if hasattr(mat, "blend_method") else None


def add_ground(floor_y: float = 0.0) -> None:
    bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, floor_y))
    plane = bpy.context.active_object
    plane.name = "shadow_floor"
    plane.is_shadow_catcher = True


def frame(view: str, body_height: float, distance_factor: float = 2.7) -> None:
    scene = bpy.context.scene
    cam = bpy.data.objects.get("camera")
    if cam is None:
        data = bpy.data.cameras.new("camera")
        data.lens = 85
        data.sensor_fit = "VERTICAL"
        data.sensor_height = 36
        cam = bpy.data.objects.new("camera", data)
        scene.collection.objects.link(cam)
        scene.camera = cam
    d = body_height * distance_factor
    target = Vector((0, 0, body_height * 0.5))
    angle = {"front": 0.0, "side": 90.0, "back": 180.0, "three_quarter": 35.0}[view]
    # glTF front (+Z) becomes Blender -Y; the camera starts there and orbits about Z.
    a = math.radians(angle)
    cam.location = Vector((d * math.sin(a), -d * math.cos(a), body_height * 0.5 + body_height * 0.03))
    direction = target - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
    parser = argparse.ArgumentParser()
    parser.add_argument("glb")
    parser.add_argument("out_prefix")
    parser.add_argument("--hdri", required=True)
    parser.add_argument("--views", default="front,side,back")
    parser.add_argument("--samples", type=int, default=192)
    parser.add_argument("--size", default="1000x1400")
    parser.add_argument("--hdri-rotation", type=float, default=0.0)
    parser.add_argument("--exposure", type=float, default=0.0)
    parser.add_argument("--subsurface", type=float, default=0.35)
    parser.add_argument("--zoom", type=float, default=1.0, help="1 frames the whole body; larger crops in")
    parser.add_argument("--focus-height", type=float, default=0.5, help="fraction of the body height the camera looks at")
    args = parser.parse_args(argv)
    width, height = (int(x) for x in args.size.split("x"))

    setup_scene(args.hdri, args.samples, width, height, args.hdri_rotation, args.exposure)
    bpy.ops.import_scene.gltf(filepath=args.glb)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    zs = [(o.matrix_world @ Vector(c)).z for o in meshes for c in o.bound_box]
    body_height = max(zs) - min(zs)
    tune_materials(args.subsurface, (1.0, 0.32, 0.18))
    add_ground(min(zs))
    for view in args.views.split(","):
        frame(view, body_height, 2.7 / args.zoom)
        cam = bpy.context.scene.camera
        target = Vector((0, 0, body_height * args.focus_height))
        cam.location.z = body_height * args.focus_height + body_height * 0.03
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        bpy.context.scene.render.filepath = str(Path(f"{args.out_prefix}_{view}.png").resolve())
        bpy.ops.render.render(write_still=True)
        print("rendered", bpy.context.scene.render.filepath, flush=True)


if __name__ == "__main__":
    main()
