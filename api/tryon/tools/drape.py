"""Settle a person's garments under gravity with Blender's cloth physics and write the draped vertex positions.

    bpy python drape.py PREFIX [--frames 90] [--out PREFIX_drape.npz]

PREFIX names PREFIX_body.glb (the person) and PREFIX_clothes.glb (tools/photoreal.py). Each garment part is assembled by the
draft from its pattern panels, joined along the seams, and starts a few millimetres off the skin. It is simulated as a coarser
copy (the high-resolution cloth follows it through a Surface Deform), pinned where the garment is worn (waist band, shoulder
yoke, sleeve root), with the body, the floor and the garments beneath it as colliders and self-collision on. Trousers settle
first, then the kaftan over them. The output holds each part's settled vertices, in the order of the glb's meshes.
Runs under `bpy` (Python 3.13).
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

import bmesh
import bpy
import numpy as np

# kg per m2 of fabric, then Blender's stiffnesses; self-collision is off because it tangles the pinned seams and sleeve tubes into ridges.
FABRICS = {
    "dress": dict(density=0.22, tension=40.0, compression=40.0, shear=30.0, bending=2.5, damping=10.0),
    "kaftan": dict(density=0.30, tension=40.0, compression=40.0, shear=30.0, bending=4.0, damping=10.0),
    "trousers": dict(density=0.34, tension=45.0, compression=45.0, shear=35.0, bending=4.0, damping=10.0),
}
PROXY_FACES = 5500  # triangles of a simulated part
SHOULDER_HOLD = 0.12  # m round the sleeve roots that stays as drafted, so the armhole stays closed
MARGIN = 0.0025  # m; cloth collision distance and body thickness leave the 4 mm the draft keeps off the skin


def objects_of(names_before: set[str]) -> list[bpy.types.Object]:
    return [o for o in bpy.data.objects if o.name not in names_before and o.type == "MESH"]


def kind_of(obj: bpy.types.Object) -> str:
    return obj.name.split("_")[0].split(".")[0]


def sleeve_root(co: np.ndarray, centre_x: float) -> np.ndarray:
    """Centre of the end of a sleeve tube that sits at the shoulder."""
    reach = np.abs(co[:, 0] - centre_x)
    return co[reach < reach.min() + 0.01].mean(0)


def pin_mask(name: str, co: np.ndarray, centre_x: float, roots: list[np.ndarray]) -> np.ndarray:
    """Vertices held where the garment is worn: the dress's top edge row, the kaftan's yoke and shoulders, a sleeve's root, a trouser leg's waist."""
    top = co[:, 2].max()
    if name.startswith("dress"):
        return co[:, 2] > top - 0.008
    near = np.zeros(len(co), bool)
    for r in roots:
        near |= np.linalg.norm(co - r, axis=1) < SHOULDER_HOLD
    if "sleeve" in name:
        return near
    if name.startswith("kaftan"):
        return (co[:, 2] > top - 0.05) | near
    return co[:, 2] > top - 0.03


def make_proxy(obj: bpy.types.Object) -> bpy.types.Object:
    """A welded, decimated copy of `obj` to simulate."""
    proxy = obj.copy()
    proxy.data = obj.data.copy()
    proxy.name = obj.name + "_sim"
    bpy.context.scene.collection.objects.link(proxy)
    bm = bmesh.new()
    bm.from_mesh(proxy.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(proxy.data)
    bm.free()
    ratio = min(1.0, PROXY_FACES / max(len(proxy.data.polygons), 1))
    dec = proxy.modifiers.new("decimate", "DECIMATE")
    dec.ratio = ratio
    dec.use_collapse_triangulate = True
    with bpy.context.temp_override(object=proxy, active_object=proxy, selected_objects=[proxy]):
        bpy.ops.object.modifier_apply(modifier=dec.name)
    proxy.data.materials.clear()
    return proxy


def add_cloth(proxy: bpy.types.Object, kind: str, name: str, centre_x: float, roots: list[np.ndarray], frames: int, tune: dict) -> bpy.types.Modifier:
    f = {**FABRICS[kind], **tune.get(kind, {}), **tune.get("all", {})}
    co = np.array([tuple(v.co) for v in proxy.data.vertices])
    pins = pin_mask(name, co, centre_x, roots)
    group = proxy.vertex_groups.new(name="pin")
    group.add([int(i) for i in np.where(pins)[0]], 1.0, "REPLACE")
    area = sum(p.area for p in proxy.data.polygons)
    mod = proxy.modifiers.new("cloth", "CLOTH")
    s = mod.settings
    s.quality = 8
    s.mass = max(f["density"] * area / max(len(co), 1), 1e-5)
    s.air_damping = 1.0
    s.tension_stiffness, s.compression_stiffness, s.shear_stiffness, s.bending_stiffness = f["tension"], f["compression"], f["shear"], f["bending"]
    s.tension_damping = s.compression_damping = s.shear_damping = f["damping"]
    s.bending_damping = 0.5
    s.vertex_group_mass = "pin"
    s.pin_stiffness = 1.0
    c = mod.collision_settings
    c.use_collision = True
    c.distance_min = MARGIN
    c.collision_quality = 4
    c.use_self_collision = bool(f.get("self", False))
    c.self_distance_min = 0.004
    c.self_friction = 8.0
    c.impulse_clamp = 0.0
    mod.point_cache.frame_start, mod.point_cache.frame_end = 1, frames
    return mod


def add_collider(obj: bpy.types.Object, friction: float = 12.0) -> None:
    obj.modifiers.new("collision", "COLLISION")
    obj.collision.thickness_outer = 0.001
    obj.collision.damping = 0.5
    obj.collision.cloth_friction = friction


def current_positions(obj: bpy.types.Object) -> np.ndarray:
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    mesh = ev.to_mesh()
    arr = np.array([tuple(v.co) for v in mesh.vertices])
    ev.to_mesh_clear()
    return arr


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
    ap = argparse.ArgumentParser()
    ap.add_argument("prefix")
    ap.add_argument("--frames", type=int, default=90)
    ap.add_argument("--out", default=None)
    ap.add_argument("--save-blend", default=None)
    ap.add_argument("--tune", default="{}", help='JSON overrides of FABRICS, e.g. {"kaftan": {"bending": 10}} or {"all": {"self": false}}')
    args = ap.parse_args(argv)
    prefix = Path(args.prefix)
    tune = json.loads(args.tune)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = 1, args.frames
    scene.gravity = (0.0, 0.0, -9.81)
    bpy.ops.import_scene.gltf(filepath=str(prefix.with_name(prefix.name + "_body.glb")))
    for o in list(bpy.data.objects):
        if o.name != "body" and o.type == "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    body = bpy.data.objects["body"]
    verts = np.array([tuple(v.co) for v in body.data.vertices])
    floor_z = float(verts[:, 2].min())
    centre_x = float(verts[:, 0].mean())
    add_collider(body)
    bpy.ops.mesh.primitive_plane_add(size=6.0, location=(0.0, 0.0, floor_z))
    floor = bpy.context.object
    floor.name = "floor"
    add_collider(floor, 6.0)

    before = {o.name for o in bpy.data.objects}
    bpy.ops.import_scene.gltf(filepath=str(prefix.with_name(prefix.name + "_clothes.glb")))
    parts = sorted(objects_of(before), key=lambda o: o.name)
    out: dict[str, np.ndarray] = {}
    stages = [[o for o in parts if kind_of(o) == "trousers"], [o for o in parts if kind_of(o) == "kaftan"], [o for o in parts if kind_of(o) == "dress"]]
    for stage in stages:
        if not stage:
            continue
        t0 = time.time()
        proxies = []
        made = [(obj, make_proxy(obj)) for obj in stage]
        roots = [sleeve_root(np.array([tuple(v.co) for v in p.data.vertices]), centre_x) for o, p in made if "sleeve" in o.name]
        for obj, proxy in made:
            sd = obj.modifiers.new("follow", "SURFACE_DEFORM")
            sd.target = proxy
            with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
                bpy.ops.object.surfacedeform_bind(modifier=sd.name)
            proxies.append((obj, proxy, add_cloth(proxy, kind_of(obj), obj.name, centre_x, roots, args.frames, tune)))
        scene.frame_set(1)
        for frame in range(2, args.frames + 1):
            scene.frame_set(frame)
        for obj, proxy, mod in proxies:
            final = current_positions(proxy)
            out[obj.name] = current_positions(obj)
            proxy.modifiers.remove(mod)
            proxy.data.vertices.foreach_set("co", final.ravel())
            add_collider(proxy, 8.0)
            proxy.hide_render = True
            for o in (obj,):
                o.hide_set(True)
            moved = np.abs(final).max()
            print(f"{obj.name}: {len(proxy.data.polygons)} sim faces, {len(obj.data.vertices)} vertices, extent {moved:.2f} m", flush=True)
        scene.frame_set(1)
        print(f"stage {[o.name for o in stage]} {time.time() - t0:.0f}s", flush=True)
    np.savez_compressed(args.out or str(prefix.with_name(prefix.name + "_drape.npz")), **out)
    if args.save_blend:
        bpy.ops.wm.save_as_mainfile(filepath=args.save_blend)


if __name__ == "__main__":
    main()
