"""Seated audience from Microsoft Rocketbox avatars (MIT, microsoft/Microsoft-Rocketbox).

Each chosen avatar is imported once, posed seated by aiming its Biped bones, and baked
into a static mesh at a canonical place (pelvis at the origin, facing +X). The seats then
share those meshes as linked duplicates.
"""

import math
import os

import bpy
from mathutils import Euler, Matrix, Vector

AVATARS = [
    "Female_Adult_04",
    "Female_Adult_15",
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
    "Male_Adult_12",
    "Male_Adult_14",
    "Male_Adult_18",
    "Male_Adult_20",
]

# Bone directions in armature space: +X forward, +Y to her left, +Z up. Left side values;
# the right side mirrors Y. "forearm" and "arm" are aimed down the bone to its child.
POSES = {
    "upright": dict(lean=0.04, thigh=(1, 0.1, -0.1), calf=(0.1, 0, -1), arm=(0.05, 0.2, -1), forearm=(0.9, -0.25, -0.3), pitch=0),
    "back": dict(lean=-0.06, thigh=(1, 0.12, -0.08), calf=(0.14, 0, -1), arm=(-0.05, 0.2, -1), forearm=(0.85, -0.2, -0.45), pitch=-4),
    "clasped": dict(lean=0.08, thigh=(1, 0.08, -0.1), calf=(0.1, 0, -1), arm=(0.2, 0.12, -1), forearm=(0.75, -0.6, -0.35), pitch=4, tucked=True),
    "leaning": dict(lean=0.3, thigh=(1, 0.12, -0.1), calf=(0.12, 0, -1), arm=(0.4, 0.15, -0.9), forearm=(0.9, -0.3, -0.25), pitch=-8),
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
    if "body" in name:
        links.new(_show_clothes(nodes, links, tex.outputs["Color"]), bsdf.inputs["Base Color"])
    else:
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


def _show_clothes(nodes, links, color):
    """A show crowd dresses dark and neutral: every hue but skin, hair and red is muted and
    darkened (jeans go to dark denim, bright tops to muted ones), skin keeps its colour."""
    hsv = nodes.new("ShaderNodeSeparateColor")
    hsv.mode = "HSV"
    links.new(color, hsv.inputs["Color"])

    def node(kind, a, b=None, clamp=False):
        n = nodes.new("ShaderNodeMath")
        n.operation = kind
        n.use_clamp = clamp
        for slot, v in ((0, a), (1, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                n.inputs[slot].default_value = v
            else:
                links.new(v, n.inputs[slot])
        return n.outputs[0]

    # skin, hair and red sit in hue 0.93 to 0.13 (wrapping through 0)
    hue = hsv.outputs["Red"]
    warm = node("MAXIMUM", node("LESS_THAN", hue, 0.13), node("GREATER_THAN", hue, 0.93))
    coloured = node("SUBTRACT", 1.0, warm)
    # only colour that shows: greys are left as they are
    tinted = node("MULTIPLY", coloured, node("MULTIPLY", hsv.outputs["Green"], 4.0, clamp=True))
    sat = node("MULTIPLY", hsv.outputs["Green"], node("SUBTRACT", 1.0, node("MULTIPLY", tinted, 0.6)))
    val = node("MULTIPLY", hsv.outputs["Blue"], node("SUBTRACT", 1.0, node("MULTIPLY", tinted, 0.45)))
    out = nodes.new("ShaderNodeCombineColor")
    out.mode = "HSV"
    links.new(hue, out.inputs["Red"])
    links.new(sat, out.inputs["Green"])
    links.new(val, out.inputs["Blue"])
    return out.outputs["Color"]


# Head turns, in degrees to her left: towards the runway's camera end for one side of the
# runway, the other, and straight across it.
LOOKS = (34, -34, 0)


def bake(root, pose_names, count_per_avatar, rng, strict=True, log=print):
    """Returns a list of (mesh, pose name, look) with the pelvis at the origin facing +X."""
    baked = []
    mats = {}
    for avatar in AVATARS:
        fbx = os.path.join(root, avatar, "Export", f"{avatar}.fbx")
        if not os.path.exists(fbx):
            if strict:
                raise SystemExit(f"missing Rocketbox avatar {fbx}")
            log("skipped missing", avatar)
            continue
        before = set(bpy.data.objects)
        bpy.ops.import_scene.fbx(filepath=fbx)
        new = [o for o in bpy.data.objects if o not in before]
        arm = next(o for o in new if o.type == "ARMATURE")
        mesh_obj = next(o for o in new if o.type == "MESH")
        for slot, m in enumerate(list(mesh_obj.data.materials)):
            mesh_obj.data.materials[slot] = _material(m.name, root, avatar, mats)
        for pose_name, look in [(p, k) for p in rng.sample(pose_names, count_per_avatar) for k in LOOKS]:
            _pose(arm, POSES[pose_name], look + rng.uniform(-6, 6) if look else rng.uniform(-8, 8))
            dg = bpy.context.evaluated_depsgraph_get()
            ev = mesh_obj.evaluated_get(dg)
            mesh = bpy.data.meshes.new_from_object(ev, preserve_all_data_layers=True, depsgraph=dg)
            pelvis = arm.matrix_world @ arm.pose.bones["Bip01 Pelvis"].head
            fwd = (arm.matrix_world.to_3x3() @ Vector((1, 0, 0))).normalized()
            yaw = math.atan2(fwd.y, fwd.x)
            to_origin = Matrix.Rotation(-yaw, 4, "Z") @ Matrix.Translation(-pelvis)
            mesh.transform(to_origin @ mesh_obj.matrix_world)
            mesh.name = f"{avatar}_{pose_name}_{look}"
            baked.append((mesh, pose_name, look))
            log("baked", mesh.name, len(mesh.polygons))
            _reset(arm)
        for o in new:
            bpy.data.objects.remove(o, do_unlink=True)
    return baked


def _reset(arm):
    for pb in arm.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()


def _pose(arm, p, look=0.0):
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
        _aim(arm, f"Bip01 {side} Forearm", f"Bip01 {side} Hand", (f[0], f[1] * s, f[2]))
    if look:
        # the chest turns a little with the head, as a seated person looks along a row
        _turn(arm, "Bip01 Spine1", "Z", look * 0.25)
        _turn(arm, "Bip01 Neck", "Z", look * 0.3)
        _turn(arm, "Bip01 Head", "Z", look * 0.45)
    if p["pitch"]:
        _turn(arm, "Bip01 Neck", "Y", p["pitch"] * 0.5)
        _turn(arm, "Bip01 Head", "Y", p["pitch"] * 0.5)


def place(baked, seat_loc, seat_yaw, rng, collection, towards=0):
    """Puts one baked person on a seat: pelvis a hand above the seat plate, a little back.

    `towards` is the head turn (one of LOOKS) that faces the walker from this seat: most people
    watch her, some look across the runway, a few up it."""
    roll = rng.random()
    want = towards if roll < 0.6 else (0 if roll < 0.85 else -towards)
    pool = [b for b in baked if b[2] == want] or baked
    mesh = rng.choice(pool)[0]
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
