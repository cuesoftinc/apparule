"""Post to 3D: a draped garment from a post's photo, re-fitted to any shopper's body.

Frames: GarmentCode (y up, +z front, cm). The slow stages (pattern, box mesh, GPU cloth drape) are adapters
the caller injects; this module holds the parts that do not need a GPU: design checks, the re-fit onto another
body, the phenotype fit from measures, the glb, and the job runner.
"""

from __future__ import annotations

import base64
import io
import json
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from pygltflib import Material, PbrMetallicRoughness, TextureInfo
from scipy.optimize import minimize
from scipy.spatial import cKDTree

from . import details as details_mod
from .export import FLOAT, _Builder  # noqa: F401

GARMENT_MATERIAL = "garment"  # the apps retint this material by name
FABRICS = {  # roughness, sheen-ish factor kept in extras for the viewers
    "plain-cotton": 0.9,
    "satin": 0.25,
    "velvet": 0.95,
    "lace": 0.8,
    "linen": 1.0,
    "wax-print": 0.7,
}
DEFAULT_SKIN = [0.55, 0.38, 0.28]  # the body of a fit that names no skin tone
MEASURE_KEYS = ("height", "bust", "waist", "hips")


class DesignError(ValueError):
    """The photo reading is not a usable garment design."""


def check_design(design: dict, schema: dict[str, dict]) -> list[str]:
    """Problems of a GarmentCode design (name to value) against a flat schema {name: {type, range}}; empty when usable."""
    errs: list[str] = []
    if not isinstance(design, dict) or "meta.upper" not in design and "meta.bottom" not in design:
        return ["design sets neither meta.upper nor meta.bottom"]
    for name, v in design.items():
        node = schema.get(name)
        if node is None:
            errs.append(f"unknown parameter {name}")
            continue
        kind, rng = node["type"], node["range"]
        if kind in ("select", "select_null"):
            if v not in rng:
                errs.append(f"{name}={v!r} not in {rng}")
        elif kind == "bool":
            if not isinstance(v, bool):
                errs.append(f"{name}={v!r} not boolean")
        elif isinstance(v, bool) or not isinstance(v, (int, float)):
            errs.append(f"{name}={v!r} not a number")
        elif not rng[0] <= v <= rng[1]:
            errs.append(f"{name}={v} outside {rng}")
    return errs


def _smooth(delta: np.ndarray, faces: np.ndarray, rounds: int) -> np.ndarray:
    """Average a per-vertex field over the cloth's edges, `rounds` times."""
    n = len(delta)
    e = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    e = np.concatenate([e, e[:, ::-1]])
    cnt = np.bincount(e[:, 0], minlength=n).astype(float) + 1.0
    for _ in range(rounds):
        acc = delta.copy()
        np.add.at(acc, e[:, 0], delta[e[:, 1]])
        delta = acc / cnt[:, None]
    return delta


def transfer(
    garment_v: np.ndarray,
    garment_f: np.ndarray,
    ref_body_v: np.ndarray,
    new_body_v: np.ndarray,
    new_body_f: np.ndarray,
    k: int = 12,
    gap_cm: float = 0.5,
) -> np.ndarray:
    """Move a draped garment from the body it was draped on to another body of the same topology.

    Each cloth vertex takes the inverse-distance weighted displacement of its k nearest reference body vertices;
    a vertex left closer than `gap_cm` to (or inside) the new skin is lifted along that skin's normal by what is
    missing, and the lift is smoothed over the cloth so no vertex is snapped to the surface.
    """
    if ref_body_v.shape != new_body_v.shape:
        raise ValueError("the two bodies must share one topology")
    d, idx = cKDTree(ref_body_v).query(garment_v, k=k)
    w = 1.0 / np.maximum(d, 1.0) ** 2
    w /= w.sum(1, keepdims=True)
    out = garment_v + _smooth(np.einsum("nk,nkc->nc", w, (new_body_v - ref_body_v)[idx]), garment_f, 2)
    return rest_on_floor(lift_off_skin(out, garment_f, new_body_v, new_body_f, gap_cm), new_body_v, gap_cm)


def rest_on_floor(cloth_v: np.ndarray, body_v: np.ndarray, gap_cm: float = 0.5) -> np.ndarray:
    """No cloth vertex below the body's soles: a hem the drape left under the floor (older drapes had no floor) is raised onto it."""
    out = cloth_v.copy()
    out[:, 1] = np.maximum(out[:, 1], body_v[:, 1].min() + gap_cm)
    return out


