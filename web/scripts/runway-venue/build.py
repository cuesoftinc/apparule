"""Renders the Runway Walk venue plates in Blender (Cycles) and writes them as WebP.

usage: build.py <light|dark> <out.png> [--preview]

The camera stands on the runway centre line at the head of the runway, 1.15 m above
the lacquer, looking down it. Its vertical field of view (30 degrees) and its lens
shift must match RUNWAY_CAMERA in scenes/venue.ts: the walker billboard in the
three.js scene is placed with the same numbers, so her feet follow the runway's
own perspective.
"""

import math
import random
import sys

import bpy
from mathutils import Euler, Vector

MODE = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else sys.argv[1]
ARGS = sys.argv[sys.argv.index("--") + 2 :] if "--" in sys.argv else sys.argv[2:]
OUT = ARGS[0]
PREVIEW = "--preview" in ARGS
DARK = MODE == "dark"

# Shared with scenes/venue.ts.
CAM_HEIGHT = 1.15
CAM_FOV = 30.0
CAM_SHIFT_Y = -0.127
PLATE_W, PLATE_H = (768, 640) if PREVIEW else (1536, 1280)
SAMPLES = 24 if PREVIEW else 160

RUNWAY_HALF = 1.2
RUNWAY_END = 19.0
WALL_Y = 21.0
RISE = 0.8  # runway top above the audience floor

rng = random.Random(7)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def principled(name, base, rough, **inputs):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nodes, links = m.node_tree.nodes, m.node_tree.links
    bsdf = nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*base, 1)
    bsdf.inputs["Roughness"].default_value = rough
    for key, value in inputs.items():
        bsdf.inputs[key.replace("_", " ")].default_value = value
    return m, bsdf


def emission(name, color, strength):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nodes = m.node_tree.nodes
    nodes.clear()
    e = nodes.new("ShaderNodeEmission")
    e.inputs["Color"].default_value = (*color, 1)
    e.inputs["Strength"].default_value = strength
    out = nodes.new("ShaderNodeOutputMaterial")
    m.node_tree.links.new(e.outputs[0], out.inputs[0])
    return m


def radial_emission(name, inner, outer, strength):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n, l = m.node_tree.nodes, m.node_tree.links
    n.clear()
    coord = n.new("ShaderNodeTexCoord")
    grad = n.new("ShaderNodeTexGradient")
    grad.gradient_type = "SPHERICAL"
    mapping = n.new("ShaderNodeMapping")
    mapping.inputs["Location"].default_value = (-0.5, -0.5, 0)
    mapping.inputs["Scale"].default_value = (1.0, 1.0, 1.0)
    l.new(coord.outputs["UV"], mapping.inputs["Vector"])
    l.new(mapping.outputs[0], grad.inputs["Vector"])
    ramp = n.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = (*inner, 1)
    ramp.color_ramp.elements[1].position = 0.55
    ramp.color_ramp.elements[1].color = (*outer, 1)
    l.new(grad.outputs["Fac"], ramp.inputs["Fac"])
    e = n.new("ShaderNodeEmission")
    e.inputs["Strength"].default_value = strength
    l.new(ramp.outputs["Color"], e.inputs["Color"])
    out = n.new("ShaderNodeOutputMaterial")
    l.new(e.outputs[0], out.inputs[0])
    return m


