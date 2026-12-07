"""Seated audience from Microsoft Rocketbox avatars (MIT, microsoft/Microsoft-Rocketbox).

Each chosen avatar is imported once, posed seated by aiming its Biped bones, and baked
into a static mesh at a canonical place (pelvis at the origin, facing +X). The seats then
share those meshes as linked duplicates.
"""

import math
import os
import random

import bpy
from mathutils import Euler, Matrix, Vector

AVATARS = [
    "Female_Adult_04",
    "Female_Adult_07",
    "Female_Adult_09",
    "Female_Adult_11",
    "Female_Adult_12",
    "Female_Adult_13",
    "Male_Adult_02",
    "Male_Adult_03",
    "Male_Adult_04",
    "Male_Adult_07",
    "Male_Adult_09",
    "Male_Adult_14",
    "Male_Adult_18",
    "Male_Adult_20",
]

# Bone directions in armature space: +X forward, +Y to her left, +Z up. Left side values;
# the right side mirrors Y. "forearm" and "arm" are aimed down the bone to its child.
POSES = {
    "upright": dict(lean=0.04, thigh=(1, 0.1, -0.1), calf=(0.1, 0, -1), arm=(0.05, 0.2, -1), forearm=(0.9, -0.25, -0.3), pitch=0),
    "phone": dict(lean=0.16, thigh=(1, 0.1, -0.1), calf=(0.1, 0, -1), arm=(0.05, 0.2, -1), forearm=(0.9, -0.25, -0.3), pitch=24, phone=True),
    "crossed": dict(lean=0.05, thigh=(1, 0.08, -0.1), calf=(0.1, 0, -1), arm=(0.15, 0.15, -1), forearm=(0.55, -0.8, 0.1), pitch=4, tucked=True),
    "leaning": dict(lean=0.3, thigh=(1, 0.12, -0.1), calf=(0.12, 0, -1), arm=(0.4, 0.15, -0.9), forearm=(0.9, -0.3, -0.25), pitch=-6),
}


def _aim(arm, bone, child, target):
    pb, c = arm.pose.bones[bone], arm.pose.bones[child]
    cur = (c.head - pb.head).normalized()
    rot = cur.rotation_difference(Vector(target).normalized()).to_matrix().to_4x4()
    pivot = Matrix.Translation(pb.head.copy())
    pb.matrix = pivot @ rot @ pivot.inverted() @ pb.matrix
    bpy.context.view_layer.update()


def _turn(arm, bone, axis, degrees):
    pb = arm.pose.bones[bone]
    rot = Matrix.Rotation(math.radians(degrees), 4, axis)
    pivot = Matrix.Translation(pb.head.copy())
    pb.matrix = pivot @ rot @ pivot.inverted() @ pb.matrix
    bpy.context.view_layer.update()