def lift_off_skin(cloth_v: np.ndarray, cloth_f: np.ndarray, body_v: np.ndarray, body_f: np.ndarray, gap_cm: float = 0.5) -> np.ndarray:
    """Cloth vertices closer than `gap_cm` to (or inside) the skin are lifted along the skin's normal by what is missing; the lift is smoothed."""
    bn = vertex_normals(body_v, body_f)
    radial = body_v - body_v.mean(0)
    radial[:, 1] = 0.0
    if np.einsum("nc,nc->n", bn, radial).mean() < 0:
        bn = -bn
    tree = cKDTree(body_v)
    out = cloth_v
    for _ in range(3):
        _, near = tree.query(out)
        signed = np.einsum("nc,nc->n", out - body_v[near], bn[near])
        lift = np.where(signed < gap_cm, gap_cm - signed, 0.0)
        out = out + _smooth(bn[near] * lift[:, None], cloth_f, 3)
    return out


def girth(body_v: np.ndarray, y: float, band: float = 1.0) -> float:
    """Perimeter of the convex section of the vertices within `band` cm of height y, cm."""
    from scipy.spatial import ConvexHull

    pts = body_v[np.abs(body_v[:, 1] - y) < band][:, [0, 2]]
    if len(pts) < 3:
        return 0.0
    h = pts[ConvexHull(pts).vertices]
    return float(np.linalg.norm(np.roll(h, -1, 0) - h, axis=1).sum())


def body_measures(body_v: np.ndarray, exclude: np.ndarray | None = None) -> dict[str, float]:
    """Height, bust, waist and hips of a GarmentCode-frame body (same landmark bands the reference bodies use)."""
    H = float(body_v[:, 1].max() - body_v[:, 1].min())
    y0 = float(body_v[:, 1].min())
    if exclude is not None:
        body_v = body_v[~exclude]

    def band(lo, hi, fn):
        ys = np.linspace(y0 + lo * H, y0 + hi * H, 40)
        return fn(girth(body_v, y) for y in ys)

    return {"height": H, "bust": band(0.70, 0.77, max), "waist": band(0.58, 0.70, min), "hips": band(0.485, 0.50, max)}


def fit_phenotype(measures: dict[str, float], build: Callable[[dict[str, float]], np.ndarray], sex: str, exclude: np.ndarray | None = None) -> tuple[dict[str, float], np.ndarray]:
    """Phenotype (weight, height, proportions, muscle) whose body matches the measures; `build` makes body vertices from it."""
    want = np.array([measures[k] for k in MEASURE_KEYS], float)

    def make(x):
        return dict(
            gender=1.0 if sex == "female" else 0.0,
            age=0.5,
            muscle=float(np.clip(x[3], 0, 1)),
            weight=float(np.clip(x[0], 0, 1)),
            height=float(np.clip(x[1], 0, 1)),
            proportions=float(np.clip(x[2], 0, 1)),
        )

    def cost(x):
        got = body_measures(build(make(x)), exclude)
        return float((((np.array([got[k] for k in MEASURE_KEYS]) - want) / want) ** 2).sum())

    r = minimize(cost, [0.5, 0.55, 0.5, 0.45], method="Powell", bounds=[(0, 1)] * 4, options=dict(maxfev=90, xtol=1e-2, ftol=1e-4))
    ph = make(r.x)
    return ph, build(ph)


def vertex_normals(v: np.ndarray, f: np.ndarray) -> np.ndarray:
    n = np.zeros_like(v)
    fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    for i in range(3):
        np.add.at(n, f[:, i], fn)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)


def srgb_to_linear(rgb: list[float]) -> list[float]:
    """sRGB channels (0 to 1) to the linear values glTF's baseColorFactor holds; viewers convert back for the screen."""
    return [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]


def _frame(v: np.ndarray, floor: float) -> np.ndarray:
    return (v - np.array([0.0, floor, 0.0])) / 100.0


