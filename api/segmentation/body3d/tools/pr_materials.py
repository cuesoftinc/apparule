"""Cycles materials and objects for the photoreal renders: skin, eyes, hair curves, brows, lashes, cloth.

Runs under bpy (Blender 5.x).
"""

from __future__ import annotations

import bpy
import numpy as np
from mathutils import Vector

# Melanin, redness, tint, roughness for the Principled Hair BSDF, per hair colour name.
HAIR_LOOK: dict[str, dict] = {
    "black": {"melanin": 0.97, "redness": 0.35, "tint": (1.0, 1.0, 1.0), "roughness": 0.30},
    "dark_brown": {"melanin": 0.82, "redness": 0.7, "tint": (1.0, 1.0, 1.0), "roughness": 0.28},
    "brown": {"melanin": 0.58, "redness": 1.0, "tint": (1.0, 0.97, 0.94), "roughness": 0.27},
    "auburn": {"melanin": 0.36, "redness": 1.0, "tint": (1.0, 0.82, 0.72), "roughness": 0.26},
    "blonde": {"melanin": 0.16, "redness": 0.55, "tint": (1.0, 0.98, 0.94), "roughness": 0.26},
    "grey": {"melanin": 0.03, "redness": 0.5, "tint": (0.85, 0.86, 0.88), "roughness": 0.30},
}

# Skin scatter: mean free path scale in metres by tone (melanin absorbs and shortens it) and the sheen of vellus hair.
SSS_SCALE = {
    "very_light": 0.0042,
    "light": 0.0040,
    "light_medium": 0.0036,
    "medium": 0.0032,
    "medium_deep": 0.0028,
    "deep": 0.0024,
    "very_deep": 0.0020,
    "ebony": 0.0018,
}


def _nodes(mat: bpy.types.Material):
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    return nt, nt.nodes, nt.links


def _image(nodes, image: bpy.types.Image | None, colorspace: str, location=(0, 0)):
    node = nodes.new("ShaderNodeTexImage")
    node.image = image
    if image is not None:
        image.colorspace_settings.name = colorspace
    node.interpolation = "Cubic"
    node.location = location
    return node


def find_image(name_part: str) -> bpy.types.Image | None:
    for image in bpy.data.images:
        if name_part in image.name:
            return image
    return None


