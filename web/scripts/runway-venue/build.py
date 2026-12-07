"""Renders the Runway Walk venue plates in Blender (Cycles) and writes them as WebP.

usage: build.py <light|dark> <out.png> [--preview] [--no-audience] [--allow-missing]

The camera stands on the runway centre line at the head of the runway, 1.15 m above
the lacquer, looking down it. The camera, the plate size and the lights the walker is graded
to are read from scenes/venue-rig.json, which the three.js scene reads too: the walker
billboard is placed with the same camera, so her feet follow the runway's own perspective,
and her key follows the same spots.
"""

import json
import math
import os
import random
import sys
import time

import bmesh
import bpy
from mathutils import Euler, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import audience  # noqa: E402

MODE = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else sys.argv[1]
ARGS = sys.argv[sys.argv.index("--") + 2 :] if "--" in sys.argv else sys.argv[2:]
OUT = ARGS[0]
PREVIEW = "--preview" in ARGS
NO_AUDIENCE = "--no-audience" in ARGS
ALLOW_MISSING = PREVIEW or "--allow-missing" in ARGS
ROCKETBOX = os.environ.get("ROCKETBOX_DIR", os.path.expanduser("~/work/runway-venue/rocketbox"))
DARK = MODE == "dark"

HERE = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(HERE, "..", "..", "src", "components", "landing", "scenes", "venue-rig.json")) as f:
    RIG = json.load(f)
CAM_HEIGHT = RIG["camera"]["eye"]
CAM_FOV = RIG["camera"]["fov"]
CAM_SHIFT_Y = RIG["camera"]["shiftY"]
PLATE_W, PLATE_H = RIG["plate"]["width"], RIG["plate"]["height"]
if PREVIEW:
    PLATE_W, PLATE_H = PLATE_W // 2, PLATE_H // 2
SAMPLES = 24 if PREVIEW else int(os.environ.get("VENUE_SAMPLES", "192"))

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
    nodes = m.node_tree.nodes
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
    LACQUER = (0.018, 0.016, 0.016)
    WALL = (0.03, 0.027, 0.026)
    FLOOR = (0.02, 0.02, 0.022)
    CEIL = (0.01, 0.01, 0.01)
else:
    LACQUER = (0.16, 0.15, 0.145)
    WALL = (0.3, 0.25, 0.2)
    FLOOR = (0.2, 0.19, 0.18)
    CEIL = (0.12, 0.12, 0.12)

lacquer, lbsdf = principled("lacquer", LACQUER, 0.16, Coat_Weight=0.35, Coat_Roughness=0.08)
noise_chain(lacquer, lbsdf, 1.3, 0.10, 0.30, 0.04)
edge_mat = emission("edge", (1.0, 0.86, 0.7), 5 if DARK else 6)
wall_mat, wbsdf = principled("wall", WALL, 0.55)
noise_chain(wall_mat, wbsdf, 3.0, 0.4, 0.75, 0.02)
slat_mat, sbsdf = principled("slat", tuple(c * 0.85 for c in WALL), 0.42)
noise_chain(slat_mat, sbsdf, 60.0, 0.3, 0.65, 0.05)
floor_mat, fbsdf = principled("floor", FLOOR, 0.45)
black_mat, _ = principled("black", (0.012, 0.012, 0.012), 0.5, Metallic=0.6)
ceil_mat, _ = principled("ceil", CEIL, 0.9)
chair_mat, _ = principled("chair", (0.04, 0.04, 0.045), 0.35, Metallic=0.2)
riser_mat, _ = principled("riser", FLOOR, 0.7)
panel_mat, pbsdf = principled("panel", (0.035, 0.03, 0.028) if DARK else (0.62, 0.55, 0.47), 0.6)
noise_chain(panel_mat, pbsdf, 2.0, 0.5, 0.8, 0.02)
lamp_mat = emission("lamp", (1.0, 0.88, 0.72), 60)
led_mat = emission("led", (1.0, 0.9, 0.78), 5)

