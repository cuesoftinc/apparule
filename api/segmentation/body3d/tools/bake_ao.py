"""Bake ambient occlusion of a body .glb into its UV layout with Cycles (the occlusion channel of the exported skin map).

    python bake_ao.py BODY.glb OUT.png [--size 2048] [--samples 96]

Runs under `bpy`. The body, its underwear and its eyes occlude each other; hair and rings are left out. The exporter reads the
PNG with `python -m body3d export --ao OUT.png`.
"""

from __future__ import annotations

import argparse
import sys

import bpy


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
    parser = argparse.ArgumentParser()
    parser.add_argument("glb")
    parser.add_argument("out")
    parser.add_argument("--size", type=int, default=2048)
    parser.add_argument("--samples", type=int, default=96)
    args = parser.parse_args(argv)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=args.glb)
    for obj in list(bpy.data.objects):
        if obj.name in ("hair", "eyebrows", "eyelashes") or obj.name.startswith("ring_") or obj.name == "measurement_rings":
            bpy.data.objects.remove(obj, do_unlink=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = args.samples
    scene.cycles.device = "CPU"
    scene.cycles.bake_type = "AO"
    world = bpy.data.worlds.new("ao")
    scene.world = world
    world.light_settings.distance = 0.25

    body = bpy.data.objects["body"]
    image = bpy.data.images.new("ao_bake", args.size, args.size, alpha=False, float_buffer=False)
    image.colorspace_settings.name = "Non-Color"
    mat = body.data.materials[0]
    nodes = mat.node_tree.nodes
    target = nodes.new("ShaderNodeTexImage")
    target.image = image
    for node in nodes:
        node.select = False
    target.select = True
    nodes.active = target
    for obj in bpy.data.objects:
        obj.select_set(False)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    print("materials", [(s.material.name, s.material.node_tree.nodes.active.name if s.material.node_tree.nodes.active else None) for s in body.material_slots], flush=True)
    bpy.ops.object.bake(type="AO", margin=8, margin_type="EXTEND", use_clear=True)
    image.filepath_raw = args.out
    image.file_format = "PNG"
    image.save()
    print("baked", args.out, flush=True)


if __name__ == "__main__":
    main()
