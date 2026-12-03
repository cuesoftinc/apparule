"""Studio scene for the photoreal renders: seamless backdrop, CC0 HDRI, 85 mm camera with mild depth of field, AgX, denoising.

Runs under bpy (Blender 5.x). Coordinates are Blender's (Z up, the body facing -Y).
"""

from __future__ import annotations

import math

import bpy
from mathutils import Vector


def configure_render(samples: int, width: int, height: int, exposure: float) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    cycles = scene.cycles
    cycles.samples = samples
    cycles.use_adaptive_sampling = True
    cycles.adaptive_threshold = 0.01
    cycles.use_denoising = True
    cycles.denoiser = "OPENIMAGEDENOISE"
    cycles.max_bounces = 12
    cycles.diffuse_bounces = 6
    cycles.glossy_bounces = 6
    cycles.transmission_bounces = 12
    cycles.transparent_max_bounces = 16
    cycles.sample_clamp_indirect = 8.0
    cycles.blur_glossy = 0.4
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for device in prefs.devices:
            device.use = device.type == "METAL"
        cycles.device = "GPU"
    except Exception:  # noqa: BLE001 - CPU fallback
        cycles.device = "CPU"
    scene.render.resolution_x, scene.render.resolution_y = width, height
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.image_settings.color_depth = "8"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Base Contrast"
    scene.view_settings.exposure = exposure
    scene.display_settings.display_device = "sRGB"


def add_world(hdri: str, rotation_deg: float, strength: float) -> None:
    scene = bpy.context.scene
    world = bpy.data.worlds.new("studio")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    coord = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Rotation"].default_value[2] = math.radians(rotation_deg)
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    env.image = bpy.data.images.load(hdri)
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = strength
    out = nt.nodes.new("ShaderNodeOutputWorld")
    nt.links.new(coord.outputs["Generated"], mapping.inputs["Vector"])
    nt.links.new(mapping.outputs["Vector"], env.inputs["Vector"])
    nt.links.new(env.outputs["Color"], bg.inputs["Color"])
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])


def add_backdrop(floor_z: float, back_y: float = 1.9, radius: float = 1.1, width: float = 7.0, height: float = 5.0) -> bpy.types.Object:
    """A seamless paper cove: floor running to the back, curving up into the wall."""
    import bmesh

    mesh = bpy.data.meshes.new("backdrop")
    bm = bmesh.new()
    profile: list[tuple[float, float]] = [(-7.0, 0.0), (back_y - radius, 0.0)]
    steps = 24
    for i in range(1, steps + 1):
        a = (math.pi / 2) * i / steps
        profile.append((back_y - radius + radius * math.sin(a), radius - radius * math.cos(a)))
    profile.append((back_y, height))
    rows = []
    for y, z in profile:
        rows.append([bm.verts.new((x, y, floor_z + z)) for x in (-width, width)])
    for a, b in zip(rows, rows[1:], strict=False):
        bm.faces.new((a[0], a[1], b[1], b[0]))
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("backdrop", mesh)
    bpy.context.scene.collection.objects.link(obj)
    for poly in mesh.polygons:
        poly.use_smooth = True
    mat = bpy.data.materials.new("paper")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.36, 0.355, 0.35, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.92
    bsdf.inputs["Specular IOR Level"].default_value = 0.15
    obj.data.materials.append(mat)
    return obj


def add_camera(lens: float = 85.0) -> bpy.types.Object:
    data = bpy.data.cameras.new("camera")
    data.lens = lens
    data.sensor_fit = "VERTICAL"
    data.sensor_height = 36.0
    data.dof.use_dof = True
    cam = bpy.data.objects.new("camera", data)
    bpy.context.scene.collection.objects.link(cam)
    bpy.context.scene.camera = cam
    return cam


def aim_camera(cam: bpy.types.Object, target: Vector, distance: float, fstop: float, focus: Vector | None = None, height_offset: float = 0.0) -> None:
    cam.location = Vector((target.x, target.y - distance, target.z + height_offset))
    direction = target - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    cam.data.dof.focus_distance = ((focus or target) - cam.location).length
    cam.data.dof.aperture_fstop = fstop


def add_studio_lights(target: Vector, scale: float = 1.0) -> list[bpy.types.Object]:
    """A soft key from the front left, a fill from the right and a rim from behind: photographer lighting that stays fixed while the body turns."""
    lights = []
    specs = [
        ("key", (-2.0, -2.2, target.z + 0.9), 1.4, 260.0 * scale, (1.0, 0.985, 0.97)),
        ("fill", (2.6, -2.0, target.z - 0.2), 2.4, 40.0 * scale, (0.92, 0.95, 1.0)),
        ("rim", (1.8, 1.6, target.z + 0.8), 1.0, 220.0 * scale, (1.0, 0.98, 0.95)),
    ]
    for name, loc, size, power, colour in specs:
        data = bpy.data.lights.new(name, "AREA")
        data.shape = "DISK"
        data.size = size
        data.energy = power
        data.color = colour
        obj = bpy.data.objects.new(name, data)
        bpy.context.scene.collection.objects.link(obj)
        obj.location = Vector(loc)
        direction = Vector((0.0, 0.0, target.z)) - obj.location
        obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        lights.append(obj)
    return lights