def noise_chain(m, bsdf, scale, rough_lo, rough_hi, bump):
    """Big soft smudges in the roughness and a fine bump so no lacquer reads as a mirror."""
    nodes, links = m.node_tree.nodes, m.node_tree.links
    coord = nodes.new("ShaderNodeTexCoord")
    mapping = nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (1, 1, 1)
    links.new(coord.outputs["Object"], mapping.inputs["Vector"])
    smudge = nodes.new("ShaderNodeTexNoise")
    smudge.inputs["Scale"].default_value = scale
    smudge.inputs["Detail"].default_value = 6
    links.new(mapping.outputs[0], smudge.inputs["Vector"])
    ramp = nodes.new("ShaderNodeMapRange")
    ramp.inputs["To Min"].default_value = rough_lo
    ramp.inputs["To Max"].default_value = rough_hi
    ramp.inputs["From Min"].default_value = 0.3
    ramp.inputs["From Max"].default_value = 0.7
    links.new(smudge.outputs["Fac"], ramp.inputs["Value"])
    links.new(ramp.outputs["Result"], bsdf.inputs["Roughness"])
    fine = nodes.new("ShaderNodeTexNoise")
    fine.inputs["Scale"].default_value = 900
    fine.inputs["Detail"].default_value = 3
    links.new(mapping.outputs[0], fine.inputs["Vector"])
    b = nodes.new("ShaderNodeBump")
    b.inputs["Strength"].default_value = bump
    b.inputs["Distance"].default_value = 0.0006
    links.new(fine.outputs["Fac"], b.inputs["Height"])
    links.new(b.outputs["Normal"], bsdf.inputs["Normal"])


def link_obj(obj, collection=None):
    (collection or scene.collection).objects.link(obj)
    return obj


def box(name, size, loc, mat, bevel=0.0):
    mesh = bpy.data.meshes.new(name)
    import bmesh

    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, calc_uvs=True)
    for v in bm.verts:
        v.co.x *= size[0]
        v.co.y *= size[1]
        v.co.z *= size[2]
    if bevel:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=2, affect="EDGES")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.data.materials.append(mat)
    return link_obj(obj)


# ---- materials -------------------------------------------------------------
if DARK:
    LACQUER = (0.055, 0.05, 0.05)
    WALL = (0.05, 0.045, 0.045)
    FLOOR = (0.02, 0.02, 0.022)
    CEIL = (0.01, 0.01, 0.01)
else:
    LACQUER = (0.16, 0.15, 0.145)
    WALL = (0.3, 0.25, 0.2)
    FLOOR = (0.2, 0.19, 0.18)
    CEIL = (0.12, 0.12, 0.12)

lacquer, lbsdf = principled("lacquer", LACQUER, 0.16, Coat_Weight=0.35, Coat_Roughness=0.08)
noise_chain(lacquer, lbsdf, 1.3, 0.10, 0.30, 0.04)
edge_mat = emission("edge", (1.0, 0.86, 0.7), 14 if DARK else 6)
wall_mat, wbsdf = principled("wall", WALL, 0.55)
noise_chain(wall_mat, wbsdf, 3.0, 0.4, 0.75, 0.02)
slat_mat, sbsdf = principled("slat", tuple(c * 0.85 for c in WALL), 0.42)
noise_chain(slat_mat, sbsdf, 60.0, 0.3, 0.65, 0.05)
floor_mat, fbsdf = principled("floor", FLOOR, 0.45)
black_mat, _ = principled("black", (0.012, 0.012, 0.012), 0.5, Metallic=0.6)
ceil_mat, _ = principled("ceil", CEIL, 0.9)
chair_mat, _ = principled("chair", (0.04, 0.04, 0.045), 0.35, Metallic=0.2)
riser_mat, _ = principled("riser", FLOOR, 0.7)
glow_mat = radial_emission("glow", (1.0, 0.88, 0.7), (0.8, 0.32, 0.12), 1.2 if DARK else 1.7)
lamp_mat = emission("lamp", (1.0, 0.88, 0.72), 60)
led_mat = emission("led", (1.0, 0.9, 0.78), 5)

# ---- runway ----------------------------------------------------------------
runway = box(
    "runway",
    (RUNWAY_HALF * 2, RUNWAY_END + 2.0, RISE),
    (0, (RUNWAY_END - 2.0) / 2, -RISE / 2),
    lacquer,
    bevel=0.01,
)
for sign in (-1, 1):
    box(
        "edge",
        (0.025, RUNWAY_END + 1.0, 0.012),
        (sign * (RUNWAY_HALF - 0.05), (RUNWAY_END - 1.0) / 2, 0.002),
        edge_mat,
    )
    box(
        "apron",
        (0.05, RUNWAY_END + 2.0, RISE + 0.01),
        (sign * (RUNWAY_HALF + 0.025), (RUNWAY_END - 2.0) / 2, -RISE / 2),
        black_mat,
    )