def build_skin(
    mat: bpy.types.Material, tone: str, deep: float, pores: float = 1.0, prefix: str = "skin_", gloss: float = 1.0, ior: float = 1.4, sheen: float = 1.0, soft_sss: bool = False
) -> None:
    """Skin: baked albedo, roughness and normal from the exporter, random-walk subsurface at skin depths, micro pores and fine lines."""
    albedo, orm, normal = find_image(f"{prefix}albedo"), find_image(f"{prefix}occlusion_roughness"), find_image(f"{prefix}normal")
    nt, nodes, links = _nodes(mat)
    out = nodes.new("ShaderNodeOutputMaterial")
    out.location = (1200, 0)
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (900, 0)
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    uv = nodes.new("ShaderNodeTexCoord")
    uv.location = (-900, 0)
    img_a = _image(nodes, albedo, "sRGB", (-600, 300))
    img_o = _image(nodes, orm, "Non-Color", (-600, 0))
    img_n = _image(nodes, normal, "Non-Color", (-600, -300))
    for node in (img_a, img_o, img_n):
        links.new(uv.outputs["UV"], node.inputs["Vector"])
    # The baked albedo is smooth; real skin is not. Object-space tonal drift (warm and cool patches), sun spots and moles are
    # laid over it, subtler on deep skin where the pigment hides them.
    obj0 = nodes.new("ShaderNodeTexCoord")
    obj0.location = (-1100, 700)
    drift = nodes.new("ShaderNodeTexNoise")
    drift.location = (-900, 700)
    drift.inputs["Scale"].default_value = 7.0
    drift.inputs["Detail"].default_value = 4.0
    drift.inputs["Roughness"].default_value = 0.55
    links.new(obj0.outputs["Object"], drift.inputs["Vector"])
    drift_ramp = nodes.new("ShaderNodeValToRGB")
    drift_ramp.location = (-650, 700)
    amp = 0.085 - 0.04 * deep
    drift_ramp.color_ramp.elements[0].position = 0.30
    drift_ramp.color_ramp.elements[0].color = (1.0 - 0.7 * amp, 1.0 + 0.1 * amp, 1.0 + 0.9 * amp, 1.0)
    drift_ramp.color_ramp.elements[1].position = 0.70
    drift_ramp.color_ramp.elements[1].color = (1.0 + 0.9 * amp, 1.0 - 0.4 * amp, 1.0 - 1.0 * amp, 1.0)
    links.new(drift.outputs["Fac"], drift_ramp.inputs["Fac"])
    fine_tone = nodes.new("ShaderNodeTexNoise")
    fine_tone.location = (-900, 500)
    fine_tone.inputs["Scale"].default_value = 160.0
    fine_tone.inputs["Detail"].default_value = 5.0
    links.new(obj0.outputs["Object"], fine_tone.inputs["Vector"])
    fine_ramp = nodes.new("ShaderNodeMapRange")
    fine_ramp.location = (-650, 500)
    fine_ramp.inputs["From Min"].default_value = 0.2
    fine_ramp.inputs["From Max"].default_value = 0.8
    fine_ramp.inputs["To Min"].default_value = 1.0 - 0.07
    fine_ramp.inputs["To Max"].default_value = 1.0 + 0.05
    links.new(fine_tone.outputs["Fac"], fine_ramp.inputs["Value"])
    spots = nodes.new("ShaderNodeTexNoise")
    spots.location = (-900, 300)
    spots.inputs["Scale"].default_value = 260.0
    spots.inputs["Detail"].default_value = 1.0
    links.new(obj0.outputs["Object"], spots.inputs["Vector"])
    spot_mask = nodes.new("ShaderNodeMapRange")
    spot_mask.location = (-650, 300)
    spot_mask.inputs["From Min"].default_value = 0.66
    spot_mask.inputs["From Max"].default_value = 0.76
    spot_mask.inputs["To Min"].default_value = 1.0
    spot_mask.inputs["To Max"].default_value = 1.0 - (0.11 - 0.06 * deep)
    links.new(spots.outputs["Fac"], spot_mask.inputs["Value"])
    mul1 = nodes.new("ShaderNodeMix")
    mul1.data_type = "RGBA"
    mul1.blend_type = "MULTIPLY"
    mul1.location = (-420, 600)
    mul1.inputs["Factor"].default_value = 1.0
    links.new(img_a.outputs["Color"], mul1.inputs[6])
    links.new(drift_ramp.outputs["Color"], mul1.inputs[7])
    scalar = nodes.new("ShaderNodeMath")
    scalar.operation = "MULTIPLY"
    scalar.location = (-420, 420)
    links.new(fine_ramp.outputs["Result"], scalar.inputs[0])
    links.new(spot_mask.outputs["Result"], scalar.inputs[1])
    mul2 = nodes.new("ShaderNodeMix")
    mul2.data_type = "RGBA"
    mul2.blend_type = "MULTIPLY"
    mul2.location = (-200, 560)
    mul2.inputs["Factor"].default_value = 1.0
    links.new(mul1.outputs[2], mul2.inputs[6])
    links.new(scalar.outputs["Value"], mul2.inputs[7])
    sat = nodes.new("ShaderNodeHueSaturation")
    sat.location = (50, 560)
    sat.inputs["Saturation"].default_value = 1.0 + 0.32 * (1.0 - deep) ** 2
    sat.inputs["Value"].default_value = 1.0 - 0.07 * (1.0 - deep) ** 2
    links.new(mul2.outputs[2], sat.inputs["Color"])
    links.new(sat.outputs["Color"], bsdf.inputs["Base Color"])

    split = nodes.new("ShaderNodeSeparateColor")
    split.location = (-300, 0)
    links.new(img_o.outputs["Color"], split.inputs["Color"])
    rough = nodes.new("ShaderNodeMapRange")
    rough.location = (-100, 0)
    rough.inputs["From Min"].default_value = 0.25
    rough.inputs["From Max"].default_value = 0.9
    rough.inputs["To Min"].default_value = 0.40
    rough.inputs["To Max"].default_value = 0.66
    links.new(split.outputs["Green"], rough.inputs["Value"])

    # Roughness breathes with a low-frequency noise so the shine is never uniform.
    obj = nodes.new("ShaderNodeTexCoord")
    obj.location = (-900, -600)
    breathe = nodes.new("ShaderNodeTexNoise")
    breathe.location = (-600, -600)
    breathe.inputs["Scale"].default_value = 14.0
    breathe.inputs["Detail"].default_value = 3.0
    links.new(obj.outputs["Object"], breathe.inputs["Vector"])
    # roughness = baked + 0.16 * (noise - 0.5), so the mean stays on the baked value
    centred = nodes.new("ShaderNodeMath")
    centred.operation = "SUBTRACT"
    centred.inputs[1].default_value = 0.5
    centred.location = (-300, -600)
    links.new(breathe.outputs["Fac"], centred.inputs[0])
    mix_r = nodes.new("ShaderNodeMath")
    mix_r.operation = "MULTIPLY_ADD"
    mix_r.location = (100, 0)
    mix_r.inputs[1].default_value = 0.16
    links.new(centred.outputs["Value"], mix_r.inputs[0])
    links.new(rough.outputs["Result"], mix_r.inputs[2])
    links.new(mix_r.outputs["Value"], bsdf.inputs["Roughness"])

    nmap = nodes.new("ShaderNodeNormalMap")
    nmap.location = (-300, -300)
    nmap.inputs["Strength"].default_value = 1.0
    links.new(img_n.outputs["Color"], nmap.inputs["Color"])

    # Pores: cell pits from Voronoi, finer grain and long fine lines from noise, all in object space (metres).
    vor = nodes.new("ShaderNodeTexVoronoi")
    vor.location = (-300, -700)
    vor.feature = "F1"
    vor.distance = "EUCLIDEAN"
    vor.inputs["Scale"].default_value = 2300.0
    vor.inputs["Randomness"].default_value = 1.0
    links.new(obj.outputs["Object"], vor.inputs["Vector"])
    pit = nodes.new("ShaderNodeMapRange")
    pit.location = (-100, -700)
    pit.inputs["From Min"].default_value = 0.0
    pit.inputs["From Max"].default_value = 0.5
    pit.inputs["To Min"].default_value = 0.0
    pit.inputs["To Max"].default_value = 1.0
    links.new(vor.outputs["Distance"], pit.inputs["Value"])
    grain = nodes.new("ShaderNodeTexNoise")
    grain.location = (-300, -950)
    grain.inputs["Scale"].default_value = 5200.0
    grain.inputs["Detail"].default_value = 2.0
    grain.inputs["Roughness"].default_value = 0.6
    links.new(obj.outputs["Object"], grain.inputs["Vector"])
    height = nodes.new("ShaderNodeMath")
    height.operation = "MULTIPLY_ADD"
    height.location = (100, -800)
    height.inputs[1].default_value = 0.45
    links.new(pit.outputs["Result"], height.inputs[0])
    links.new(grain.outputs["Fac"], height.inputs[2])
    bump = nodes.new("ShaderNodeBump")
    bump.location = (500, -400)
    bump.inputs["Strength"].default_value = 0.55 * pores
    bump.inputs["Distance"].default_value = 0.00022
    links.new(height.outputs["Value"], bump.inputs["Height"])
    links.new(nmap.outputs["Normal"], bump.inputs["Normal"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    bsdf.subsurface_method = "RANDOM_WALK_SKIN"
    bsdf.inputs["Subsurface Weight"].default_value = 0.35 if soft_sss else 0.6
    scale = SSS_SCALE.get(tone, 0.003)
    bsdf.inputs["Subsurface Scale"].default_value = scale
    bsdf.inputs["Subsurface Radius"].default_value = (1.0, 0.55, 0.4) if soft_sss else (1.0, 0.36, 0.22)  # a milder, less red scatter keeps deep skin from reading orange
    bsdf.inputs["IOR"].default_value = ior  # a lower value keeps the grazing reflection of the studio backdrop from veiling the head
    bsdf.inputs["Specular IOR Level"].default_value = 0.42 * gloss
    bsdf.inputs["Sheen Weight"].default_value = (0.05 + 0.05 * deep) * sheen
    bsdf.inputs["Sheen Roughness"].default_value = 0.45
    bsdf.inputs["Sheen Tint"].default_value = (1.0, 0.92, 0.88, 1.0)
    # Sebum: a thin glossy film where the baked roughness is low (nose, forehead, chin, lips), mottled so it never reads as plastic.
    coat = nodes.new("ShaderNodeMapRange")
    coat.location = (500, 300)
    coat.inputs["From Min"].default_value = 0.56
    coat.inputs["From Max"].default_value = 0.40
    coat.inputs["To Min"].default_value = 0.0
    coat.inputs["To Max"].default_value = (0.22 + 0.06 * deep) * gloss
    links.new(rough.outputs["Result"], coat.inputs["Value"])
    links.new(coat.outputs["Result"], bsdf.inputs["Coat Weight"])
    bsdf.inputs["Coat Roughness"].default_value = 0.30
    bsdf.inputs["Coat IOR"].default_value = 1.4


def _set(node, name: str, value) -> None:
    sock = node.inputs.get(name)
    if sock is not None:
        sock.default_value = value


def _hair_node(nodes, look: dict, boost: float = 1.0, model: str = "HUANG"):
    node = nodes.new("ShaderNodeBsdfHairPrincipled")
    node.model = model
    node.parametrization = "MELANIN"
    _set(node, "Melanin", look["melanin"])
    _set(node, "Melanin Redness", look["redness"])
    _set(node, "Tint", (*look["tint"], 1.0))
    _set(node, "Roughness", look["roughness"] * boost)
    _set(node, "Radial Roughness", 0.32)
    _set(node, "Coat", 0.0)
    _set(node, "IOR", 1.55)
    _set(node, "Random Color", 0.12)
    _set(node, "Random Roughness", 0.15)
    return node


def build_hair_material(name: str, colour: str, roughness_boost: float = 1.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    nt, nodes, links = _nodes(mat)
    out = nodes.new("ShaderNodeOutputMaterial")
    out.location = (400, 0)
    hair = _hair_node(nodes, HAIR_LOOK.get(colour, HAIR_LOOK["black"]), roughness_boost)
    links.new(hair.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_curves(name: str, points_bl: np.ndarray, radius: np.ndarray, material: bpy.types.Material, parent: bpy.types.Object | None = None) -> bpy.types.Object:
    """Hair curves from (N, K, 3) points already in Blender coordinates."""
    n, k, _ = points_bl.shape
    curves = bpy.data.hair_curves.new(name)
    curves.add_curves([k] * n)
    curves.points.foreach_set("position", points_bl.astype(np.float32).reshape(-1))
    attr = curves.attributes.new("radius", "FLOAT", "POINT")
    attr.data.foreach_set("value", radius.astype(np.float32).reshape(-1))
    try:
        curves.set_types(type="CATMULL_ROM")
    except Exception:  # noqa: BLE001 - keep the default
        pass
    curves.materials.append(material)
    obj = bpy.data.objects.new(name, curves)
    bpy.context.scene.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def gltf_to_blender(points: np.ndarray) -> np.ndarray:
    """glTF (x, y, z) with +Y up and +Z front becomes Blender (x, -z, y)."""
    out = np.empty_like(points)
    out[..., 0] = points[..., 0]
    out[..., 1] = -points[..., 2]
    out[..., 2] = points[..., 1]
    return out


EYE_COLOURS = {
    "brown": ((0.010, 0.004, 0.002), (0.062, 0.026, 0.008)),
    "darkbrown": ((0.005, 0.002, 0.001), (0.028, 0.011, 0.004)),
    "brownlight": ((0.04, 0.018, 0.006), (0.16, 0.08, 0.026)),
    "green": ((0.03, 0.05, 0.02), (0.14, 0.17, 0.05)),
    "bluegreen": ((0.02, 0.06, 0.06), (0.10, 0.20, 0.17)),
    "blue": ((0.02, 0.05, 0.12), (0.10, 0.20, 0.42)),
    "grey": ((0.04, 0.045, 0.05), (0.18, 0.2, 0.22)),
}


def build_eye_materials(colour: str, deep: float, radius: float = 0.012) -> tuple[bpy.types.Material, bpy.types.Material]:
    outer, inner = EYE_COLOURS.get(colour, EYE_COLOURS["brown"])
    ball = bpy.data.materials.new("eyeball")
    nt, nodes, links = _nodes(ball)
    out = nodes.new("ShaderNodeOutputMaterial")
    out.location = (1400, 0)
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (1100, 0)
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    tc = nodes.new("ShaderNodeTexCoord")
    tc.location = (-1200, 0)
    sep = nodes.new("ShaderNodeSeparateXYZ")
    sep.location = (-1000, 0)
    links.new(tc.outputs["Object"], sep.inputs["Vector"])
    # Eye local frame: the pupil axis is -Y. rho is the distance from the axis, theta the angle round it.
    rho_sq = nodes.new("ShaderNodeVectorMath")
    rho_sq.operation = "LENGTH"
    rho_sq.location = (-800, 120)
    xz = nodes.new("ShaderNodeCombineXYZ")
    xz.location = (-900, 120)
    links.new(sep.outputs["X"], xz.inputs["X"])
    links.new(sep.outputs["Z"], xz.inputs["Z"])
    links.new(xz.outputs["Vector"], rho_sq.inputs[0])
    rho_n = nodes.new("ShaderNodeMath")
    rho_n.operation = "MULTIPLY"
    rho_n.inputs[1].default_value = 0.012 / radius
    rho_n.location = (-700, 200)
    links.new(rho_sq.outputs["Value"], rho_n.inputs[0])
    rho = rho_n.outputs["Value"]
    theta = nodes.new("ShaderNodeMath")
    theta.operation = "ARCTAN2"
    theta.location = (-800, -80)
    links.new(sep.outputs["Z"], theta.inputs[0])
    links.new(sep.outputs["X"], theta.inputs[1])
    cos_t = nodes.new("ShaderNodeMath")
    cos_t.operation = "COSINE"
    cos_t.location = (-620, -40)
    sin_t = nodes.new("ShaderNodeMath")
    sin_t.operation = "SINE"
    sin_t.location = (-620, -140)
    links.new(theta.outputs["Value"], cos_t.inputs[0])
    links.new(theta.outputs["Value"], sin_t.inputs[0])
    # Radial fibres: noise that changes fast with angle and slowly with radius.
    fib = nodes.new("ShaderNodeCombineXYZ")
    fib.location = (-420, -60)
    for axis, src, gain in (("X", cos_t, 9.0), ("Y", sin_t, 9.0)):
        mul = nodes.new("ShaderNodeMath")
        mul.operation = "MULTIPLY"
        mul.inputs[1].default_value = gain
        mul.location = (-520, -60 if axis == "X" else -160)
        links.new(src.outputs["Value"], mul.inputs[0])
        links.new(mul.outputs["Value"], fib.inputs[axis])
    rho_s = nodes.new("ShaderNodeMath")
    rho_s.operation = "MULTIPLY"
    rho_s.inputs[1].default_value = 260.0
    rho_s.location = (-520, 60)
    links.new(rho, rho_s.inputs[0])
    links.new(rho_s.outputs["Value"], fib.inputs["Z"])
    fibres = nodes.new("ShaderNodeTexNoise")
    fibres.location = (-250, -60)
    fibres.inputs["Scale"].default_value = 3.0
    fibres.inputs["Detail"].default_value = 4.0
    fibres.inputs["Roughness"].default_value = 0.65
    links.new(fib.outputs["Vector"], fibres.inputs["Vector"])
    # Iris ring weights.
    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.location = (-250, 200)
    # position = rho in metres; the iris spans 0 to ~5.8 mm
    ramp.color_ramp.interpolation = "LINEAR"
    ramp.color_ramp.elements[0].position = 0.0016
    ramp.color_ramp.elements[0].color = (*outer, 1.0)
    ramp.color_ramp.elements[1].position = 0.0052
    ramp.color_ramp.elements[1].color = (*inner, 1.0)
    e = ramp.color_ramp.elements.new(0.0036)
    e.color = (*(np.array(outer) * 0.6 + np.array(inner) * 0.7), 1.0)
    links.new(rho, ramp.inputs["Fac"])
    fib_gain = nodes.new("ShaderNodeMix")
    fib_gain.data_type = "RGBA"
    fib_gain.blend_type = "MULTIPLY"
    fib_gain.location = (0, 150)
    fib_gain.inputs["Factor"].default_value = 0.85
    links.new(ramp.outputs["Color"], fib_gain.inputs[6])
    fib_ramp = nodes.new("ShaderNodeValToRGB")
    fib_ramp.location = (0, -60)
    fib_ramp.color_ramp.elements[0].position = 0.35
    fib_ramp.color_ramp.elements[0].color = (0.35, 0.35, 0.35, 1)
    fib_ramp.color_ramp.elements[1].position = 0.7
    fib_ramp.color_ramp.elements[1].color = (1.5, 1.5, 1.5, 1)
    links.new(fibres.outputs["Fac"], fib_ramp.inputs["Fac"])
    links.new(fib_ramp.outputs["Color"], fib_gain.inputs[7])
    # Limbal ring and pupil.
    limbal = nodes.new("ShaderNodeMapRange")
    limbal.location = (0, -300)
    limbal.inputs["From Min"].default_value = 0.0048
    limbal.inputs["From Max"].default_value = 0.0060
    links.new(rho, limbal.inputs["Value"])
    limbal_mix = nodes.new("ShaderNodeMix")
    limbal_mix.data_type = "RGBA"
    limbal_mix.location = (250, 100)
    limbal_mix.inputs[7].default_value = (0.01, 0.008, 0.007, 1.0)
    links.new(limbal.outputs["Result"], limbal_mix.inputs["Factor"])
    links.new(fib_gain.outputs[2], limbal_mix.inputs[6])
    pupil = nodes.new("ShaderNodeMapRange")
    pupil.location = (0, -450)
    pupil.inputs["From Min"].default_value = 0.0019
    pupil.inputs["From Max"].default_value = 0.0023
    links.new(rho, pupil.inputs["Value"])
    pupil_mix = nodes.new("ShaderNodeMix")
    pupil_mix.data_type = "RGBA"
    pupil_mix.location = (480, 50)
    pupil_mix.inputs[6].default_value = (0.0, 0.0, 0.0, 1.0)
    links.new(pupil.outputs["Result"], pupil_mix.inputs["Factor"])
    links.new(limbal_mix.outputs[2], pupil_mix.inputs[7])
    # Sclera: warm off-white with faint vessels toward the corners, darker at the rim.
    sclera = nodes.new("ShaderNodeMix")
    sclera.data_type = "RGBA"
    sclera.location = (720, 100)
    vessel = nodes.new("ShaderNodeTexNoise")
    vessel.location = (480, -250)
    vessel.inputs["Scale"].default_value = 90.0
    vessel.inputs["Detail"].default_value = 6.0
    links.new(tc.outputs["Object"], vessel.inputs["Vector"])
    ves_ramp = nodes.new("ShaderNodeValToRGB")
    ves_ramp.location = (700, -250)
    ves_ramp.color_ramp.elements[0].position = 0.52
    ves_ramp.color_ramp.elements[0].color = (0.82, 0.78, 0.72, 1)
    ves_ramp.color_ramp.elements[1].position = 0.62
    ves_ramp.color_ramp.elements[1].color = (0.78, 0.46, 0.42, 1)
    links.new(vessel.outputs["Fac"], ves_ramp.inputs["Fac"])
    sclera_tint = (0.66 - 0.08 * deep, 0.62 - 0.10 * deep, 0.56 - 0.12 * deep, 1.0)
    sclera_base = nodes.new("ShaderNodeMix")
    sclera_base.data_type = "RGBA"
    sclera_base.blend_type = "MULTIPLY"
    sclera_base.location = (900, -250)
    sclera_base.inputs["Factor"].default_value = 1.0
    sclera_base.inputs[6].default_value = sclera_tint
    links.new(ves_ramp.outputs["Color"], sclera_base.inputs[7])
    is_iris = nodes.new("ShaderNodeMapRange")
    is_iris.location = (480, 300)
    is_iris.inputs["From Min"].default_value = 0.0060
    is_iris.inputs["From Max"].default_value = 0.0064
    is_iris.inputs["To Min"].default_value = 0.0
    is_iris.inputs["To Max"].default_value = 1.0
    links.new(rho, is_iris.inputs["Value"])
    front = nodes.new("ShaderNodeMath")
    front.operation = "LESS_THAN"
    front.inputs[1].default_value = 0.0
    front.location = (480, 450)
    links.new(sep.outputs["Y"], front.inputs[0])
    sclera.inputs["Factor"].default_value = 1.0
    links.new(is_iris.outputs["Result"], sclera.inputs["Factor"])
    links.new(pupil_mix.outputs[2], sclera.inputs[6])
    links.new(sclera_base.outputs[2], sclera.inputs[7])
    side_mix = nodes.new("ShaderNodeMix")
    side_mix.data_type = "RGBA"
    side_mix.location = (950, 150)
    links.new(front.outputs["Value"], side_mix.inputs["Factor"])
    links.new(sclera_base.outputs[2], side_mix.inputs[6])
    links.new(sclera.outputs[2], side_mix.inputs[7])
    links.new(side_mix.outputs[2], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.12
    bsdf.inputs["Specular IOR Level"].default_value = 0.12  # a dark iris with one small catchlight: a strong reflection would grey the pupil
    bsdf.inputs["Subsurface Weight"].default_value = 0.0
    bsdf.inputs["Coat Weight"].default_value = 0.0
    bsdf.inputs["Coat Roughness"].default_value = 0.0
    bsdf.inputs["Coat IOR"].default_value = 1.33

    # Cornea: a clear dome whose reflection is a controlled catchlight: Fresnel mixes a clean transparent shell with a
    # glossy layer of reduced strength (a studio's big softboxes would otherwise white the whole eye out). It is
    # transparent to shadow rays so the iris is lit without caustic noise.
    cornea = bpy.data.materials.new("cornea")
    nt2, n2, l2 = _nodes(cornea)
    o2 = n2.new("ShaderNodeOutputMaterial")
    o2.location = (900, 0)
    glossy = n2.new("ShaderNodeBsdfGlossy")
    glossy.inputs["Roughness"].default_value = 0.02
    glossy.inputs["Color"].default_value = (0.05, 0.05, 0.05, 1.0)  # a small catchlight, not a grey veil over the iris
    glossy.location = (100, 100)
    transp = n2.new("ShaderNodeBsdfTransparent")
    transp.location = (100, -80)
    fres = n2.new("ShaderNodeFresnel")
    fres.inputs["IOR"].default_value = 1.376
    fres.location = (100, 300)
    mix_f = n2.new("ShaderNodeMixShader")
    mix_f.location = (400, 0)
    l2.new(fres.outputs["Fac"], mix_f.inputs[0])
    l2.new(transp.outputs["BSDF"], mix_f.inputs[1])
    l2.new(glossy.outputs["BSDF"], mix_f.inputs[2])
    mix_s = n2.new("ShaderNodeMixShader")
    mix_s.location = (650, 0)
    lp = n2.new("ShaderNodeLightPath")
    lp.location = (400, 300)
    l2.new(lp.outputs["Is Shadow Ray"], mix_s.inputs[0])
    l2.new(mix_f.outputs["Shader"], mix_s.inputs[1])
    l2.new(transp.outputs["BSDF"], mix_s.inputs[2])
    l2.new(mix_s.outputs["Shader"], o2.inputs["Surface"])
    return ball, cornea


def make_eye(name: str, centre: Vector, radius: float, ball_mat, cornea_mat, parent=None) -> list[bpy.types.Object]:
    """An eyeball (sclera and iris in one material) with a clear cornea dome. The pupil axis is -Y."""
    import bmesh

    objs = []
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=96, v_segments=48, radius=radius)
    bm.to_mesh(mesh := bpy.data.meshes.new(f"{name}_ball"))
    bm.free()
    ball = bpy.data.objects.new(f"{name}_ball", mesh)
    ball.location = centre
    mesh.materials.append(ball_mat)
    for p in mesh.polygons:
        p.use_smooth = True
    bpy.context.scene.collection.objects.link(ball)
    objs.append(ball)
    bm = bmesh.new()
    cornea_r = radius * 0.65
    bmesh.ops.create_uvsphere(bm, u_segments=64, v_segments=32, radius=cornea_r)
    bm.to_mesh(cmesh := bpy.data.meshes.new(f"{name}_cornea"))
    bm.free()
    cornea = bpy.data.objects.new(f"{name}_cornea", cmesh)
    cornea.location = centre + Vector((0.0, -(radius + radius * 0.21 - cornea_r), 0.0))
    cmesh.materials.append(cornea_mat)
    for p in cmesh.polygons:
        p.use_smooth = True
    bpy.context.scene.collection.objects.link(cornea)
    objs.append(cornea)
    if parent is not None:
        for o in objs:
            o.parent = parent
    return objs


def build_cloth(mat: bpy.types.Material) -> None:
    """Cotton jersey from the exporter's knit tile (albedo, normal, roughness) with fuzzy sheen and a little scatter."""
    albedo, orm, normal = find_image("fabric_albedo"), find_image("fabric_occlusion_roughness"), find_image("fabric_normal")
    nt, nodes, links = _nodes(mat)
    out = nodes.new("ShaderNodeOutputMaterial")
    out.location = (900, 0)
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (600, 0)
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    uv = nodes.new("ShaderNodeTexCoord")
    uv.location = (-700, 0)
    img_a = _image(nodes, albedo, "sRGB", (-400, 250))
    img_o = _image(nodes, orm, "Non-Color", (-400, 0))
    img_n = _image(nodes, normal, "Non-Color", (-400, -250))
    for node in (img_a, img_o, img_n):
        links.new(uv.outputs["UV"], node.inputs["Vector"])
        node.interpolation = "Linear"
    # the folded hem: the exporter's vertex colour darkens the fabric towards the cut edge
    hem = nodes.new("ShaderNodeVertexColor")
    hem.layer_name = "Color"
    hem.location = (-400, 480)
    tint = nodes.new("ShaderNodeMix")
    tint.data_type = "RGBA"
    tint.blend_type = "MULTIPLY"
    tint.location = (-150, 300)
    tint.inputs["Factor"].default_value = 1.0
    links.new(img_a.outputs["Color"], tint.inputs[6])
    links.new(hem.outputs["Color"], tint.inputs[7])
    links.new(tint.outputs[2], bsdf.inputs["Base Color"])
    split = nodes.new("ShaderNodeSeparateColor")
    split.location = (-150, 0)
    links.new(img_o.outputs["Color"], split.inputs["Color"])
    links.new(split.outputs["Green"], bsdf.inputs["Roughness"])
    nmap = nodes.new("ShaderNodeNormalMap")
    nmap.location = (-150, -250)
    nmap.inputs["Strength"].default_value = 1.4
    links.new(img_n.outputs["Color"], nmap.inputs["Color"])
    links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Sheen Weight"].default_value = 0.6
    bsdf.inputs["Sheen Roughness"].default_value = 0.4
    bsdf.inputs["Specular IOR Level"].default_value = 0.25
    bsdf.inputs["Subsurface Weight"].default_value = 0.08
    bsdf.inputs["Subsurface Scale"].default_value = 0.0012


# Pale vellus fuzz and body hair: melanin by tone for the fuzz, the person's hair colour for the body hair.
FUZZ_MELANIN = {"very_light": 0.10, "light": 0.18, "light_medium": 0.28, "medium": 0.42, "medium_deep": 0.55, "deep": 0.66, "very_deep": 0.74, "ebony": 0.80}


def build_vellus_materials(tone: str, hair_colour: str) -> tuple[bpy.types.Material, bpy.types.Material]:
    fuzz = bpy.data.materials.new("vellus_fuzz")
    nt, nodes, links = _nodes(fuzz)
    out = nodes.new("ShaderNodeOutputMaterial")
    node = _hair_node(nodes, {"melanin": FUZZ_MELANIN.get(tone, 0.4), "redness": 0.6, "tint": (1.0, 0.96, 0.9), "roughness": 0.34})
    links.new(node.outputs["BSDF"], out.inputs["Surface"])
    body = build_hair_material("body_hair", hair_colour, 1.1)
    return fuzz, body


def make_vellus(prefix: str, data, mats, parent=None) -> list[bpy.types.Object]:
    objs = []
    for key, mat in zip(("fuzz", "body"), mats, strict=True):
        pts = data.get(f"{key}_points")
        if pts is None or len(pts) == 0:
            continue
        objs.append(make_curves(f"{prefix}_{key}", gltf_to_blender(pts.astype(np.float32)), data[f"{key}_radius"], mat, parent))
    return objs
