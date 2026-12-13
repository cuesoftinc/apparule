"""Anny bodies in the GarmentCode frame (y up, +z front, cm, arms about 45 degrees below horizontal), the frame the cloth drapes in."""

from __future__ import annotations

import math

import numpy as np

_R = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], float)  # Anny z up to y up
_MODELS: dict[bool, object] = {}
SIX = ("gender", "age", "muscle", "weight", "height", "proportions")  # the phenotypes of Anny's default model; `cupsize` and the ethnic weights need the full one


def _model(phenotype: dict[str, float] | None = None):
    """Anny's default model, or the one with every phenotype when `phenotype` sets more than the six (the baseline characters' bodies)."""
    full = bool(phenotype) and any(k not in SIX for k in phenotype)
    if full not in _MODELS:
        import torch
        from anny import Anny

        from .anny_body import NEUTRAL_MODEL

        _MODELS[full] = Anny(**{**NEUTRAL_MODEL, "phenotypes": "all" if full else NEUTRAL_MODEL["phenotypes"]}).to(dtype=torch.float32)
    return _MODELS[full]


def _pose(model, deg: float):
    import torch

    def roty(d):
        a = math.radians(d)
        r = torch.eye(4)
        r[0, 0], r[0, 2], r[2, 0], r[2, 2] = math.cos(a), math.sin(a), -math.sin(a), math.cos(a)
        return r

    labels = list(model.bone_labels)
    p = torch.eye(4)[None, None].repeat(1, model.bone_count, 1, 1)
    p[0, labels.index("upperarm01.L")] = roty(deg)
    p[0, labels.index("upperarm01.R")] = roty(-deg)
    return p


ARM_DEG = 0.0  # no extra rotation: Anny's rest pose already has the arms about 45 degrees below horizontal, as the reference bodies (exact to 0.0 cm)


def arm_mask() -> np.ndarray:
    """True for the vertices skinned mostly to an arm or hand (left out of torso girths)."""
    model = _model()
    labels = list(model.bone_labels)
    dom = model.vertex_bone_indices.numpy()[np.arange(model.vertex_bone_indices.shape[0]), model.vertex_bone_weights.numpy().argmax(1)]
    return np.array([labels[int(b)].startswith(("clavicle", "shoulder", "upperarm", "lowerarm", "wrist", "finger", "metacarpal")) for b in dom])


def build(phenotype: dict[str, float], arm_deg: float = ARM_DEG) -> tuple[np.ndarray, np.ndarray]:
    """Vertices (cm) and faces of the body for a phenotype {gender, age, muscle, weight, height, proportions}."""
    import torch

    model = _model(phenotype)
    with torch.no_grad():
        out = model(pose_parameters=_pose(model, arm_deg), phenotype_kwargs=phenotype)
    v = out["vertices"][0].numpy().astype(float) @ _R.T
    labels = list(model.bone_labels)
    heads = out["bone_poses"][0, :, :3, 3].numpy().astype(float) @ _R.T
    if heads[labels.index("toe3-1.L")][2] < heads[labels.index("foot.L")][2]:
        v = v @ np.diag([-1, 1, -1.0]).T
    v[:, 1] -= v[:, 1].min()
    return v * 100.0, model.faces.numpy().astype(np.int64)


def _heads(phenotype: dict[str, float], arm_deg: float = ARM_DEG) -> dict[str, np.ndarray]:
    """Every bone's head (cm) in the frame `build` returns, keyed by bone label."""
    import torch

    model = _model(phenotype)
    with torch.no_grad():
        out = model(pose_parameters=_pose(model, arm_deg), phenotype_kwargs=phenotype)
    labels = list(model.bone_labels)
    v = out["vertices"][0].numpy().astype(float) @ _R.T
    heads = out["bone_poses"][0, :, :3, 3].numpy().astype(float) @ _R.T
    flip = np.diag([-1, 1, -1.0]) if heads[labels.index("toe3-1.L")][2] < heads[labels.index("foot.L")][2] else np.eye(3)
    v, heads = v @ flip.T, heads @ flip.T
    heads = (heads - np.array([0.0, v[:, 1].min(), 0.0])) * 100.0
    return {label: heads[i] for i, label in enumerate(labels)}


def bone_head(phenotype: dict[str, float], label: str, arm_deg: float = ARM_DEG) -> np.ndarray:
    """One bone's head (cm) in the frame `build` returns, e.g. "neck01"."""
    return _heads(phenotype, arm_deg)[label]


def landmarks(phenotype: dict[str, float], arm_deg: float = ARM_DEG) -> dict[str, np.ndarray]:
    """Shoulder, hip, knee and ankle joints (cm, the frame `build` returns) of the body `build` makes for the same phenotype."""
    pick = {
        "shoulder_l": "upperarm01.L",
        "shoulder_r": "upperarm01.R",
        "hip_l": "upperleg01.L",
        "hip_r": "upperleg01.R",
        "knee_l": "lowerleg01.L",
        "knee_r": "lowerleg01.R",
        "ankle_l": "foot.L",
        "ankle_r": "foot.R",
    }
    heads = _heads(phenotype, arm_deg)
    return {k: heads[b] for k, b in pick.items()}
