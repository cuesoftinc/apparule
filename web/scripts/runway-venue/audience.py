"""Seated audience from Microsoft Rocketbox avatars (MIT, microsoft/Microsoft-Rocketbox).

Each seat gets an avatar, a pose and a head turn towards where the model is on the runway.
An avatar is imported once; each (avatar, pose, head turn) the seats ask for is posed by aiming
its Biped bones (two-bone reach for a hand that holds a phone or a chin), its fingers curled
about the knuckle line, and baked into a static mesh at a canonical place (pelvis at the
origin, facing +X). Seats asking for the same bake share it as linked duplicates. Skin takes
the avatar's colour, normal and specular maps with a little subsurface; clothes are muted to
the dark neutrals a show crowd wears. Some people hold a phone up to film her, some wear
sunglasses.
"""

import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

AVATARS = [
    "Female_Adult_02",
    "Female_Adult_03",
    "Female_Adult_04",
    "Female_Adult_05",
    "Female_Adult_06",
    "Female_Adult_07",
    "Female_Adult_09",
    "Female_Adult_11",
    "Female_Adult_12",
    "Female_Adult_13",
    "Female_Adult_15",
    "Female_Party_01",
    "Female_Party_02",
    "Business_Female_02",
    "Business_Female_03",
    "Business_Female_04",
    "Male_Adult_02",
    "Male_Adult_03",
    "Male_Adult_04",
    "Male_Adult_06",
    "Male_Adult_07",
    "Male_Adult_09",
    "Male_Adult_12",
    "Male_Adult_14",
    "Male_Adult_18",
    "Male_Adult_20",
    "Business_Male_01",
    "Business_Male_02",
    "Business_Male_04",
    "Business_Male_06",
]

# Bone directions in armature space: +X forward, +Y to the person's left, +Z up. Values are
# for the left side; the right side mirrors Y unless a pose gives its own (`thighR` and so on).
# `curl` is the finger bend at each knuckle in degrees; `reach` sends a hand to a phone held up
# in front of the face or to the chin.
POSES = {
    "lap": dict(lean=0.05, thigh=(1, 0.1, -0.1), calf=(0.1, 0, -1), arm=(0.12, 0.18, -1), forearm=(0.85, -0.35, -0.35), curl=42),
    "clasped": dict(lean=0.08, thigh=(1, 0.08, -0.1), calf=(0.1, 0, -1), arm=(0.22, 0.1, -1), forearm=(0.72, -0.66, -0.3), curl=68, calfR=(-0.42, 0, -1)),
    "crossed": dict(
        lean=0.03,
        thigh=(1, 0.1, -0.12),
        calf=(0.12, 0, -1),
        thighR=(1, 0.02, 0.16),
        calfR=(0.2, 0.32, -1),
        arm=(0.2, 0.16, -1),
        forearm=(0.85, -0.45, -0.1),
        curl=50,
    ),
    "back": dict(lean=-0.08, thigh=(1, 0.14, -0.06), calf=(0.18, 0.02, -1), arm=(-0.06, 0.24, -1), forearm=(0.8, -0.15, -0.5), curl=35),
    "forward": dict(lean=0.26, thigh=(1, 0.12, -0.1), calf=(0.1, 0, -1), arm=(0.45, 0.12, -0.9), forearm=(0.62, -0.72, 0.08), curl=62),
    "folded": dict(lean=-0.02, thigh=(1, 0.1, -0.1), calf=(0.12, 0, -1), arm=(0.14, 0.22, -1), forearm=(0.3, -0.95, 0.14), curl=55, armR=(0.16, -0.2, -1), forearmR=(0.32, 0.94, 0.26)),
    "phone": dict(lean=0.06, thigh=(1, 0.1, -0.1), calf=(0.1, 0, -1), arm=(0.12, 0.18, -1), forearm=(0.85, -0.35, -0.35), curl=40, reach="phone", curlR=58),
    "chin": dict(
        lean=0.18,
        thigh=(1, 0.1, -0.12),
        calf=(0.12, 0, -1),
        thighR=(1, 0.02, 0.16),
        calfR=(0.2, 0.32, -1),
        arm=(0.25, 0.16, -1),
        forearm=(0.8, -0.5, -0.1),
        curl=48,
        reach="chin",
        curlR=70,
    ),
}
# How often each pose is seated: most people sit still with their hands in the lap, crossed
# legs are common, and about one in six films her.
POSE_WEIGHTS = {"lap": 18, "clasped": 13, "crossed": 22, "back": 6, "forward": 5, "folded": 8, "phone": 18, "chin": 10}


