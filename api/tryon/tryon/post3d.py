"""Post to 3D: a draped garment from a post's photo, re-fitted to any shopper's body.

Frames: GarmentCode (y up, +z front, cm). The slow stages (pattern, box mesh, GPU cloth drape) are adapters
the caller injects; this module holds the parts that do not need a GPU: design checks, the re-fit onto another
body, the phenotype fit from measures, the glb, and the job runner.
"""

from __future__ import annotations

import json
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from pygltflib import Material, PbrMetallicRoughness
from scipy.optimize import minimize
from scipy.spatial import cKDTree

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


def transfer(garment_v: np.ndarray, ref_body_v: np.ndarray, new_body_v: np.ndarray, k: int = 6, push_cm: float = 0.5) -> np.ndarray:
    """Move a draped garment from the body it was draped on to another body of the same topology.

    Each cloth vertex takes the inverse-distance weighted displacement of its k nearest reference body vertices,
    then is pushed off the new skin by at least `push_cm` along the nearest new-body vertex's direction.
    """
    if ref_body_v.shape != new_body_v.shape:
        raise ValueError("the two bodies must share one topology")
    d, idx = cKDTree(ref_body_v).query(garment_v, k=k)
    w = 1.0 / np.maximum(d, 1e-3) ** 2
    w /= w.sum(1, keepdims=True)
    disp = new_body_v - ref_body_v
    out = garment_v + np.einsum("nk,nkc->nc", w, disp[idx])
    dist, near = cKDTree(new_body_v).query(out)
    ctr = new_body_v.mean(0)
    away = out - new_body_v[near]
    inside = np.einsum("nc,nc->n", away, new_body_v[near] - ctr) < 0
    short = dist < push_cm
    fix = inside | short
    if fix.any():
        n = new_body_v[near[fix]] - ctr
        n[:, 1] = 0.0
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-6)
        out[fix] = new_body_v[near[fix]] + n * push_cm
    return out


def girth(body_v: np.ndarray, y: float, band: float = 1.0) -> float:
    """Perimeter of the convex section of the vertices within `band` cm of height y, cm."""
    from scipy.spatial import ConvexHull

    pts = body_v[np.abs(body_v[:, 1] - y) < band][:, [0, 2]]
    if len(pts) < 3:
        return 0.0
    h = pts[ConvexHull(pts).vertices]
    return float(np.linalg.norm(np.roll(h, -1, 0) - h, axis=1).sum())


def body_measures(body_v: np.ndarray) -> dict[str, float]:
    """Height, bust, waist and hips of a GarmentCode-frame body (same landmark bands the reference bodies use)."""
    H = float(body_v[:, 1].max() - body_v[:, 1].min())
    y0 = float(body_v[:, 1].min())

    def band(lo, hi, fn):
        ys = np.linspace(y0 + lo * H, y0 + hi * H, 40)
        return fn(girth(body_v, y) for y in ys)

    return {"height": H, "bust": band(0.70, 0.77, max), "waist": band(0.58, 0.70, min), "hips": band(0.485, 0.50, max)}


def fit_phenotype(measures: dict[str, float], build: Callable[[dict[str, float]], np.ndarray], sex: str) -> tuple[dict[str, float], np.ndarray]:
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
        got = body_measures(build(make(x)))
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


def _frame(v: np.ndarray, floor: float) -> np.ndarray:
    return (v - np.array([0.0, floor, 0.0])) / 100.0


def write_glb(path: Path, garment_v: np.ndarray, garment_f: np.ndarray, body_v: np.ndarray | None, body_f: np.ndarray | None, base_colour: str, meta: dict | None = None) -> dict:
    """Garment (material named "garment") and optionally a body, y up, metres, floor at 0, facing +z."""
    floor = float((body_v if body_v is not None else garment_v)[:, 1].min())
    b = _Builder()
    if body_v is not None and body_f is not None:
        b.g.materials.append(Material(name="skin", pbrMetallicRoughness=PbrMetallicRoughness(baseColorFactor=[0.55, 0.38, 0.28, 1.0], metallicFactor=0.0, roughnessFactor=0.55)))
        bv = _frame(body_v, floor)
        b.mesh("body", bv, vertex_normals(bv, body_f), None, body_f, len(b.g.materials) - 1)
    rgb = [int(base_colour[i : i + 2], 16) / 255 for i in (1, 3, 5)]
    b.g.materials.append(
        Material(name=GARMENT_MATERIAL, doubleSided=True, pbrMetallicRoughness=PbrMetallicRoughness(baseColorFactor=[*rgb, 1.0], metallicFactor=0.0, roughnessFactor=0.8))
    )
    gv = _frame(garment_v, floor)
    b.mesh(GARMENT_MATERIAL, gv, vertex_normals(gv, garment_f), None, garment_f, len(b.g.materials) - 1)
    b.g.asset.extras = {"meta": json.dumps(meta or {})}
    b.save(path)
    return {"bytes": path.stat().st_size, "garment_vertices": len(gv)}


@dataclass
class Adapters:
    """The slow stages, injected: read a design from images, then drape it (box mesh and cloth drape) and return the cloth."""

    read_design: Callable[[list[Path], str | None], dict]  # images, wearer hint -> {design, wearer, base_colour, summary}
    drape: Callable[[dict, str], tuple[np.ndarray, np.ndarray, np.ndarray]]  # reading, job id -> (cloth vertices, faces, reference body vertices)
    body: Callable[[str], tuple[np.ndarray, np.ndarray]]  # wearer -> reference body (vertices, faces)


def run_job(job: dict, images: list[Path], out_dir: Path, ad: Adapters) -> dict:
    """One garment_requested job to a garment_result payload; failures answer `failed` with a plain reason."""
    base = {"job_id": job["job_id"], "post_id": job.get("post_id"), "sketch_id": job.get("sketch_id")}
    try:
        reading = ad.read_design(images, job.get("wearer_hint"))
        cloth_v, cloth_f, ref_v = ad.drape(reading, job["job_id"])
        _, body_f = ad.body(reading["wearer"])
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


def refit(cloth_npz: Path, new_body_v: np.ndarray, new_body_f: np.ndarray, base_colour: str, out: Path) -> dict:
    """The saved drape moved onto the shopper's body, written as one glb with their body in it."""
    z = np.load(cloth_npz)
    v = transfer(z["v"].astype(float), z["ref"].astype(float), new_body_v)
    return write_glb(out, v, z["f"], new_body_v, new_body_f, base_colour, {"refit": True})