# ---- runway ----------------------------------------------------------------
# it runs from behind the camera into the doorway; the seating stops at RUNWAY_END
runway = box(
    "runway",
    (RUNWAY_HALF * 2, WALL_Y + 2.0, RISE),
    (0, (WALL_Y - 2.0) / 2, -RISE / 2),
    lacquer,
    bevel=0.01,
)
for sign in (-1, 1):
    box(
        "edge",
        (0.025, WALL_Y + 1.0, 0.012),
        (sign * (RUNWAY_HALF - 0.05), (WALL_Y - 1.0) / 2, 0.002),
        edge_mat,
    )
    box(
        "apron",
        (0.05, WALL_Y + 2.0, RISE + 0.01),
        (sign * (RUNWAY_HALF + 0.025), (WALL_Y - 2.0) / 2, -RISE / 2),
        black_mat,
    )

# audience floor and risers
floor = box("floor", (60, 60, 0.05), (0, 18, -RISE - 0.025), floor_mat)
ROWS = 8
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
    bm.to_mesh(mesh)
    bm.free()
    return mesh


seat_mesh = audience_mesh("seat")
seat_mesh.materials.append(chair_mat)

SEAT_PITCH = 0.56
POSE_NAMES = list(audience.POSES)
baked = [] if NO_AUDIENCE else audience.bake(ROCKETBOX, POSE_NAMES, 3, rng, strict=not ALLOW_MISSING)
for sign in (-1, 1):
    for k in range(ROWS):
        x = sign * (FIRST_X + ROW_PITCH * k - 0.1)
        z = -RISE + RISER_STEP * k + 0.05
        y = 3.4 + rng.uniform(0, SEAT_PITCH)
        while y < RUNWAY_END + 1.5:
            yaw = (math.pi if sign > 0 else 0) + rng.uniform(-0.12, 0.12)
            pos = (x + rng.uniform(-0.04, 0.04), y + rng.uniform(-0.03, 0.03), z)
            obj = bpy.data.objects.new("seat", seat_mesh)
            obj.location = pos
            obj.rotation_euler = (0, 0, yaw)
            link_obj(obj)
            if baked and rng.random() > 0.12:
                # people turn to watch her coming down the runway, towards the camera's end
                audience.place(baked, pos, yaw, rng, scene.collection, towards=audience.LOOKS[0 if sign > 0 else 1])
            y += SEAT_PITCH * rng.uniform(0.98, 1.12)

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
# header over the door and the door frame
box("header", (DOOR_W + 1.0, 0.5, WALL_H - DOOR_H), (0, WALL_Y + 0.1, DOOR_H + (WALL_H - DOOR_H) / 2), wall_mat)
for sign in (-1, 1):
    box("jamb", (0.16, 0.6, DOOR_H), (sign * (DOOR_W / 2 + 0.08), WALL_Y + 0.15, DOOR_H / 2), black_mat)
# backstage through the door: a short passage with its own floor, walls, ceiling and a lit
# back panel, so the doorway reads as an opening with depth, not a flat bright card
PASSAGE = 3.9
box("passage_floor", (DOOR_W + 0.4, PASSAGE + 0.6, 0.1), (0, WALL_Y + PASSAGE / 2 + 0.2, -0.05), lacquer)
box("passage_ceil", (DOOR_W + 0.4, PASSAGE + 0.6, 0.1), (0, WALL_Y + PASSAGE / 2 + 0.2, DOOR_H + 0.05), ceil_mat)
for sign in (-1, 1):
    box("passage_wall", (0.1, PASSAGE + 0.4, DOOR_H), (sign * (DOOR_W / 2 + 0.05), WALL_Y + PASSAGE / 2 + 0.3, DOOR_H / 2), panel_mat)
box("passage_back", (DOOR_W + 0.4, 0.1, DOOR_H + 0.2), (0, WALL_Y + PASSAGE + 0.15, DOOR_H / 2), panel_mat)
box("led_head", (DOOR_W + 6, 0.05, 0.06), (0, WALL_Y - 0.05, DOOR_H + 0.7), led_mat)
# side walls and ceiling
for sign in (-1, 1):
    box("side", (0.4, 60, WALL_H + RISE), (sign * 12.5, 9, (WALL_H - RISE) / 2), wall_mat)
box("ceil", (40, 60, 0.3), (0, 8, WALL_H + 0.15), ceil_mat)