def _update():
    bpy.context.view_layer.update()


def _rotate(arm, bone, rot):
    pb = arm.pose.bones[bone]
    pivot = Matrix.Translation(pb.head.copy())
    pb.matrix = pivot @ rot.to_4x4() @ pivot.inverted() @ pb.matrix
    _update()


def _aim(arm, bone, child, target):
    pb, c = arm.pose.bones[bone], arm.pose.bones[child]
    cur = (c.head - pb.head).normalized()
    _rotate(arm, bone, cur.rotation_difference(Vector(target).normalized()).to_matrix())


def _turn(arm, bone, axis, degrees):
    _rotate(arm, bone, Matrix.Rotation(math.radians(degrees), 3, axis))


def _reach(arm, side, target, pole):
    """Aims the upper arm and the forearm so the wrist lands on `target` (armature space)."""
    upper, fore, hand = (arm.pose.bones[f"Bip01 {side} {n}"] for n in ("UpperArm", "Forearm", "Hand"))
    a = (fore.head - upper.head).length
    b = (hand.head - fore.head).length
    s = upper.head.copy()
    to = Vector(target) - s
    d = min(max(to.length, abs(a - b) + 1e-3), a + b - 1e-3)
    u = to.normalized()
    v = (Vector(pole) - u * Vector(pole).dot(u)).normalized()
    cos_a = (a * a + d * d - b * b) / (2 * a * d)
    elbow = s + a * (cos_a * u + math.sqrt(max(0.0, 1 - cos_a * cos_a)) * v)
    _aim(arm, f"Bip01 {side} UpperArm", f"Bip01 {side} Forearm", elbow - s)
    fore = arm.pose.bones[f"Bip01 {side} Forearm"]
    _aim(arm, f"Bip01 {side} Forearm", f"Bip01 {side} Hand", s + u * d - fore.head)


def _palm(arm, side):
    """The palm's normal now: across the finger line and the knuckle line, towards the thumb's
    root, which sits on the palm's side of the knuckles."""
    bones = arm.pose.bones
    hand = bones[f"Bip01 {side} Hand"].head
    index, middle, little = (bones[f"Bip01 {side} Finger{k}"].head for k in (1, 2, 4))
    thumb = bones[f"Bip01 {side} Finger0"].head
    along = (middle - hand).normalized()
    normal = along.cross((index - little).normalized()).normalized()
    return normal if (thumb - middle).dot(normal) > 0 else -normal


def _curl(arm, side, degrees):
    """Bends every finger towards the palm, a little less at the first knuckle."""
    if not degrees:
        return
    for finger in range(5):
        chain = [f"Bip01 {side} Finger{finger}", f"Bip01 {side} Finger{finger}1", f"Bip01 {side} Finger{finger}2"]
        share = (0.55, 1.0, 0.75) if finger else (0.25, 0.4, 0.4)
        for bone, k in zip(chain, share):
            if bone not in arm.pose.bones:
                break
            pb = arm.pose.bones[bone]
            palm = _palm(arm, side)
            along = (pb.tail - pb.head).normalized()
            axis = along.cross(palm)
            if axis.length < 1e-4:
                continue
            _rotate(arm, bone, Matrix.Rotation(math.radians(degrees * k), 3, axis.normalized()))


