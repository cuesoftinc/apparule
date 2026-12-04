"""The review people: Anny phenotype from the try-on presets, face, skin, hair and eyes from the 3D body exporter (body3d).

Needs anny, torch and the body3d package (api/segmentation, or TRYON_BODY3D). The body is posed like the try-on body,
so the garments drafted on it sit on the same mesh the exporter textures and grows hair on.
"""

from __future__ import annotations

import os
import sys
from dataclasses import replace
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
BODY3D = Path(os.environ.get("TRYON_BODY3D", HERE.parents[1] / "segmentation"))
sys.path.insert(0, str(BODY3D))

from body3d.params import PRESETS as LOOKS  # noqa: E402
from body3d.params import BodyParams  # noqa: E402

from tryon.anny_body import PRESETS, _rot, build_anny_body  # noqa: E402
from tryon.body import Body  # noqa: E402

# try-on body -> (body3d preset whose face it starts from, overrides). Four of six are deep-skinned (the Nigerian market).
PERSONAS: dict[str, tuple[str, dict]] = {
    "f_average": ("amara", {"skin_tone": "very_deep", "hair": "afro01"}),
    "f_petite_curvy": (
        "amara",
        {
            "skin_tone": "deep",
            "hair": "bob01",
            "face": {
                "chin-width-incr": 0.1,
                "head-fat-incr": 0.15,
                "nose-width1-incr": 0.2,
                "mouth-lowerlip-volume-incr": 0.3,
                "l-eye-scale-incr": 0.1,
                "r-eye-scale-incr": 0.1,
            },
        },
    ),
    "f_tall_slim": ("mei", {"skin_tone": "light_medium", "hair": "bob01"}),
    "m_average": ("chidi", {"skin_tone": "deep", "hair": "short02"}),
    "m_tall_athletic": (
        "chidi",
        {
            "skin_tone": "very_deep",
            "hair": "short02",
            "face": {"chin-width-incr": 0.1, "head-fat-incr": -0.2, "nose-width1-incr": 0.2, "l-cheek-bones-incr": 0.2, "r-cheek-bones-incr": 0.2},
        },
    ),
    "m_stocky": (
        "chidi",
        {
            "skin_tone": "medium_deep",
            "hair": "short01",
            "face": {"head-fat-incr": 0.3, "chin-jaw-drop-incr": 0.15, "neck-double-incr": 0.15, "mouth-scale-horiz-incr": 0.15},
            "eyebrows": "eyebrow003",
        },
    ),
}


def persona_params(name: str) -> BodyParams:
    """body3d parameters: the try-on preset's phenotype over the look of its persona."""
    _, pheno = PRESETS[name]
    preset, over = PERSONAS[name]
    base = LOOKS[preset]
    values = {k: pheno[k] for k in ("gender", "age", "muscle", "weight", "height", "proportions")}
    return replace(base, name=name, **values, **over)


def persona_look(params: BodyParams) -> dict:
    pheno = params.phenotype()
    return {"phenotype": {k: pheno[k] for k in ("african", "asian", "caucasian")}, "local_changes_kwargs": dict(params.face), "facial_actions": dict(params.expression)}


def persona_body(name: str) -> tuple[Body, BodyParams]:
    sex, pheno = PRESETS[name]
    params = persona_params(name)
    return build_anny_body(name, sex, pheno, 36.0 if sex == "male" else 28.0, persona_look(params)), params


def posed_geometry(body: Body, params: BodyParams):
    """The exporter's BodyGeometry for `params`, with the mesh, eyes and bones moved to the body's arm pose."""
    import body3d.body as bb
    import torch

    base = bb.build_geometry(params)
    _, _, model, full = bb._cached_models()
    labels = list(model.bone_labels)
    pose = torch.eye(4)[None, None].repeat(1, model.bone_count, 1, 1)
    for bone, vec in body.pose.items():
        angle = float(np.linalg.norm(vec))
        if angle > 1e-9:
            pose[0, labels.index(bone), :3, :3] = torch.tensor(_rot(vec, angle), dtype=torch.float32)
    kw, look = bb._phenotype_kwargs(params, params.height), bb._look_kwargs(params)
    with torch.no_grad():
        out = model(pose_parameters=pose, phenotype_kwargs=kw, **look)
        out_full = full(pose_parameters=pose, phenotype_kwargs=kw, **look)
    verts = bb._to_gltf(out["vertices"][0].numpy().astype(np.float64))
    shift = float(verts[:, 1].min())
    verts[:, 1] -= shift
    native = bb._to_gltf(out_full["vertices"][0].numpy().astype(np.float64)) * 10.0
    native[:, 1] -= shift * 10.0
    heads = out["bone_poses"][0, :, :3, 3].numpy().astype(np.float64)
    bone_heads = {n: bb._to_gltf(heads[i]) - np.array([0.0, shift, 0.0]) for i, n in enumerate(labels)}
    if not np.allclose(verts[:, 1] * 100.0, (body.vertices[:, 2] - body.floor_z), atol=0.05):
        raise ValueError("the exporter's posed mesh differs from the try-on body")
    return replace(base, vertices=verts, full_vertices_native=native, bone_heads=bone_heads, floor_shift=shift, height_cm=float(verts[:, 1].max() * 100.0))