def _material(name, root, avatar, cache):
    """Body, head and opacity (hair, lashes) materials from the avatar's colour maps."""
    if name in cache:
        return cache[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes["Principled BSDF"]
    path = os.path.join(root, avatar, "Textures", f"{name}_color.png")
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(path)
    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.55 if "head" in name else 0.75
    if "opacity" in name:
        links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
        bsdf.inputs["Roughness"].default_value = 0.5
    if "head" in name or "body" in name:
        bsdf.inputs["Subsurface Weight"].default_value = 0.08
        bsdf.inputs["Subsurface Radius"].default_value = (0.9, 0.35, 0.2)
        bsdf.inputs["Subsurface Scale"].default_value = 0.01
    cache[name] = mat
    return mat


def bake(root, collection, pose_names, count_per_avatar, rng, log=print):
    """Returns a list of (mesh, pose name) with the pelvis at the origin facing +X."""
    baked = []
    mats = {}
    for avatar in AVATARS:
        before = set(bpy.data.objects)
        bpy.ops.import_scene.fbx(filepath=os.path.join(root, avatar, "Export", f"{avatar}.fbx"))
        new = [o for o in bpy.data.objects if o not in before]
        arm = next(o for o in new if o.type == "ARMATURE")
        mesh_obj = next(o for o in new if o.type == "MESH")
        for slot, m in enumerate(list(mesh_obj.data.materials)):
            mesh_obj.data.materials[slot] = _material(m.name, root, avatar, mats)
        for pose_name in rng.sample(pose_names, count_per_avatar):
            _pose(arm, POSES[pose_name])
            dg = bpy.context.evaluated_depsgraph_get()
            ev = mesh_obj.evaluated_get(dg)
            mesh = bpy.data.meshes.new_from_object(ev, preserve_all_data_layers=True, depsgraph=dg)
            pelvis = arm.matrix_world @ arm.pose.bones["Bip01 Pelvis"].head
            fwd = (arm.matrix_world.to_3x3() @ Vector((1, 0, 0))).normalized()
            yaw = math.atan2(fwd.y, fwd.x)
            to_origin = Matrix.Rotation(-yaw, 4, "Z") @ Matrix.Translation(-pelvis)
            mesh.transform(to_origin @ mesh_obj.matrix_world)
            if POSES[pose_name].get("phone"):
                _add_phone(mesh, to_origin @ (arm.matrix_world @ arm.pose.bones["Bip01 R Hand"].head), mats)
            mesh.name = f"{avatar}_{pose_name}"
            baked.append((mesh, pose_name))
            log("baked", mesh.name, len(mesh.polygons))
            _reset(arm)
        for o in new:
            bpy.data.objects.remove(o, do_unlink=True)
    return baked


def _add_phone(mesh, hand, mats):
    """A dark phone slab in the raised hand, its face turned towards her."""
    import bmesh

    if "phone" not in mats:
        m = bpy.data.materials.new("phone")
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (0.01, 0.01, 0.012, 1)
        b.inputs["Roughness"].default_value = 0.18
        mats["phone"] = m
    mesh.materials.append(mats["phone"])
    bm = bmesh.new()
    bm.from_mesh(mesh)
    r = bmesh.ops.create_cube(bm, size=1.0)
    place = Matrix.Translation(hand + Vector((0.05, 0, 0.05))) @ Matrix.Rotation(math.radians(-37), 4, "Y")
    bmesh.ops.scale(bm, verts=r["verts"], vec=(0.07, 0.15, 0.009))
    bmesh.ops.transform(bm, matrix=place, verts=r["verts"])
    for f in {f for v in r["verts"] for f in v.link_faces}:
        f.material_index = len(mesh.materials) - 1
    bm.to_mesh(mesh)
    bm.free()


def _reset(arm):
    for pb in arm.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()


def _pose(arm, p):
    _reset(arm)
    _aim(arm, "Bip01 Spine", "Bip01 Spine1", (p["lean"], 0, 1))
    for side, s in (("L", 1), ("R", -1)):
        _aim(arm, f"Bip01 {side} Thigh", f"Bip01 {side} Calf", (p["thigh"][0], p["thigh"][1] * s, p["thigh"][2]))
        calf = p["calf"]
        if p.get("tucked") and side == "R":
            calf = (-0.45, 0, -1)
        _aim(arm, f"Bip01 {side} Calf", f"Bip01 {side} Foot", (calf[0], calf[1] * s, calf[2]))
        a = p["arm"]
        _aim(arm, f"Bip01 {side} UpperArm", f"Bip01 {side} Forearm", (a[0], a[1] * s, a[2]))
        f = p["forearm"]
        if p.get("phone") and side == "R":
            f = (0.45, 0.1, 0.9)
        _aim(arm, f"Bip01 {side} Forearm", f"Bip01 {side} Hand", (f[0], f[1] * s, f[2]))
    if p["pitch"]:
        _turn(arm, "Bip01 Neck", "Y", p["pitch"] * 0.5)
        _turn(arm, "Bip01 Head", "Y", p["pitch"] * 0.5)


def place(baked_by_name, seat_loc, seat_yaw, rng, collection):
    """Puts one baked person on a seat: pelvis a hand above the seat plate, a little back."""
    mesh, _ = rng.choice(baked_by_name)
    obj = bpy.data.objects.new("person", mesh)
    local = Vector((-0.06, 0, 0.54))
    rz = Matrix.Rotation(seat_yaw, 3, "Z")
    obj.location = Vector(seat_loc) + rz @ local
    # head turn variation comes from the seat's own yaw jitter
    obj.rotation_euler = Euler((0, 0, seat_yaw), "XYZ")
    s = rng.uniform(0.95, 1.05)
    obj.scale = (s, s, s)
    collection.objects.link(obj)
    return obj