def _face(arm):
    """Eye centres, the head's forward and up, armature space (the rest pose faces +X, up +Z)."""
    bones = arm.pose.bones
    head = bones["Bip01 Head"]
    turn = head.matrix.to_3x3() @ arm.data.bones["Bip01 Head"].matrix_local.to_3x3().inverted()
    fwd = (turn @ Vector((1, 0, 0))).normalized()
    up = (turn @ Vector((0, 0, 1))).normalized()
    eyes = [bones[n].head.copy() for n in ("Bip01 LEye", "Bip01 REye") if n in bones]
    if len(eyes) != 2:
        m = 1.0 / arm.matrix_world.to_scale().x
        centre = head.head + (up * 0.09 + fwd * 0.07) * m
        side = up.cross(fwd).normalized()
        eyes = [centre + side * 0.032 * m, centre - side * 0.032 * m]
    mid = (eyes[0] + eyes[1]) / 2
    return eyes, mid, fwd, up


def _reset(arm):
    for pb in arm.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    _update()


def _pose(arm, p, yaw=0.0, pitch=0.0):
    """Seats the person in pose `p`, the head turned `yaw` degrees to the left and `pitch` down."""
    _reset(arm)
    m = 1.0 / arm.matrix_world.to_scale().x  # armature units per metre (Rocketbox: centimetres)
    _aim(arm, "Bip01 Spine", "Bip01 Spine1", (p["lean"], 0, 1))
    for side, s in (("L", 1), ("R", -1)):
        for part, bone, child in (("thigh", "Thigh", "Calf"), ("calf", "Calf", "Foot")):
            v = p.get(part + side) if side == "R" and part + side in p else (p[part][0], p[part][1] * s, p[part][2])
            _aim(arm, f"Bip01 {side} {bone}", f"Bip01 {side} {child}", v)
    # the chest and head turn to where she is, the chest a quarter of the way
    _turn(arm, "Bip01 Spine1", "Z", yaw * 0.22)
    _turn(arm, "Bip01 Neck", "Z", yaw * 0.3)
    _turn(arm, "Bip01 Head", "Z", yaw * 0.48)
    if pitch:
        _, _, fwd, up = _face(arm)
        side = up.cross(fwd).normalized()
        _turn(arm, "Bip01 Neck", side, pitch * 0.4)
        _turn(arm, "Bip01 Head", side, pitch * 0.6)
    for side, s in (("L", 1), ("R", -1)):
        if side == "R" and p.get("reach"):
            continue
        a = p.get("armR") if side == "R" and "armR" in p else (p["arm"][0], p["arm"][1] * s, p["arm"][2])
        f = p.get("forearmR") if side == "R" and "forearmR" in p else (p["forearm"][0], p["forearm"][1] * s, p["forearm"][2])
        _aim(arm, f"Bip01 {side} UpperArm", f"Bip01 {side} Forearm", a)
        _aim(arm, f"Bip01 {side} Forearm", f"Bip01 {side} Hand", f)
    info = {}
    eyes, mid, fwd, up = _face(arm)
    if p.get("reach") == "phone":
        # held up between her eyes and the runway, a little low, screen to the face
        target = mid + (fwd * 0.3 - up * 0.1 + fwd.cross(up) * 0.03) * m
        _reach(arm, "R", target, (0.0, -0.6, -1.0))
        info["phone"] = (target.copy(), fwd.copy(), up.copy())
    elif p.get("reach") == "chin":
        target = mid + (fwd * 0.05 - up * 0.13) * m
        _reach(arm, "R", target, (0.2, -0.5, -1.0))
    for side in ("L", "R"):
        _curl(arm, side, p.get("curl" + side, p["curl"]) if side == "R" else p["curl"])
    eyes, mid, fwd, up = _face(arm)
    info["face"] = ([e.copy() for e in eyes], fwd.copy(), up.copy())
    return info


def _image(root, avatar, name, kind):
    path = os.path.join(root, avatar, "Textures", f"{name}_{kind}.png")
    if not os.path.exists(path):
        return None
    image = bpy.data.images.load(path, check_existing=True)
    if kind != "color":
        image.colorspace_settings.name = "Non-Color"
    return image


MISSING_MAPS = []


