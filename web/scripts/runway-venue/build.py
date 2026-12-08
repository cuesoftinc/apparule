"""Renders the Runway Walk venue plates in Blender (Cycles) and writes them as WebP.

usage: build.py <light|dark> <out> [--preview] [--no-audience] [--allow-missing] [--env] [--seats]

The camera stands on the runway centre line at the head of the runway, 1.15 m above
the lacquer, looking down it. The camera, the plate size and the spots are read from
scenes/venue-rig.json, which the three.js scene reads too: the walker is drawn with the same
camera and lit by the same spots, so her feet follow the runway's own perspective and the
pools that light the lacquer light her. `--env` renders, instead of the plate, the venue
round the walker's path as an equirectangular HDR (the spots left out, as the scene adds them
itself), which lights and reflects in her. `--seats` renders a close look at a few seated
people, to check poses, hands and faces.
"""

import itertools
import json
import math
import os
import random
import sys
import time

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import audience  # noqa: E402

MODE = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else sys.argv[1]
ARGS = sys.argv[sys.argv.index("--") + 2 :] if "--" in sys.argv else sys.argv[2:]
OUT = ARGS[0]
PREVIEW = "--preview" in ARGS
NO_AUDIENCE = "--no-audience" in ARGS
ALLOW_MISSING = PREVIEW or "--allow-missing" in ARGS
ENV = "--env" in ARGS
SEATS = "--seats" in ARGS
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
# Where she is when the audience looks at her, and where the venue is seen from for her light.
WATCH_Y, WATCH_Z = 8.0, 1.35
ENV_AT = (0.0, 8.0, 1.2)

RUNWAY_HALF = 1.2
RUNWAY_END = 19.0
WALL_Y = 21.0
RISE = 0.8  # runway top above the audience floor
PANEL = 2.44  # lacquered board length: a seam across the runway every board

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