def write_glb(
    path: Path,
    garment_v: np.ndarray,
    garment_f: np.ndarray,
    body_v: np.ndarray | None,
    body_f: np.ndarray | None,
    base_colour: str,
    meta: dict | None = None,
    fabric: str = "plain-cotton",
    texture: tuple[np.ndarray, bytes] | None = None,
) -> dict:
    """Garment (material named "garment") and optionally a plain body, y up, metres, floor at 0, facing +z.

    The shopper's own fit is not written here but by head.write_body_glb (the Measure body) with `garment_nodes`."""
    floor = float((body_v if body_v is not None else garment_v)[:, 1].min())
    b = _Builder()
    if body_v is not None and body_f is not None:
        b.g.materials.append(Material(name="skin", pbrMetallicRoughness=PbrMetallicRoughness(baseColorFactor=[*DEFAULT_SKIN, 1.0], metallicFactor=0.0, roughnessFactor=0.55)))
        bv = _frame(body_v, floor)
        b.mesh("body", bv, vertex_normals(bv, body_f), None, body_f, len(b.g.materials) - 1)
    rgb = srgb_to_linear([int(base_colour[i : i + 2], 16) / 255 for i in (1, 3, 5)])
    b.g.materials.append(
        Material(name=GARMENT_MATERIAL, doubleSided=True, pbrMetallicRoughness=PbrMetallicRoughness(baseColorFactor=[*rgb, 1.0], metallicFactor=0.0, roughnessFactor=0.8))
    )
    gv = _frame(garment_v, floor)
    uv = None
    if texture is not None:
        uv, jpeg = texture
        tex = b.image(Image.open(io.BytesIO(jpeg)), "JPEG")
        mat = b.g.materials[-1]
        mat.pbrMetallicRoughness.baseColorTexture = TextureInfo(index=tex)
        mat.pbrMetallicRoughness.baseColorFactor = [1.0, 1.0, 1.0, 1.0]  # white: the apps' retint multiplies the photo
    b.mesh(GARMENT_MATERIAL, gv, vertex_normals(gv, garment_f), uv, garment_f, len(b.g.materials) - 1)
    b.g.asset.extras = {"meta": json.dumps(meta or {})}
    b.save(path)
    return {"bytes": path.stat().st_size, "garment_vertices": len(gv)}


@dataclass
class Adapters:
    """The slow stages, injected: read a design from images, then drape it (box mesh and cloth drape) and return the cloth."""

    read_design: Callable[..., dict]  # images, wearer hint, title= the post caption -> {design, wearer, base_colour, summary}
    drape: Callable[[dict, str], tuple[np.ndarray, np.ndarray, np.ndarray]]  # reading, job id -> (cloth vertices, faces, reference body vertices)
    body: Callable[[str], tuple[np.ndarray, np.ndarray]]  # wearer -> reference body (vertices, faces)


def run_job(job: dict, images: list[Path], out_dir: Path, ad: Adapters) -> dict:
    """One garment_requested job to a garment_result payload; failures answer `failed` with a plain reason."""
    base = {"job_id": job["job_id"], "post_id": job.get("post_id"), "sketch_id": job.get("sketch_id")}
    try:
        reading = ad.read_design(
            images, job.get("wearer_hint"), title=job.get("title"), context=job.get("context"), category=job.get("category"), garment_length_cm=job.get("garment_length_cm")
        )
        cloth_v, cloth_f, ref_v = ad.drape(reading, job["job_id"])
        _, body_f = ad.body(reading["wearer"])
        cloth_v = rest_on_floor(lift_off_skin(cloth_v, cloth_f, ref_v, body_f), ref_v)
        out_dir.mkdir(parents=True, exist_ok=True)
        glb = out_dir / f"{job['job_id']}.glb"
        write_glb(glb, cloth_v, cloth_f, ref_v, body_f, reading["base_colour"], {"summary": reading.get("summary", "")})
        design = out_dir / f"{job['job_id']}.design.json"
        design.write_text(json.dumps(reading))
        np.savez_compressed(out_dir / f"{job['job_id']}.cloth.npz", v=cloth_v.astype(np.float32), f=cloth_f.astype(np.int32), ref=ref_v.astype(np.float32))
        return {
            **base,
            "status": "ready",
            "glb_key": str(glb),
            "design_key": str(design),
            "preview_key": None,
            "wearer": reading["wearer"],
            "base_colour": reading["base_colour"],
            "reason": "",
        }
    except Exception as e:  # noqa: BLE001  a job never kills the worker
        return {
            **base,
            "status": "failed",
            "glb_key": None,
            "design_key": None,
            "preview_key": None,
            "wearer": None,
            "base_colour": None,
            "reason": f"{type(e).__name__}: {e}"[:300],
        }