def log_missing(avatar, name):
    """Records a colour map the avatar does not ship, so a render reports what it stood in for."""
    MISSING_MAPS.append(f"{avatar}/{name}")
    print("no colour map, dark lens colour used:", avatar, name)


def _material(name, root, avatar, cache):
    """Body, head and opacity (hair, lashes, glasses) materials from the avatar's maps."""
    key = (avatar, name)
    if key in cache:
        return cache[key]
    mat = bpy.data.materials.new(f"{avatar}_{name}")
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes["Principled BSDF"]
    skin = "head" in name
    color = _image(root, avatar, name, "color")
    bsdf.inputs["Roughness"].default_value = 0.5 if skin else 0.72
    if color is None:
        # an image node with no image renders Cycles' missing-texture magenta: a map the avatar
        # lacks (an opacity sheet such as its glasses) takes a dark lens colour instead
        bsdf.inputs["Base Color"].default_value = (0.012, 0.012, 0.014, 1)
        bsdf.inputs["Roughness"].default_value = 0.2
        log_missing(avatar, name)
    else:
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = color
        if "body" in name:
            links.new(_show_clothes(nodes, links, tex.outputs["Color"]), bsdf.inputs["Base Color"])
        else:
            links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        if "opacity" in name:
            links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
            bsdf.inputs["Roughness"].default_value = 0.42
    normal = _image(root, avatar, name, "normal")
    if normal is not None:
        ntex = nodes.new("ShaderNodeTexImage")
        ntex.image = normal
        nmap = nodes.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value = 1.0 if skin else 0.8
        links.new(ntex.outputs["Color"], nmap.inputs["Color"])
        links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    spec = _image(root, avatar, name, "specular")
    if spec is not None:
        # an oilier forehead and nose, matte cheeks: the specular map sets the roughness
        stex = nodes.new("ShaderNodeTexImage")
        stex.image = spec
        rough = nodes.new("ShaderNodeMapRange")
        rough.inputs["To Min"].default_value = 0.62
        rough.inputs["To Max"].default_value = 0.3
        links.new(stex.outputs["Color"], rough.inputs["Value"])
        links.new(rough.outputs["Result"], bsdf.inputs["Roughness"])
    if skin or "body" in name:
        bsdf.inputs["Subsurface Weight"].default_value = 0.22 if skin else 0.06
        bsdf.inputs["Subsurface Radius"].default_value = (1.0, 0.38, 0.2)
        bsdf.inputs["Subsurface Scale"].default_value = 0.006
    bsdf.inputs["Specular IOR Level"].default_value = 0.45
    cache[key] = mat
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

    hue = hsv.outputs["Red"]
    warm = node("MAXIMUM", node("LESS_THAN", hue, 0.13), node("GREATER_THAN", hue, 0.93))
    coloured = node("SUBTRACT", 1.0, warm)
    tinted = node("MULTIPLY", coloured, node("MULTIPLY", hsv.outputs["Green"], 4.0, clamp=True))
    sat = node("MULTIPLY", hsv.outputs["Green"], node("SUBTRACT", 1.0, node("MULTIPLY", tinted, 0.6)))
    val = node("MULTIPLY", hsv.outputs["Blue"], node("SUBTRACT", 1.0, node("MULTIPLY", tinted, 0.45)))
    out = nodes.new("ShaderNodeCombineColor")
    out.mode = "HSV"
    links.new(hue, out.inputs["Red"])
    links.new(sat, out.inputs["Green"])
    links.new(val, out.inputs["Blue"])
    return out.outputs["Color"]


def _principled(name, base, rough, **inputs):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*base, 1)
    bsdf.inputs["Roughness"].default_value = rough
    for key, value in inputs.items():
        bsdf.inputs[key.replace("_", " ")].default_value = value
    return m, bsdf