# ---- truss and lights ------------------------------------------------------
SPOTS = RIG["spots"]
TRUSS_Z = SPOTS["z"] + 0.3
TRUSS_X = SPOTS["x"]
for sign in (-1, 1):
    for dx in (-0.15, 0.15):
        for dz in (-0.15, 0.15):
            box("chord", (0.04, RUNWAY_END + 4.0, 0.04), (sign * TRUSS_X + dx, 8.0, TRUSS_Z + dz), black_mat)
    y = -1.5
    while y < RUNWAY_END + 2.0:
        box("rung", (0.3, 0.025, 0.025), (sign * TRUSS_X, y, TRUSS_Z + 0.15), black_mat)
        y += 0.55
for sign in (-1, 1):
    for i, y in enumerate(SPOTS["ys"]):
        loc = Vector((sign * SPOTS["x"], y, SPOTS["z"]))
        spread = SPOTS["spread"] if i % 2 else -SPOTS["spread"]
        target = Vector((-sign * SPOTS["inset"] + spread, y + SPOTS["reach"], 0))
        data = bpy.data.lights.new("spot", "SPOT")
        data.energy = SPOTS["watts"][MODE]
        data.spot_size = math.radians(SPOTS["angle"])
        data.spot_blend = SPOTS["blend"]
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


if not DARK:
    area("runway_wash", (0, 8, WALL_H - 0.5), (3.0, 20), 500, (1.0, 0.92, 0.82))
for sign in (-1, 1):
    area("crowd_wash", (sign * 7, 9, WALL_H - 0.5), (4, 20), 5 if DARK else 40, (0.82, 0.86, 1.0))
area("door_wash", (0, WALL_Y - 3, 5.0), (8, 2), 12 if DARK else 500, (1.0, 0.85, 0.7), rot=(math.radians(-70), 0, 0))
# the passage light hangs near its back, so the back panel and floor fall off towards the door
area("passage_light", (0, WALL_Y + PASSAGE - 0.6, DOOR_H - 0.05), (DOOR_W - 0.4, 1.4), 30 if DARK else 1000, (1.0, 0.84, 0.66))
# the front light wall behind the camera, at the runway's end, that keys a model walking out
FRONT = RIG["front"]
front = area("front", (0, FRONT["y"], FRONT["z"]), FRONT["size"], FRONT["watts"][MODE], (1.0, 0.93, 0.85))
front.rotation_euler = (Vector(FRONT["aim"]) - front.location).to_track_quat("-Z", "Y").to_euler()

# ---- world: faint ambient, and haze ----------------------------------------
world = bpy.data.worlds.new("world")
world.use_nodes = True
scene.world = world
wn, wl = world.node_tree.nodes, world.node_tree.links
bg = wn["Background"]
bg.inputs["Color"].default_value = (0.5, 0.52, 0.6, 1) if DARK else (0.9, 0.85, 0.8, 1)
bg.inputs["Strength"].default_value = 0.0004 if DARK else 0.015
haze = wn.new("ShaderNodeVolumeScatter")
haze.inputs["Density"].default_value = 0.0018 if DARK else 0.0014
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
# focused mid-walk: the floor under her feet stays crisp from 8 m to 3.7 m, the front rows the
# frame shows (from 9 m) stay sharp, the far rows go soft
cam_data.dof.focus_distance = 6.0
cam_data.dof.aperture_fstop = 2.4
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
GPU_KIND = None
for kind in ("OPTIX", "CUDA", "METAL"):
    try:
        prefs.compute_device_type = kind
    except TypeError:
        continue
    prefs.get_devices()
    if any(d.type == kind for d in prefs.devices):
        GPU_KIND = kind
        for d in prefs.devices:
            d.use = d.type == kind
        break
print("cycles device", GPU_KIND or "CPU")
c.device = "GPU" if GPU_KIND else "CPU"
c.use_auto_tile = True
c.tile_size = 256
scene.view_settings.view_transform = "AgX"
scene.view_settings.exposure = -0.5 if DARK else 0.1
# A shared GPU can cancel a long command buffer: small tiles, and a second try on the CPU.
for device in ("GPU", "GPU", "CPU") if GPU_KIND else ("CPU",):
    c.device = device
    try:
        started = time.time()
        bpy.ops.render.render(write_still=True)
        print(f"render seconds {time.time() - started:.1f} on {device}")
        break
    except RuntimeError as error:
        print("render failed on", device, str(error)[:80])
else:
    raise SystemExit("render failed")
print("rendered", OUT)