def refit_cloth(cloth_npz: Path, new_body_v: np.ndarray, new_body_f: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The saved drape moved onto the shopper's body: its vertices (GarmentCode frame, cm) and faces."""
    z = np.load(cloth_npz)
    return transfer(z["v"].astype(float), z["f"], z["ref"].astype(float), new_body_v, new_body_f), z["f"]


def refit(cloth_npz: Path, new_body_v: np.ndarray, new_body_f: np.ndarray, base_colour: str, out: Path) -> dict:
    """The saved drape moved onto a plain body, written as one glb with that body in it."""
    v, f = refit_cloth(cloth_npz, new_body_v, new_body_f)
    return write_glb(out, v, f, new_body_v, new_body_f, base_colour, {"refit": True})


def planar_uv(gv: np.ndarray, normals: np.ndarray, tile_m: float) -> np.ndarray:
    """UVs that lay a tile of `tile_m` metres flat on the cloth: front to back through x and y, turning to z and y where the cloth faces sideways (a sleeve's side).

    The blend is continuous, so no triangle jumps across a seam; the print stretches a little where the cloth turns."""
    side = np.clip((np.abs(normals[:, 0]) - 0.5) / 0.4, 0.0, 1.0)
    across = (1.0 - side) * gv[:, 0] + side * np.sign(gv[:, 0] + 1e-9) * gv[:, 2]
    return np.stack([across / tile_m, -gv[:, 1] / tile_m], axis=1).astype(np.float32)


def garment_nodes(
    garment_v: np.ndarray, garment_f: np.ndarray, floor: float, base_colour: str, meta: dict, material: dict | None = None, details: list[str] | None = None
) -> Callable:
    """The `extra` of body3d's build_glb that adds the garment (a mesh and a material both named "garment", the name the apps retint) to the body's scene.

    `floor` is the GarmentCode-frame height (cm) of the body's floor. The material is the one `write_glb` writes; the apps retint it by name.
    `material` (tryon.fabric.derive_material) is the item as pictured: its colour or printed swatch and its fabric's roughness, sheen and weave strength, so the
    glb itself carries the real item and the viewers' "As Pictured" leaves the material alone.
    `details` (the reading's, what the pattern cannot draw: a placket, buttons, a zip, a hem band, pockets) are painted on a plain garment's cloth as a texture
    that multiplies its colour (tryon.details); a printed one keeps its print and shows no such marks."""
    mat = material or {}
    marks = [] if mat.get("swatch") else details_mod.painted(details)

    def add(gltf) -> list[int]:
        colour = mat.get("colour") or base_colour
        rgb = srgb_to_linear([int(colour[i : i + 2], 16) / 255 for i in (1, 3, 5)])
        pbr: dict = {"baseColorFactor": [*rgb, 1.0], "metallicFactor": 0.0, "roughnessFactor": float(mat.get("roughness", 0.8))}
        gv = _frame(garment_v, floor)
        normals = vertex_normals(gv, garment_f).astype(np.float32)
        attributes = {"POSITION": gv.astype(np.float32), "NORMAL": normals}
        spec: dict = {"name": GARMENT_MATERIAL, "doubleSided": True, "pbrMetallicRoughness": pbr}
        if mat.get("swatch"):
            pbr["baseColorTexture"] = {"index": gltf.add_texture(gltf.add_image(base64.b64decode(mat["swatch"]), "image/jpeg", "garment_print"))}
            pbr["baseColorFactor"] = [1.0, 1.0, 1.0, 1.0]  # white: the apps' retint multiplies the print
            attributes["TEXCOORD_0"] = planar_uv(gv, normals, float(mat.get("tile_cm", 36.0)) / 100.0)
        faces = garment_f
        if marks:
            gv, faces, normals, half = details_mod.split_halves(gv, garment_f, normals)
            png, lay = details_mod.atlas(gv, marks)
            pbr["baseColorTexture"] = {"index": gltf.add_texture(gltf.add_image(png, "image/png", "garment_details"))}
            attributes = {"POSITION": gv.astype(np.float32), "NORMAL": normals.astype(np.float32), "TEXCOORD_0": details_mod.uv_for(gv, half, lay)}
        if mat.get("sheen", 0) > 0:
            spec["extensions"] = {"KHR_materials_sheen": {"sheenColorFactor": [float(mat["sheen"])] * 3, "sheenRoughnessFactor": float(mat.get("sheen_roughness", 0.5))}}
        mesh = gltf.add_mesh(GARMENT_MATERIAL, [{"attributes": attributes, "indices": faces.astype(np.uint32), "material": gltf.add_material(spec)}])
        gltf.asset_extras["meta"] = json.dumps({**meta, **({"fabric": mat["fabric"], "printed": mat["printed"]} if mat else {}), **({"details": marks} if marks else {})})
        return [gltf.add_node(GARMENT_MATERIAL, mesh=mesh)]

    return add


SKIN_RGB = (140, 97, 71)
LIGHT = np.array([-0.35, 0.5, 0.8]) / np.linalg.norm([-0.35, 0.5, 0.8])  # from the front, upper left


EDGE_SHADE = 0.45  # an outlined edge is drawn this much darker than its cloth: a lapel lying flat on the jacket, a hem over a skirt read only by their edges
FOLD_DEGREES = 120.0  # neighbouring faces turned further apart than this are a fold (a lapel's roll line), not a wrinkle: on a draped suit 4 of 82 such edges were on the sleeves
CLOTH_BIAS = 1.0  # cm; cloth lies on the skin, so where they overlap the cloth is painted last, whatever the sort of their centroids says


def outline_edges(verts: np.ndarray, faces: np.ndarray) -> dict[int, list[tuple[int, int]]]:
    """{face: its edges the preview outlines}: the cloth's cut edges (hems, cuffs, necklines), no other face shares, and its folds, where the cloth turns back on
    itself by more than `FOLD_DEGREES` (a lapel turned over the chest, a collar over the neckline); a lapel lying flat on the same cloth reads only by these."""
    faces = np.asarray(faces)
    tri = np.asarray(verts, dtype=float)[faces]
    normal = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
    owner: dict[tuple[int, int], list[int]] = {}
    for i, t in enumerate(faces):
        for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
            owner.setdefault((int(min(a, b)), int(max(a, b))), []).append(i)
    fold = np.cos(np.radians(FOLD_DEGREES))
    out: dict[int, list[tuple[int, int]]] = {}
    for edge, fs in owner.items():
        if len(fs) == 1 or (len(fs) == 2 and normal[fs[0]] @ normal[fs[1]] < fold):
            for i in fs:  # with each of its faces, so whichever is painted last still shows it
                out.setdefault(i, []).append(edge)
    return out


def preview_png(cloth_v: np.ndarray, cloth_f: np.ndarray, body_v: np.ndarray, body_f: np.ndarray, colour: str, size: tuple[int, int] = (480, 720), yaw: float = 0.0) -> bytes:
    """View of the garment on its body as a PNG on a transparent ground: every triangle flat shaded, painted far to near, the cloth's cut edges and folds outlined.

    Frame as `write_glb` takes it (y up, +z front, cm); the camera looks down -z so +x is to the right. `yaw` turns the body about its vertical axis in degrees
    (0 front, 90 its left side to the camera, 180 back).
    """
    w, h = size
    ss = 2  # supersampled, then reduced, for smooth edges
    verts = np.vstack([body_v, cloth_v]).astype(float)
    if yaw:
        centre = body_v[:, [0, 2]].mean(0)
        c, s = np.cos(np.radians(yaw)), np.sin(np.radians(yaw))
        x, z = verts[:, 0] - centre[0], verts[:, 2] - centre[1]
        verts = np.stack([x * c + z * s, verts[:, 1], -x * s + z * c], 1)
    faces = np.vstack([body_f, cloth_f + len(body_v)])
    base = np.vstack([np.tile(SKIN_RGB, (len(body_f), 1)), np.tile([int(colour[i : i + 2], 16) for i in (1, 3, 5)], (len(cloth_f), 1))]).astype(float)
    lo, hi = verts.min(0), verts.max(0)
    margin = 0.05
    scale = min(w * ss * (1 - 2 * margin) / max(hi[0] - lo[0], 1e-6), h * ss * (1 - 2 * margin) / max(hi[1] - lo[1], 1e-6))
    px = (verts[:, 0] - (lo[0] + hi[0]) / 2) * scale + w * ss / 2
    py = h * ss * (1 - margin) - (verts[:, 1] - lo[1]) * scale
    tri = verts[faces]
    normal = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
    shade = 0.55 + 0.45 * np.abs(normal @ LIGHT)  # cloth is two sided, so a flipped normal shades the same
    rgb = np.clip(base * shade[:, None], 0, 255).astype(int)
    img = Image.new("RGBA", (w * ss, h * ss), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    depth = tri[:, :, 2].mean(1) + np.where(np.arange(len(faces)) >= len(body_f), CLOTH_BIAS, 0.0)
    edges = outline_edges(cloth_v, cloth_f)
    edge_rgb = (*(int(c * EDGE_SHADE) for c in base[-1]), 255) if len(cloth_f) else None
    for i in np.argsort(depth):
        fill = (*map(int, rgb[i]), 255)
        draw.polygon([(px[j], py[j]) for j in faces[i]], fill=fill, outline=fill)
        for a, b in edges.get(i - len(body_f), ()):  # drawn with its triangle, so a nearer one still covers it
            a, b = a + len(body_v), b + len(body_v)
            draw.line([(px[a], py[a]), (px[b], py[b])], fill=edge_rgb, width=ss)
    out = io.BytesIO()
    img.resize((w, h), Image.LANCZOS).save(out, "PNG")
    return out.getvalue()