def _props(dark):
    """A phone (body, and a screen that faces its owner) and a pair of sunglasses, local frames:
    phone +Z out of the screen, +Y up its long side; glasses +X forward, +Z up, lenses at y = +-1."""
    body_mat, _ = _principled("phone_body", (0.02, 0.02, 0.022), 0.25, Metallic=0.4)
    screen = bpy.data.materials.new("phone_screen")
    screen.use_nodes = True
    sn = screen.node_tree.nodes
    sn.clear()
    em = sn.new("ShaderNodeEmission")
    # a dim glow, never the brightest thing in a seat row (D96: a few phones glowing)
    em.inputs["Color"].default_value = (0.82, 0.88, 1.0, 1)
    em.inputs["Strength"].default_value = 0.9 if dark else 0.8
    out = sn.new("ShaderNodeOutputMaterial")
    screen.node_tree.links.new(em.outputs[0], out.inputs[0])
    lens_mat, _ = _principled("lens", (0.012, 0.012, 0.014), 0.05, Coat_Weight=1.0, Coat_Roughness=0.02)
    frame_mat, _ = _principled("frame", (0.015, 0.012, 0.01), 0.3)

    phone = bpy.data.meshes.new("phone")
    bm = bmesh.new()
    r = bmesh.ops.create_cube(bm, size=1.0)
    for v in r["verts"]:
        v.co.x *= 0.072
        v.co.y *= 0.148
        v.co.z *= 0.008
    for f in bm.faces:
        f.material_index = 1 if f.normal.z > 0.9 else 0
    bmesh.ops.bevel(bm, geom=[e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) > 1e-6], offset=0.008, segments=3, affect="EDGES")
    bm.to_mesh(phone)
    bm.free()
    phone.materials.append(body_mat)
    phone.materials.append(screen)

    glasses = bpy.data.meshes.new("glasses")
    bm = bmesh.new()
    for y in (-1, 1):
        c = bmesh.ops.create_circle(bm, cap_ends=True, radius=1.0, segments=28)
        for v in c["verts"]:
            v.co = Vector((0.0, y * 0.033 + v.co.x * 0.027, v.co.y * 0.021 - 0.002))
        faces = list({f for v in c["verts"] for f in v.link_faces})
        for f in faces:
            f.material_index = 0
        ext = bmesh.ops.extrude_face_region(bm, geom=faces)
        bmesh.ops.translate(bm, verts=[e for e in ext["geom"] if isinstance(e, bmesh.types.BMVert)], vec=(-0.003, 0, 0))
    bridge = bmesh.ops.create_cube(bm, size=1.0)
    for v in bridge["verts"]:
        v.co = Vector((v.co.x * 0.004, v.co.y * 0.014, v.co.z * 0.004 + 0.012))
    for f in {f for v in bridge["verts"] for f in v.link_faces}:
        f.material_index = 1
    for y in (-1, 1):
        arm = bmesh.ops.create_cube(bm, size=1.0)
        for v in arm["verts"]:
            v.co = Vector((v.co.x * 0.1 - 0.05, y * 0.066 + v.co.y * 0.004, v.co.z * 0.006 + 0.012))
        for f in {f for v in arm["verts"] for f in v.link_faces}:
            f.material_index = 1
    bm.to_mesh(glasses)
    bm.free()
    glasses.materials.append(lens_mat)
    glasses.materials.append(frame_mat)
    return phone, glasses


