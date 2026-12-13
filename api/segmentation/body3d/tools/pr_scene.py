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
    cycles.adaptive_threshold = 0.005
    cycles.use_denoising = True
    cycles.denoiser = "OPENIMAGEDENOISE"
    cycles.max_bounces = 12
    cycles.diffuse_bounces = 6
    cycles.glossy_bounces = 6
    cycles.transmission_bounces = 12
    cycles.transparent_max_bounces = 16
    cycles.sample_clamp_indirect = 8.0
    cycles.blur_glossy = 0.4
    import os

    try:
        if os.environ.get("BODY3D_DEVICE", "").lower() == "cpu":
            raise RuntimeError("cpu requested")
        prefs = bpy.context.preferences.addons["cycles"].preferences
        # Metal on the Mac, OptiX or CUDA on homebox's NVIDIA card (C90).
        for kind in ("METAL", "OPTIX", "CUDA"):
            try:
                prefs.compute_device_type = kind
            except TypeError:
                continue
            prefs.get_devices()
            if any(d.type == kind for d in prefs.devices):
                break
        else:
            raise RuntimeError("no gpu")
        for device in prefs.devices:
            device.use = device.type == kind
        print("BODY3D_DEVICE", kind, [d.name for d in prefs.devices if d.use], flush=True)
        cycles.device = "GPU"
    except Exception:  # noqa: BLE001 - CPU only when asked for with BODY3D_DEVICE=cpu
        if os.environ.get("BODY3D_DEVICE", "").lower() != "cpu":
            raise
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


def add_backdrop(
    floor_z: float, back_y: float = 1.9, radius: float = 1.1, width: float = 16.0, height: float = 5.0, colour: tuple[float, float, float] = (0.42, 0.405, 0.39)
) -> bpy.types.Object:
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
    bsdf.inputs["Base Color"].default_value = (*colour, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.78
    bsdf.inputs["Specular IOR Level"].default_value = 0.25
    # paper tooth: a faint fine bump so the sweep is a surface, not a flat fill
    nt = mat.node_tree
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 900.0
    noise.inputs["Detail"].default_value = 6.0
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.08
    bump.inputs["Distance"].default_value = 0.0004
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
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


def add_studio_lights(target: Vector, scale: float = 1.0, portrait: bool = False) -> list[bpy.types.Object]:
    """A soft key from the front left, a fill from the right and a rim from behind: photographer lighting that stays fixed while the body turns."""
    lights = []
    if portrait:
        # close, large softboxes: the soft wrap a portrait photographer uses, so no hard nose shadow crosses the cheek
        specs = [
            ("key", (-1.0, -1.7, target.z + 0.5), 0.55, 70.0 * scale, (1.0, 0.985, 0.97)),
            ("fill", (1.5, -1.6, target.z + 0.05), 1.0, 45.0 * scale, (0.94, 0.96, 1.0)),
            ("rim", (1.4, 1.0, target.z + 0.5), 0.9, 180.0 * scale, (1.0, 0.98, 0.95)),
            ("under", (0.0, -1.2, target.z - 0.5), 1.6, 18.0 * scale, (1.0, 0.97, 0.94)),
        ]
    else:
        specs = [
            ("key", (-2.1, -2.3, target.z + 0.8), 1.8, 330.0 * scale, (1.0, 0.985, 0.97)),
            ("fill", (2.6, -2.0, target.z - 0.2), 2.8, 45.0 * scale, (0.92, 0.95, 1.0)),
            ("rim", (1.8, 1.6, target.z + 0.8), 1.0, 220.0 * scale, (1.0, 0.98, 0.95)),
            ("under", (0.0, -2.2, target.z - 0.8), 2.4, 30.0 * scale, (1.0, 0.97, 0.94)),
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


def finish_image(path: str, vignette: float = 0.18, grain: float = 0.012, seed: int = 3) -> None:
    """Photographic finish on a saved PNG: a gentle vignette and sensor grain (stronger in the shadows), so the render stops looking synthetic-clean."""
    import numpy as np

    image = bpy.data.images.load(path, check_existing=False)
    w, h = image.size
    px = np.empty(w * h * 4, dtype=np.float32)
    image.pixels.foreach_get(px)
    px = px.reshape(h, w, 4)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    r2 = ((xx / w - 0.5) ** 2 + (yy / h - 0.5) ** 2) * 2.0
    px[..., :3] *= (1.0 - vignette * np.clip(r2, 0.0, 1.0) ** 1.4)[..., None]
    rng = np.random.default_rng(seed)
    luma = px[..., :3].mean(axis=-1, keepdims=True)
    noise = rng.normal(size=(h, w, 1)).astype(np.float32) * grain * (1.15 - 0.8 * luma)
    px[..., :3] = np.clip(px[..., :3] + noise, 0.0, 1.0)
    image.pixels.foreach_set(px.reshape(-1))
    image.file_format = "PNG"
    image.filepath_raw = path
    image.save()
    bpy.data.images.remove(image)


def make_world_neutral() -> None:
    """A uniform white world and the plain sRGB transform: the render then shows albedo times one even light, which is what a photo's skin colour is compared with."""
    world = bpy.context.scene.world
    nodes, links = world.node_tree.nodes, world.node_tree.links
    background = next(n for n in nodes if n.type == "BACKGROUND")
    for link in list(background.inputs["Color"].links):
        links.remove(link)
    background.inputs["Color"].default_value = (1.0, 1.0, 1.0, 1.0)
    background.inputs["Strength"].default_value = 1.0
    bpy.context.scene.view_settings.view_transform = "Standard"
    bpy.context.scene.view_settings.look = "None"
