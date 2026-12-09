"""Render a .glb of a body in clothes with Blender's Cycles (run with the `bpy` module).

python render_review.py --glb dress.glb --hdri studio.hdr --out out_dir --views front,side,back
"""

import argparse
import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Vector


def clear() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def setup_cycles(samples: int, w: int, h: int) -> None:
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    try:
        prefs.compute_device_type = "METAL" if os.environ.get("TRYON_GPU", "1") == "1" else "NONE"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        sc.cycles.device = "GPU"
    except Exception:
        sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.cycles.denoiser = "OPENIMAGEDENOISE"
    sc.cycles.max_bounces = 8
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.resolution_percentage = 100
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "None"
    sc.view_settings.exposure = -0.9


def world(hdri: str, rot_deg: float = 0.0) -> None:
    w = bpy.data.worlds.new("w")
    bpy.context.scene.world = w
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    env.image = bpy.data.images.load(hdri)
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Rotation"].default_value[2] = math.radians(rot_deg)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    nt.links.new(tc.outputs["Generated"], mp.inputs["Vector"])
    nt.links.new(mp.outputs["Vector"], env.inputs["Vector"])
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = 1.1
    nt.links.new(env.outputs["Color"], bg.inputs["Color"])
    flat = nt.nodes.new("ShaderNodeBackground")
    flat.inputs["Color"].default_value = (0.86, 0.86, 0.88, 1.0)
    flat.inputs["Strength"].default_value = 0.9
    cam = nt.nodes.new("ShaderNodeLightPath")
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(cam.outputs["Is Camera Ray"], mix.inputs["Fac"])
    nt.links.new(bg.outputs["Background"], mix.inputs[1])
    nt.links.new(flat.outputs["Background"], mix.inputs[2])
    nt.links.new(mix.outputs["Shader"], out.inputs["Surface"])


def skin_material(base: tuple) -> bpy.types.Material:
    m = bpy.data.materials.new("skin_sss")
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*base[:3], 1.0)
    bsdf.inputs["Roughness"].default_value = 0.48
    bsdf.inputs["Subsurface Weight"].default_value = 0.35
    bsdf.inputs["Subsurface Radius"].default_value = (1.0, 0.35, 0.2)
    bsdf.inputs["Subsurface Scale"].default_value = 0.012
    bsdf.inputs["Specular IOR Level"].default_value = 0.5
    bsdf.inputs["Sheen Weight"].default_value = 0.0
    return m


def import_glb(path: str):
    bpy.ops.import_scene.gltf(filepath=path)
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def tune(objs, skin_rgb) -> tuple[float, float]:
    zmin, zmax = 1e9, -1e9
    for o in objs:
        for v in o.bound_box:
            w = o.matrix_world @ Vector(v)
            zmin, zmax = min(zmin, w.z), max(zmax, w.z)
        if o.name == "body":
            o.data.materials.clear()
            o.data.materials.append(skin_material(skin_rgb))
            for p in o.data.polygons:
                p.use_smooth = True
        else:
            for p in o.data.polygons:
                p.use_smooth = True
            for slot in o.material_slots:
                m = slot.material
                if m and m.use_nodes:
                    b = m.node_tree.nodes.get("Principled BSDF")
                    if b is not None:
                        b.inputs["Sheen Weight"].default_value = 0.3
                        b.inputs["Sheen Roughness"].default_value = 0.45
                        b.inputs["Sheen Tint"].default_value = (0.85, 0.85, 0.9, 1.0)
                    m.use_backface_culling = False
    return zmin, zmax


def floor(zmin: float) -> None:
    bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, zmin - 0.002))
    f = bpy.context.object
    f.is_shadow_catcher = True


def lights(cz: float) -> None:
    def area(loc, energy, size, name):
        d = bpy.data.lights.new(name, "AREA")
        d.energy, d.size = energy, size
        o = bpy.data.objects.new(name, d)
        bpy.context.scene.collection.objects.link(o)
        o.location = loc
        direction = Vector((0, 0, cz)) - Vector(loc)
        o.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()

    area((-2.2, -2.8, cz + 0.8), 260, 2.2, "key")
    area((2.6, -1.5, cz + 0.2), 90, 2.5, "fill")
    area((0.0, 3.0, cz + 1.2), 160, 2.0, "rim")


def camera(view: str, cz: float, height: float, dist: float):
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    bpy.context.scene.collection.objects.link(cam)
    cam.data.lens, cam.data.sensor_fit, cam.data.sensor_height = 85.0, "VERTICAL", 36.0
    pos = {"front": (0, -dist, cz), "back": (0, dist, cz), "side": (dist, 0, cz), "right": (-dist, 0, cz)}[view]
    cam.location = pos
    cam.rotation_euler = (Vector((0, 0, cz)) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.camera = cam
    return cam


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--glb", required=True)
    ap.add_argument("--hdri", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--prefix", default="render")
    ap.add_argument("--views", default="front,side,back")
    ap.add_argument("--samples", type=int, default=96)
    ap.add_argument("--width", type=int, default=900)
    ap.add_argument("--height", type=int, default=1300)
    ap.add_argument("--skin", default="0.42,0.27,0.19")
    ap.add_argument("--hdri-rot", type=float, default=0.0)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:])
    skin = tuple(float(x) for x in a.skin.split(","))
    clear()
    setup_cycles(a.samples, a.width, a.height)
    world(a.hdri, a.hdri_rot)
    objs = import_glb(a.glb)
    zmin, zmax = tune(objs, skin)
    floor(zmin)
    cz, h = (zmin + zmax) / 2, zmax - zmin
    lights(cz)
    fov_v = 2 * math.atan(36.0 / 2 / 85.0)
    dist = (h * 1.12) / (2 * math.tan(fov_v / 2))
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    for view in a.views.split(","):
        camera(view, cz, h, dist)
        bpy.context.scene.render.filepath = str(out / f"{a.prefix}_{view}.png")
        bpy.ops.render.render(write_still=True)
        print("rendered", view, flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