class Audience:
    """Imports avatars as they are first asked for and bakes poses on demand."""

    def __init__(self, root, rng, dark, strict=True, log=print):
        self.root, self.rng, self.log = root, rng, log
        self.mats = {}
        self.rigs = {}
        self.bakes = {}
        self.avatars = []
        for avatar in AVATARS:
            fbx = os.path.join(root, avatar, "Export", f"{avatar}.fbx")
            if os.path.exists(fbx):
                self.avatars.append(avatar)
            elif strict:
                raise SystemExit(f"missing Rocketbox avatar {fbx}")
            else:
                log("skipped missing", avatar)
        self.phone, self.glasses = _props(dark)

    def _rig(self, avatar):
        if avatar not in self.rigs:
            fbx = os.path.join(self.root, avatar, "Export", f"{avatar}.fbx")
            before = set(bpy.data.objects)
            bpy.ops.import_scene.fbx(filepath=fbx)
            new = [o for o in bpy.data.objects if o not in before]
            arm = next(o for o in new if o.type == "ARMATURE")
            mesh_obj = next(o for o in new if o.type == "MESH")
            for slot, m in enumerate(list(mesh_obj.data.materials)):
                mesh_obj.data.materials[slot] = _material(m.name.split(".")[0], self.root, avatar, self.mats)
            for o in new:
                for c in o.users_collection:
                    c.objects.unlink(o)
            self.rigs[avatar] = (arm, mesh_obj)
        return self.rigs[avatar]

    def bake(self, avatar, pose_name, yaw, pitch):
        key = (avatar, pose_name, yaw, pitch)
        if key in self.bakes:
            return self.bakes[key]
        arm, mesh_obj = self._rig(avatar)
        bpy.context.scene.collection.objects.link(arm)
        bpy.context.scene.collection.objects.link(mesh_obj)
        info = _pose(arm, POSES[pose_name], yaw, pitch)
        dg = bpy.context.evaluated_depsgraph_get()
        ev = mesh_obj.evaluated_get(dg)
        mesh = bpy.data.meshes.new_from_object(ev, preserve_all_data_layers=True, depsgraph=dg)
        pelvis = arm.matrix_world @ arm.pose.bones["Bip01 Pelvis"].head
        fwd = (arm.matrix_world.to_3x3() @ Vector((1, 0, 0))).normalized()
        to_origin = Matrix.Rotation(-math.atan2(fwd.y, fwd.x), 4, "Z") @ Matrix.Translation(-pelvis)
        mesh.transform(to_origin @ mesh_obj.matrix_world)
        mesh.name = f"{avatar}_{pose_name}_{yaw}_{pitch}"
        world = to_origin @ arm.matrix_world
        eyes, f, u = info["face"]
        out = {"mesh": mesh, "eyes": [world @ e for e in eyes], "fwd": (world.to_3x3() @ f).normalized(), "up": (world.to_3x3() @ u).normalized()}
        if "phone" in info:
            t, pf, pu = info["phone"]
            out["phone"] = (world @ t, (world.to_3x3() @ pf).normalized(), (world.to_3x3() @ pu).normalized())
        _reset(arm)
        bpy.context.scene.collection.objects.unlink(arm)
        bpy.context.scene.collection.objects.unlink(mesh_obj)
        self.bakes[key] = out
        self.log("baked", mesh.name, len(mesh.polygons))
        return out

    def seat(self, avatar, pose_name, yaw, pitch, seat_loc, seat_yaw, collection, glasses=False):
        """Puts one baked person on a seat: pelvis a hand above the seat plate, a little back."""
        baked = self.bake(avatar, pose_name, yaw, pitch)
        rz = Matrix.Rotation(seat_yaw, 4, "Z")
        place = Matrix.Translation(Vector(seat_loc) + rz.to_3x3() @ Vector((-0.06, 0, 0.54))) @ rz
        obj = bpy.data.objects.new("person", baked["mesh"])
        obj.matrix_world = place
        collection.objects.link(obj)
        if glasses:
            e0, e1 = baked["eyes"]
            fwd, up = baked["fwd"], baked["up"]
            side = up.cross(fwd).normalized()
            frame = Matrix((fwd, side, up)).transposed().to_4x4()
            frame.translation = (e0 + e1) / 2 + fwd * 0.024
            g = bpy.data.objects.new("glasses", self.glasses)
            g.matrix_world = place @ frame
            collection.objects.link(g)
        if "phone" in baked:
            at, fwd, up = baked["phone"]
            # the screen faces back to the eyes, the long side upright, tipped back a little
            z = (-fwd).normalized()
            y = (up - z * up.dot(z)).normalized()
            x = y.cross(z)
            frame = Matrix((x, y, z)).transposed().to_4x4()
            frame.translation = at + fwd * 0.01 + up * 0.03
            p = bpy.data.objects.new("phone", self.phone)
            p.matrix_world = place @ frame @ Matrix.Rotation(math.radians(-12), 4, "X")
            p.visible_shadow = True
            collection.objects.link(p)
        return obj