# audience floor and risers
floor = box("floor", (60, 60, 0.05), (0, 18, -RISE - 0.025), floor_mat)
ROWS = 7
ROW_PITCH = 0.95
FIRST_X = RUNWAY_HALF + 1.15
RISER_STEP = 0.26
for sign in (-1, 1):
    for k in range(ROWS):
        z_top = -RISE + RISER_STEP * k
        box(
            "riser",
            (ROW_PITCH, RUNWAY_END + 4.0, z_top + RISE),
            (sign * (FIRST_X + ROW_PITCH * k + 0.1), RUNWAY_END / 2 - 1.5, (z_top - RISE) / 2),
            riser_mat,
        )

# ---- audience --------------------------------------------------------------
import bmesh


def audience_mesh(name):
    """One seat with a seated person: a chair, a torso and a head, three material slots."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()

    def add_box(size, loc, slot, rot_x=0.0):
        r = bmesh.ops.create_cube(bm, size=1.0, calc_uvs=True)
        for v in r["verts"]:
            v.co.x *= size[0]
            v.co.y *= size[1]
            v.co.z *= size[2]
        bmesh.ops.rotate(bm, verts=r["verts"], matrix=Euler((rot_x, 0, 0)).to_matrix())
        bmesh.ops.translate(bm, verts=r["verts"], vec=loc)
        for f in {f for v in r["verts"] for f in v.link_faces}:
            f.material_index = slot

    # chair facing +x local (towards the runway after rotation)
    add_box((0.44, 0.44, 0.05), (0, 0, 0.45), 0)
    add_box((0.04, 0.44, 0.45), (-0.2, 0, 0.7), 0)
    for dx in (-0.19, 0.19):
        for dy in (-0.19, 0.19):
            add_box((0.03, 0.03, 0.45), (dx, dy, 0.225), 0)
    # torso (jacket), thighs, head
    add_box((0.24, 0.36, 0.42), (-0.07, 0, 0.7), 1)
    sh = bmesh.ops.create_uvsphere(bm, u_segments=12, v_segments=8, radius=1.0)
    for v in sh["verts"]:
        v.co.x *= 0.13
        v.co.y *= 0.27
        v.co.z *= 0.16
    bmesh.ops.translate(bm, verts=sh["verts"], vec=(-0.06, 0, 0.93))
    for f in {f for v in sh["verts"] for f in v.link_faces}:
        f.material_index = 1
    add_box((0.42, 0.36, 0.15), (0.08, 0, 0.55), 1)
    sphere = bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=14, radius=0.105)
    bmesh.ops.translate(bm, verts=sphere["verts"], vec=(-0.05, 0, 1.2))
    for f in {f for v in sphere["verts"] for f in v.link_faces}:
        f.material_index = 2
    add_box((0.07, 0.07, 0.07), (-0.05, 0, 1.08), 2)
    hair = bmesh.ops.create_uvsphere(bm, u_segments=12, v_segments=8, radius=0.113)
    bmesh.ops.translate(bm, verts=hair["verts"], vec=(-0.065, 0, 1.215))
    bmesh.ops.delete(bm, geom=[v for v in hair["verts"] if v.co.z < 1.2 or v.co.x > -0.03], context="VERTS")
    for f in bm.faces:
        if f.calc_center_median().z > 1.19 and f.material_index == 0 and f.calc_center_median().x < -0.03:
            f.material_index = 3
    bm.to_mesh(mesh)
    bm.free()
    return mesh


def audience_materials():
    cloth = bpy.data.materials.new("cloth")
    cloth.use_nodes = True
    n, l = cloth.node_tree.nodes, cloth.node_tree.links
    bsdf = n["Principled BSDF"]
    info = n.new("ShaderNodeObjectInfo")
    ramp = n.new("ShaderNodeValToRGB")
    stops = [
        (0.0, (0.012, 0.012, 0.014)),
        (0.25, (0.03, 0.028, 0.03)),
        (0.45, (0.07, 0.025, 0.03)),
        (0.6, (0.05, 0.045, 0.05)),
        (0.8, (0.025, 0.03, 0.05)),
        (1.0, (0.07, 0.065, 0.065)),
    ]
    ramp.color_ramp.interpolation = "CONSTANT"
    ramp.color_ramp.elements[0].position = stops[0][0]
    ramp.color_ramp.elements[0].color = (*stops[0][1], 1)
    ramp.color_ramp.elements[1].position = stops[1][0] + 0.0001
    ramp.color_ramp.elements[1].color = (*stops[1][1], 1)
    for pos, col in stops[2:]:
        e = ramp.color_ramp.elements.new(pos)
        e.color = (*col, 1)
    l.new(info.outputs["Random"], ramp.inputs["Fac"])
    l.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.8

    skin = bpy.data.materials.new("skin")
    skin.use_nodes = True
    n, l = skin.node_tree.nodes, skin.node_tree.links
    bsdf = n["Principled BSDF"]
    info = n.new("ShaderNodeObjectInfo")
    mix = n.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.inputs["A"].default_value = (0.03, 0.02, 0.017, 1)
    mix.inputs["B"].default_value = (0.12, 0.08, 0.065, 1)
    l.new(info.outputs["Random"], mix.inputs["Factor"])
    l.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.75
    return cloth, skin


cloth_mat, skin_mat = audience_materials()
seat_mesh = audience_mesh("seat")
hair_mat, _ = principled("hair", (0.012, 0.01, 0.01), 0.45)
for m in (chair_mat, cloth_mat, skin_mat, hair_mat):
    seat_mesh.materials.append(m)

SEAT_PITCH = 0.56
for sign in (-1, 1):
    for k in range(ROWS):
        x = sign * (FIRST_X + ROW_PITCH * k - 0.1)
        z = -RISE + RISER_STEP * k + 0.05
        y = 6.2 - 0.2 * k
        while y < RUNWAY_END + 1.5:
            obj = bpy.data.objects.new("seat", seat_mesh)
            obj.location = (x, y + rng.uniform(-0.03, 0.03), z)
            # local +x is the seat's front: it faces the runway centre line
            obj.rotation_euler = (0, 0, (math.pi if sign > 0 else 0) + rng.uniform(-0.1, 0.1))
            if rng.random() > 0.2:
                link_obj(obj)
            else:
                # an empty chair: still the chair, no person
                empty = bpy.data.meshes.new("empty")
                bm = bmesh.new()
                bm.from_mesh(seat_mesh)
                for f in list(bm.faces):
                    if f.material_index != 0:
                        bm.faces.remove(f)
                bm.to_mesh(empty)
                bm.free()
                empty.materials.append(chair_mat)
                obj.data = empty
                link_obj(obj)
            obj.scale = (1, 1, rng.uniform(0.93, 1.06))
            y += SEAT_PITCH
# a few phone screens in the dark
phone_mat = emission("phone", (0.7, 0.85, 1.0), 14)
for _ in range(14):
    sign = rng.choice((-1, 1))
    k = rng.randrange(0, ROWS)
    x = sign * (FIRST_X + ROW_PITCH * k - 0.1) - sign * 0.28
    z = -RISE + RISER_STEP * k + 0.05 + 1.12
    box("phone", (0.02, 0.07, 0.14), (x, rng.uniform(7, RUNWAY_END), z), phone_mat)

# ---- back wall -------------------------------------------------------------
WALL_H = 9.5
DOOR_W, DOOR_H = 3.4, 4.8
for sign in (-1, 1):
    half = (20 - DOOR_W / 2) / 2
    box("wall", (20 - DOOR_W / 2, 0.4, WALL_H + RISE), (sign * (DOOR_W / 2 + half), WALL_Y + 0.5, (WALL_H - RISE) / 2), wall_mat)
box("wall_top", (DOOR_W, 0.4, WALL_H - DOOR_H), (0, WALL_Y + 0.5, DOOR_H + (WALL_H - DOOR_H) / 2), wall_mat)
box("back", (40, 0.2, WALL_H + RISE), (0, WALL_Y + 4.2, (WALL_H - RISE) / 2), wall_mat)
slat_x = -13.0
while slat_x < 13.0:
    if abs(slat_x) > DOOR_W / 2 + 0.1:
        box("slat", (0.16, 0.34, WALL_H + RISE), (slat_x, WALL_Y + 0.15, (WALL_H - RISE) / 2), slat_mat, bevel=0.01)
    slat_x += 0.38
# header over the door, door frame, and the glowing corridor behind it
box("header", (DOOR_W + 1.0, 0.5, WALL_H - DOOR_H), (0, WALL_Y + 0.1, DOOR_H + (WALL_H - DOOR_H) / 2), wall_mat)
for sign in (-1, 1):
    box("jamb", (0.16, 0.6, DOOR_H), (sign * (DOOR_W / 2 + 0.08), WALL_Y + 0.15, DOOR_H / 2), black_mat)
corridor = box("corridor", (DOOR_W + 0.2, 0.05, DOOR_H + 0.3), (0, WALL_Y + 2.4, DOOR_H / 2), glow_mat)
for sign in (-1, 1):
    box("corridor_wall", (0.1, 2.5, DOOR_H), (sign * (DOOR_W / 2 - 0.05), WALL_Y + 1.2, DOOR_H / 2), wall_mat)
box("led_head", (DOOR_W + 6, 0.05, 0.06), (0, WALL_Y - 0.05, DOOR_H + 0.7), led_mat)
# side walls and ceiling
for sign in (-1, 1):
    box("side", (0.4, 60, WALL_H + RISE), (sign * 12.5, 9, (WALL_H - RISE) / 2), wall_mat)
box("ceil", (40, 60, 0.3), (0, 8, WALL_H + 0.15), ceil_mat)

# ---- truss and lights ------------------------------------------------------
TRUSS_Z = 5.2
TRUSS_X = 2.3
for sign in (-1, 1):
    for dx in (-0.15, 0.15):
        for dz in (-0.15, 0.15):
            box("chord", (0.04, RUNWAY_END + 4.0, 0.04), (sign * TRUSS_X + dx, 8.0, TRUSS_Z + dz), black_mat)
    y = -1.5
    while y < RUNWAY_END + 2.0:
        box("rung", (0.3, 0.025, 0.025), (sign * TRUSS_X, y, TRUSS_Z + 0.15), black_mat)
        y += 0.55
LIGHT_YS = [3.4 + 2.9 * i for i in range(6)]
SPOT_W = 6000 if DARK else 5200
for sign in (-1, 1):
    for i, y in enumerate(LIGHT_YS):
        loc = Vector((sign * TRUSS_X, y, TRUSS_Z - 0.3))
        target = Vector((-sign * 0.2 + (0.35 if i % 2 else -0.35), y + 1.3, 0))
        data = bpy.data.lights.new("spot", "SPOT")
        data.energy = SPOT_W
        data.spot_size = math.radians(22)
        data.spot_blend = 0.4
        data.shadow_soft_size = 0.12
        data.color = (1.0, 0.89, 0.76)
        obj = link_obj(bpy.data.objects.new("spot", data))
        obj.location = loc
        obj.rotation_euler = (target - loc).to_track_quat("-Z", "Y").to_euler()
        # the can: a short cylinder with a glowing lens, facing the same way
        aim = (target - loc).normalized()
        bpy.ops.mesh.primitive_cylinder_add(radius=0.1, depth=0.3, location=loc - aim * 0.16, rotation=obj.rotation_euler)
        can = bpy.context.active_object
        can.visible_shadow = False
        can.data.materials.append(black_mat)
        bpy.ops.mesh.primitive_circle_add(radius=0.085, fill_type="NGON", location=loc, rotation=obj.rotation_euler)
        lens = bpy.context.active_object
        lens.location = loc - aim * 0.005
        lens.visible_shadow = False
        lens.data.materials.append(lamp_mat)

# soft overhead wash on the runway and on the audience, so the dark is not black
def area(name, loc, size, energy, color, rot=(0, 0, 0)):
    data = bpy.data.lights.new(name, "AREA")
    data.energy = energy
    data.size = size[0]
    data.size_y = size[1]
    data.color = color
    obj = link_obj(bpy.data.objects.new(name, data))
    obj.location = loc
    obj.rotation_euler = rot
    return obj


area("runway_wash", (0, 8, WALL_H - 0.5), (3.0, 20), 30 if DARK else 500, (1.0, 0.92, 0.82))
for sign in (-1, 1):
    area("crowd_wash", (sign * 7, 9, WALL_H - 0.5), (4, 20), 25 if DARK else 40, (0.82, 0.86, 1.0))
area("door_wash", (0, WALL_Y - 3, 5.0), (8, 2), 120 if DARK else 700, (1.0, 0.85, 0.7), rot=(math.radians(-70), 0, 0))
corridor_light = area(
    "corridor_light", (0, WALL_Y + 2.2, 2.6), (3.2, 4.4), 1500 if DARK else 4000, (1.0, 0.84, 0.66), rot=(math.radians(90), 0, 0)
)

# ---- world: faint ambient, and haze ----------------------------------------
world = bpy.data.worlds.new("world")
world.use_nodes = True
scene.world = world
wn, wl = world.node_tree.nodes, world.node_tree.links
bg = wn["Background"]
bg.inputs["Color"].default_value = (0.5, 0.52, 0.6, 1) if DARK else (0.9, 0.85, 0.8, 1)
bg.inputs["Strength"].default_value = 0.002 if DARK else 0.015
haze = wn.new("ShaderNodeVolumeScatter")
haze.inputs["Density"].default_value = 0.0022 if DARK else 0.0014
haze.inputs["Anisotropy"].default_value = 0.45
haze.inputs["Color"].default_value = (1, 0.96, 0.92, 1)
wl.new(haze.outputs["Volume"], wn["World Output"].inputs["Volume"])

# ---- camera ----------------------------------------------------------------
cam_data = bpy.data.cameras.new("cam")
cam_data.sensor_fit = "VERTICAL"
cam_data.angle = math.radians(CAM_FOV)
cam_data.shift_y = CAM_SHIFT_Y
cam_data.clip_start = 0.1
cam_data.clip_end = 200
cam_data.dof.use_dof = True
cam_data.dof.focus_distance = 6.0
cam_data.dof.aperture_fstop = 2.2
cam = link_obj(bpy.data.objects.new("cam", cam_data))
cam.location = (0, 0, CAM_HEIGHT)
cam.rotation_euler = (math.radians(90), 0, 0)
scene.camera = cam

# ---- render ----------------------------------------------------------------
scene.render.engine = "CYCLES"
scene.render.resolution_x = PLATE_W
scene.render.resolution_y = PLATE_H
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_depth = "8"
scene.render.dither_intensity = 1.0
scene.render.filepath = OUT
c = scene.cycles
c.samples = SAMPLES
c.use_denoising = True
c.denoiser = "OPENIMAGEDENOISE"
c.max_bounces = 6
c.glossy_bounces = 4
c.transmission_bounces = 2
c.volume_bounces = 1
c.volume_step_rate = 2.0
c.volume_max_steps = 128
c.sample_clamp_indirect = 8.0
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "METAL"
prefs.get_devices()
for d in prefs.devices:
    d.use = d.type == "METAL"
c.device = "GPU"
c.use_auto_tile = True
c.tile_size = 256
scene.view_settings.view_transform = "AgX"
scene.view_settings.exposure = 0.0 if DARK else 0.1
# A shared GPU can cancel a long command buffer: small tiles, and a second try on the CPU.
for device in ("GPU", "GPU", "CPU"):
    c.device = device
    try:
        bpy.ops.render.render(write_still=True)
        break
    except RuntimeError as error:
        print("render failed on", device, str(error)[:80])
else:
    raise SystemExit("render failed")
print("rendered", OUT)