def math_node(nodes, links, op, a, b=None, clamp=False):
    n = nodes.new("ShaderNodeMath")
    n.operation = op
    n.use_clamp = clamp
    for slot, v in ((0, a), (1, b)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            n.inputs[slot].default_value = v
        else:
            links.new(v, n.inputs[slot])
    return n.outputs[0]


def noise_chain(m, bsdf, scale, rough_lo, rough_hi, bump):
    """Big soft smudges in the roughness and a fine bump so no surface reads as a mirror."""
    nodes, links = m.node_tree.nodes, m.node_tree.links
    coord = nodes.new("ShaderNodeTexCoord")
    smudge = nodes.new("ShaderNodeTexNoise")
    smudge.inputs["Scale"].default_value = scale
    smudge.inputs["Detail"].default_value = 6
    links.new(coord.outputs["Object"], smudge.inputs["Vector"])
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
    links.new(coord.outputs["Object"], fine.inputs["Vector"])
    b = nodes.new("ShaderNodeBump")
    b.inputs["Strength"].default_value = bump
    b.inputs["Distance"].default_value = 0.0006
    links.new(fine.outputs["Fac"], b.inputs["Height"])
    links.new(b.outputs["Normal"], bsdf.inputs["Normal"])


def lacquer_material(base):
    """Lacquered boards: a clear coat over a glossy base, a fine seam across every board, faint
    orange peel, and the soft scuffs of shoes along the walking line."""
    m, bsdf = principled("lacquer", base, 0.12, Coat_Weight=0.7, Coat_Roughness=0.035, Coat_IOR=1.5)
    nodes, links = m.node_tree.nodes, m.node_tree.links
    geo = nodes.new("ShaderNodeNewGeometry")
    wp = nodes.new("ShaderNodeSeparateXYZ")
    links.new(geo.outputs["Position"], wp.inputs[0])
    x, y = wp.outputs["X"], wp.outputs["Y"]

    def seam_mask(value, period, half_width):
        f = math_node(nodes, links, "FRACT", math_node(nodes, links, "DIVIDE", value, period))
        d = math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "MINIMUM", f, math_node(nodes, links, "SUBTRACT", 1.0, f)), period)
        r = nodes.new("ShaderNodeMapRange")
        r.interpolation_type = "SMOOTHSTEP"
        r.inputs["From Min"].default_value = half_width
        r.inputs["From Max"].default_value = half_width * 2.2
        r.inputs["To Min"].default_value = 1.0
        r.inputs["To Max"].default_value = 0.0
        links.new(d, r.inputs["Value"])
        return r.outputs["Result"]

    seam = seam_mask(math_node(nodes, links, "ADD", y, 0.6), PANEL, 0.0012)
    middle_d = math_node(nodes, links, "ABSOLUTE", x)
    # scuffs: long soft streaks down the walking line, rougher where shoes have dulled the coat
    scuff_tex = nodes.new("ShaderNodeTexNoise")
    scuff_tex.inputs["Scale"].default_value = 3.0
    scuff_tex.inputs["Detail"].default_value = 8
    stretch = nodes.new("ShaderNodeMapping")
    stretch.inputs["Scale"].default_value = (9.0, 0.35, 1.0)
    links.new(geo.outputs["Position"], stretch.inputs["Vector"])
    links.new(stretch.outputs[0], scuff_tex.inputs["Vector"])
    band = nodes.new("ShaderNodeMapRange")
    band.interpolation_type = "SMOOTHSTEP"
    band.inputs["From Min"].default_value = 0.25
    band.inputs["From Max"].default_value = 0.85
    band.inputs["To Min"].default_value = 1.0
    band.inputs["To Max"].default_value = 0.0
    links.new(middle_d, band.inputs["Value"])
    scuff = math_node(nodes, links, "MULTIPLY", band.outputs["Result"], math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "SUBTRACT", scuff_tex.outputs["Fac"], 0.42, clamp=True), 2.2), clamp=True)
    smudge = nodes.new("ShaderNodeTexNoise")
    smudge.inputs["Scale"].default_value = 0.9
    smudge.inputs["Detail"].default_value = 4
    links.new(geo.outputs["Position"], smudge.inputs["Vector"])
    rough = math_node(nodes, links, "ADD", 0.06, math_node(nodes, links, "MULTIPLY", smudge.outputs["Fac"], 0.05))
    rough = math_node(nodes, links, "ADD", rough, math_node(nodes, links, "MULTIPLY", scuff, 0.14))
    rough = math_node(nodes, links, "MAXIMUM", rough, math_node(nodes, links, "MULTIPLY", seam, 0.3))
    links.new(rough, bsdf.inputs["Roughness"])
    coat_rough = math_node(nodes, links, "ADD", 0.025, math_node(nodes, links, "MULTIPLY", scuff, 0.12))
    coat_rough = math_node(nodes, links, "MAXIMUM", coat_rough, math_node(nodes, links, "MULTIPLY", seam, 0.8))
    links.new(coat_rough, bsdf.inputs["Coat Roughness"])
    coat_w = math_node(nodes, links, "MULTIPLY", 0.7, math_node(nodes, links, "SUBTRACT", 1.0, seam))
    links.new(coat_w, bsdf.inputs["Coat Weight"])
    shade = nodes.new("ShaderNodeMix")
    shade.data_type = "RGBA"
    shade.inputs["A"].default_value = (*base, 1)
    shade.inputs["B"].default_value = tuple(c * 0.5 for c in base) + (1,)
    links.new(seam, shade.inputs["Factor"])
    links.new(shade.outputs["Result"], bsdf.inputs["Base Color"])
    peel = nodes.new("ShaderNodeTexNoise")
    peel.inputs["Scale"].default_value = 260
    peel.inputs["Detail"].default_value = 2
    links.new(geo.outputs["Position"], peel.inputs["Vector"])
    groove = math_node(nodes, links, "SUBTRACT", math_node(nodes, links, "MULTIPLY", peel.outputs["Fac"], 0.25), math_node(nodes, links, "MULTIPLY", seam, 1.0))
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.08
    bump.inputs["Distance"].default_value = 0.0015
    links.new(groove, bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Coat Normal"])
    return m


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


def curtain(name, width, height, loc, mat, depth=0.06, folds=0.32):
    """A hanging drape: a strip of vertical folds across x, facing -y."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    n = max(8, int(width / folds * 12))
    cols = []
    for i in range(n + 1):
        x = -width / 2 + width * i / n
        y = depth * (0.5 + 0.5 * math.sin(2 * math.pi * x / folds + 0.7 * math.sin(x * 1.7)))
        cols.append((bm.verts.new((x, y, 0)), bm.verts.new((x, y, height))))
    for (a0, a1), (b0, b1) in itertools.pairwise(cols):
        bm.faces.new((a0, b0, b1, a1))
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    obj.data.materials.append(mat)
    return link_obj(obj)


# ---- materials -------------------------------------------------------------
# Light: a warm, pale hall with a pale lacquered runway; Dark: a black box with black lacquer,
# lit only by the spots' pools and a faint glow from backstage.
if DARK:
    LACQUER = (0.03, 0.028, 0.027)
    WALL = (0.022, 0.02, 0.019)
    FLOOR = (0.016, 0.016, 0.017)
    CEIL = (0.008, 0.008, 0.008)
    DRAPE = (0.02, 0.018, 0.018)
else:
    LACQUER = (0.42, 0.39, 0.36)
    WALL = (0.34, 0.29, 0.24)
    FLOOR = (0.22, 0.2, 0.19)
    CEIL = (0.16, 0.15, 0.14)
    DRAPE = (0.55, 0.49, 0.42)

lacquer = lacquer_material(LACQUER)
# the edge lines: warm, dim diffusers set into the lacquer, softer than the pools they frame
edge_mat = emission("edge", (1.0, 0.78, 0.56) if DARK else (1.0, 0.86, 0.72), 0.22 if DARK else 0.6)
wall_mat, wbsdf = principled("wall", WALL, 0.55)
noise_chain(wall_mat, wbsdf, 3.0, 0.4, 0.75, 0.02)
slat_mat, sbsdf = principled("slat", tuple(c * 0.85 for c in WALL), 0.42)
noise_chain(slat_mat, sbsdf, 60.0, 0.3, 0.65, 0.05)
floor_mat, fbsdf = principled("floor", FLOOR, 0.45)
black_mat, _ = principled("black", (0.012, 0.012, 0.012), 0.5, Metallic=0.6)
ceil_mat, _ = principled("ceil", CEIL, 0.9)
chair_mat, _ = principled("chair", (0.035, 0.035, 0.04), 0.4, Metallic=0.2)
riser_mat, _ = principled("riser", FLOOR, 0.7)
drape_mat, dbsdf = principled("drape", DRAPE, 0.85, Sheen_Weight=0.6, Sheen_Roughness=0.5)
noise_chain(drape_mat, dbsdf, 40.0, 0.75, 0.95, 0.03)
lamp_mat = emission("lamp", (1.0, 0.88, 0.72), 22)
led_mat = emission("led", (1.0, 0.86, 0.7), 0.5 if DARK else 1.4)

# ---- runway ----------------------------------------------------------------
# it runs from behind the camera into the doorway; the seating stops at RUNWAY_END
runway = box("runway", (RUNWAY_HALF * 2, WALL_Y + 2.0, RISE), (0, (WALL_Y - 2.0) / 2, -RISE / 2), lacquer, bevel=0.01)
for sign in (-1, 1):
    strip = box("edge", (0.02, WALL_Y + 6.0, 0.008), (sign * (RUNWAY_HALF - 0.05), (WALL_Y - 5.0) / 2, 0.001), edge_mat)
    # the strips light the lacquer next to them but never show as hot lines in its gloss
    strip.visible_glossy = False
    box("apron", (0.05, WALL_Y + 2.0, RISE + 0.01), (sign * (RUNWAY_HALF + 0.025), (WALL_Y - 2.0) / 2, -RISE / 2), black_mat)

# audience floor and risers: four rows a side, as a show seats them
floor = box("floor", (60, 60, 0.05), (0, 18, -RISE - 0.025), floor_mat)
ROWS = 4
ROW_PITCH = 0.95
FIRST_X = RUNWAY_HALF + 1.15
RISER_STEP = 0.3
SIDE_X = FIRST_X + ROW_PITCH * ROWS + 1.0
for sign in (-1, 1):
    for k in range(ROWS):
        z_top = -RISE + RISER_STEP * k
        box("riser", (ROW_PITCH, RUNWAY_END + 4.0, z_top + RISE), (sign * (FIRST_X + ROW_PITCH * k + 0.1), RUNWAY_END / 2 - 1.5, (z_top - RISE) / 2), riser_mat)


# ---- audience --------------------------------------------------------------
def seat_mesh():
    """A slim show chair facing +x local: seat, back and four legs."""
    mesh = bpy.data.meshes.new("seat")
    bm = bmesh.new()

    def add_box(size, loc):
        r = bmesh.ops.create_cube(bm, size=1.0, calc_uvs=True)
        for v in r["verts"]:
            v.co.x = v.co.x * size[0] + loc[0]
            v.co.y = v.co.y * size[1] + loc[1]
            v.co.z = v.co.z * size[2] + loc[2]

    add_box((0.42, 0.42, 0.03), (0, 0, 0.46))
    add_box((0.03, 0.4, 0.42), (-0.2, 0, 0.7))
    for dx in (-0.18, 0.18):
        for dy in (-0.18, 0.18):
            add_box((0.022, 0.022, 0.46), (dx, dy, 0.23))
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(chair_mat)
    return mesh


SEAT = seat_mesh()
SEAT_PITCH = 0.6
crowd = None if NO_AUDIENCE else audience.Audience(ROCKETBOX, rng, DARK, strict=not ALLOW_MISSING)
POSE_NAMES = list(audience.POSE_WEIGHTS)
POSE_W = [audience.POSE_WEIGHTS[n] for n in POSE_NAMES]


def gaze(seat, seat_yaw, row):
    """Head turn (degrees to the left) and tilt (down) from a seat to where she walks."""
    head = Vector(seat) + Vector((0, 0, 1.3))
    roll = rng.random()
    if roll < 0.74:
        target = Vector((0, WATCH_Y + rng.uniform(-1.2, 1.2), WATCH_Z))
    elif roll < 0.86:
        target = Vector((0, head.y + rng.uniform(-0.8, 0.8), 0.9))
    else:
        target = Vector((0, rng.uniform(0.0, 3.0), 1.2))
    to = target - head
    facing = math.atan2(math.sin(seat_yaw), math.cos(seat_yaw))
    yaw = math.degrees(math.atan2(to.y, to.x) - facing)
    yaw = (yaw + 180) % 360 - 180
    yaw = max(-72, min(72, yaw))
    pitch = -math.degrees(math.atan2(to.z, math.hypot(to.x, to.y)))
    return round(yaw / 8.0) * 8, round(pitch / 4.0) * 4


people = 0
if crowd:
    rows_avatars = {}
    for sign in (-1, 1):
        for k in range(ROWS):
            x = sign * (FIRST_X + ROW_PITCH * k - 0.1)
            z = -RISE + RISER_STEP * k + 0.05
            y = 3.6 + rng.uniform(0, SEAT_PITCH)
            recent = []
            while y < RUNWAY_END + 1.2:
                seat_yaw = (math.pi if sign > 0 else 0) + rng.uniform(-0.1, 0.1)
                pos = (x + rng.uniform(-0.04, 0.04), y + rng.uniform(-0.03, 0.03), z)
                obj = bpy.data.objects.new("seat", SEAT)
                obj.location = pos
                obj.rotation_euler = (0, 0, seat_yaw)
                link_obj(obj)
                if rng.random() > 0.07:
                    front = rows_avatars.get((sign, k - 1, round(y / SEAT_PITCH)))
                    choices = [a for a in crowd.avatars if a not in recent and a != front]
                    avatar = rng.choice(choices)
                    recent = (recent + [avatar])[-3:]
                    rows_avatars[(sign, k, round(y / SEAT_PITCH))] = avatar
                    pose = rng.choices(POSE_NAMES, POSE_W)[0]
                    yaw, pitch = gaze(pos, seat_yaw, k)
                    crowd.seat(avatar, pose, yaw, pitch, pos, seat_yaw, scene.collection, glasses=rng.random() < 0.22)
                    people += 1
                y += SEAT_PITCH * rng.uniform(0.98, 1.1)
    print("audience", people, "people from", len(crowd.bakes), "bakes")

# ---- back wall and the backstage doorway -----------------------------------
WALL_H = 9.5
DOOR_W, DOOR_H = 3.4, 4.8
for sign in (-1, 1):
    half = (SIDE_X + 0.4 - DOOR_W / 2) / 2
    box("wall", (SIDE_X + 0.4 - DOOR_W / 2, 0.4, WALL_H + RISE), (sign * (DOOR_W / 2 + half), WALL_Y + 0.5, (WALL_H - RISE) / 2), wall_mat)
box("wall_top", (DOOR_W, 0.4, WALL_H - DOOR_H), (0, WALL_Y + 0.5, DOOR_H + (WALL_H - DOOR_H) / 2), wall_mat)
slat_x = -SIDE_X
while slat_x < SIDE_X:
    if abs(slat_x) > DOOR_W / 2 + 0.1:
        box("slat", (0.16, 0.34, WALL_H + RISE), (slat_x, WALL_Y + 0.15, (WALL_H - RISE) / 2), slat_mat, bevel=0.01)
    slat_x += 0.38
box("header", (DOOR_W + 1.0, 0.5, WALL_H - DOOR_H), (0, WALL_Y + 0.1, DOOR_H + (WALL_H - DOOR_H) / 2), wall_mat)
for sign in (-1, 1):
    box("jamb", (0.16, 0.6, DOOR_H), (sign * (DOOR_W / 2 + 0.08), WALL_Y + 0.15, DOOR_H / 2), black_mat)
# backstage: a passage with its own lacquer floor, black walls and ceiling, a hanging drape at the
# back lit from above so it falls off towards the floor, and a little haze that the light hangs in
PASSAGE = 4.6
box("passage_floor", (DOOR_W + 0.4, PASSAGE + 0.6, 0.1), (0, WALL_Y + PASSAGE / 2 + 0.2, -0.05), lacquer)
box("passage_ceil", (DOOR_W + 0.4, PASSAGE + 0.6, 0.1), (0, WALL_Y + PASSAGE / 2 + 0.2, DOOR_H + 0.05), ceil_mat)
for sign in (-1, 1):
    box("passage_wall", (0.1, PASSAGE + 0.4, DOOR_H), (sign * (DOOR_W / 2 + 0.05), WALL_Y + PASSAGE / 2 + 0.3, DOOR_H / 2), black_mat)
curtain("backdrop", DOOR_W + 0.3, DOOR_H, (0, WALL_Y + PASSAGE - 0.2, 0), drape_mat)
box("passage_back", (DOOR_W + 0.4, 0.1, DOOR_H + 0.2), (0, WALL_Y + PASSAGE + 0.15, DOOR_H / 2), black_mat)
haze_mat = bpy.data.materials.new("backstage_haze")
haze_mat.use_nodes = True
hn = haze_mat.node_tree.nodes
hn.remove(hn["Principled BSDF"])
vs = hn.new("ShaderNodeVolumeScatter")
vs.inputs["Density"].default_value = 0.05 if DARK else 0.035
vs.inputs["Anisotropy"].default_value = 0.3
haze_mat.node_tree.links.new(vs.outputs[0], hn["Material Output"].inputs["Volume"])
haze_box = box("backstage_air", (DOOR_W, PASSAGE - 0.3, DOOR_H - 0.05), (0, WALL_Y + PASSAGE / 2 + 0.05, DOOR_H / 2), haze_mat)
# the strip over the door, kept out of the lacquer's gloss, where it lay as faint bars at the frame's foot
box("led_head", (DOOR_W + 6, 0.05, 0.06), (0, WALL_Y - 0.05, DOOR_H + 0.7), led_mat).visible_glossy = False
# side walls and ceiling
for sign in (-1, 1):
    box("side", (0.4, 60, WALL_H + RISE), (sign * (SIDE_X + 0.2), 9, (WALL_H - RISE) / 2), wall_mat)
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
spot_lights = []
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
        data.color = tuple(SPOTS["color"])
        obj = link_obj(bpy.data.objects.new("spot", data))
        obj.location = loc
        obj.rotation_euler = (target - loc).to_track_quat("-Z", "Y").to_euler()
        spot_lights.append(obj)
        # the can: a short cylinder with a glowing lens, facing the same way; the lens is kept
        # out of the lacquer's gloss, where it would sit as a stray blob at the frame's foot
        aim = (target - loc).normalized()
        bpy.ops.mesh.primitive_cylinder_add(radius=0.1, depth=0.3, location=loc - aim * 0.16, rotation=obj.rotation_euler)
        can = bpy.context.active_object
        can.visible_shadow = False
        can.data.materials.append(black_mat)
        bpy.ops.mesh.primitive_circle_add(radius=0.085, fill_type="NGON", location=loc, rotation=obj.rotation_euler)
        lens = bpy.context.active_object
        lens.location = loc - aim * 0.005
        lens.visible_shadow = False
        lens.visible_glossy = False
        lens.data.materials.append(lamp_mat)
        if i == len(SPOTS["ys"]) - 1:
            # the far row's lamps mirror in the lacquer right at the frame's foot, as stray blobs
            obj.visible_glossy = False


def area(name, loc, size, energy, color, rot=(0, 0, 0), shape="RECTANGLE"):
    data = bpy.data.lights.new(name, "AREA")
    data.energy = energy
    data.shape = shape
    data.size = size[0]
    data.size_y = size[1]
    data.color = color
    obj = link_obj(bpy.data.objects.new(name, data))
    obj.location = loc
    obj.rotation_euler = rot
    return obj


# soft overhead washes: on the runway (Light only: a pale hall lit evenly, so she is never burnt
# walking into a spot) and on the audience, so the dark is not black
if not DARK:
    wash = area("runway_wash", (0, 8, WALL_H - 0.5), (3.0, 20), 900, (1.0, 0.92, 0.82), shape="ELLIPSE")
    wash.visible_glossy = False
for sign in (-1, 1):
    cw = area("crowd_wash", (sign * (FIRST_X + 1.5), 9, WALL_H - 0.5), (3, 20), 2.5 if DARK else 26, (0.84, 0.87, 1.0), shape="ELLIPSE")
    cw.visible_glossy = False
door = area("door_wash", (0, WALL_Y - 3, 5.0), (8, 2), 4 if DARK else 260, (1.0, 0.86, 0.72), rot=(math.radians(-70), 0, 0), shape="ELLIPSE")
door.visible_glossy = False
# backstage light: a soft source over the drape, so it falls off towards the floor and the door
# (kept out of the lacquer's gloss, where it showed as a hard bright card on the near runway)
backstage = area("passage_light", (0, WALL_Y + PASSAGE - 0.9, DOOR_H - 0.06), (DOOR_W - 0.6, 0.8), 14 if DARK else 380, (1.0, 0.84, 0.66))
backstage.visible_glossy = False
# the front light behind the camera that keys a model walking out; never seen in the gloss
FRONT = RIG["front"]
front = area("front", (0, FRONT["y"], FRONT["z"]), FRONT["size"], FRONT["watts"][MODE], tuple(FRONT["color"]), shape="ELLIPSE")
front.rotation_euler = (Vector(FRONT["aim"]) - front.location).to_track_quat("-Z", "Y").to_euler()
front.visible_glossy = False

# ---- world: faint ambient, and haze ----------------------------------------
world = bpy.data.worlds.new("world")
world.use_nodes = True
scene.world = world
wn, wl = world.node_tree.nodes, world.node_tree.links
bg = wn["Background"]
bg.inputs["Color"].default_value = (0.5, 0.52, 0.6, 1) if DARK else (0.9, 0.85, 0.8, 1)
bg.inputs["Strength"].default_value = 0.0003 if DARK else 0.012
haze = wn.new("ShaderNodeVolumeScatter")
haze.inputs["Density"].default_value = 0.0016 if DARK else 0.0012
haze.inputs["Anisotropy"].default_value = 0.45
haze.inputs["Color"].default_value = (1, 0.96, 0.92, 1)
wl.new(haze.outputs["Volume"], wn["World Output"].inputs["Volume"])

# ---- camera ----------------------------------------------------------------
cam_data = bpy.data.cameras.new("cam")
cam = link_obj(bpy.data.objects.new("cam", cam_data))
scene.camera = cam
if ENV:
    # the venue as she sees it from the middle of her walk: the spots are hers to add
    cam_data.type = "PANO"
    cam_data.panorama_type = "EQUIRECTANGULAR"
    cam.location = ENV_AT
    # the image's centre looks across to +x, which three.js's equirectangular mapping expects
    cam.rotation_euler = (math.radians(90), 0, math.radians(-90))
    for spot in [*spot_lights, front]:
        spot.hide_render = True
    for light in bpy.data.objects:
        if light.type == "LIGHT" and light.data.type == "AREA":
            light.visible_camera = True
    PLATE_W, PLATE_H = 512, 256
elif SEATS:
    # a close look along the right-hand front rows, as the card shows them
    cam_data.sensor_fit = "VERTICAL"
    cam_data.angle = math.radians(14)
    cam.location = (0.6, 4.2, 1.35)
    cam.rotation_euler = (Vector((3.0, 10.0, 0.2)) - Vector(cam.location)).to_track_quat("-Z", "Y").to_euler()
    PLATE_W, PLATE_H = 1400, 900
else:
    cam_data.sensor_fit = "VERTICAL"
    cam_data.angle = math.radians(CAM_FOV)
    cam_data.shift_y = CAM_SHIFT_Y
    cam_data.clip_start = 0.1
    cam_data.clip_end = 200
    cam_data.dof.use_dof = True
    # focused where she walks (12 m to 5 m); the front rows the frame shows stay sharp, the far
    # rows only a little soft, as a photographer at the runway's end sees them
    cam_data.dof.focus_distance = 8.0
    cam_data.dof.aperture_fstop = 4.0
    cam.location = (0, 0, CAM_HEIGHT)
    cam.rotation_euler = (math.radians(90), 0, 0)

# ---- render ----------------------------------------------------------------
scene.render.engine = "CYCLES"
scene.render.resolution_x = PLATE_W
scene.render.resolution_y = PLATE_H
scene.render.resolution_percentage = 100
if ENV:
    scene.render.image_settings.file_format = "HDR"
else:
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_depth = "8"
scene.render.dither_intensity = 1.0
scene.render.filepath = OUT
c = scene.cycles
c.samples = 128 if ENV else SAMPLES
c.use_denoising = True
c.denoiser = "OPENIMAGEDENOISE"
c.max_bounces = 6
c.glossy_bounces = 4
c.transmission_bounces = 4
c.transparent_max_bounces = 16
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
# denoise on the GPU too: a CPU denoise of the full plate spikes the RAM a shared machine has left
c.denoising_use_gpu = bool(GPU_KIND)
c.use_auto_tile = True
c.tile_size = 256
scene.view_settings.view_transform = "AgX"
scene.view_settings.exposure = RIG["exposure"][MODE]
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
