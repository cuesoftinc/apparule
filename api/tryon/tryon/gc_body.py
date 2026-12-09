"""Anny bodies in the GarmentCode frame (y up, +z front, cm, arms about 45 degrees below horizontal), the frame the cloth drapes in."""

from __future__ import annotations

import math

import numpy as np

_R = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], float)  # Anny z up to y up
_MODEL = None


def _model():
    global _MODEL
    if _MODEL is None:
        import torch
        from anny import Anny

        _MODEL = Anny(topology="anny", phenotypes="default", local_changes="none").to(dtype=torch.float32)
    return _MODEL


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


def build(phenotype: dict[str, float], arm_deg: float = 25.0) -> tuple[np.ndarray, np.ndarray]:
    """Vertices (cm) and faces of the body for a phenotype {gender, age, muscle, weight, height, proportions}."""
    import torch

    model = _model()
    with torch.no_grad():
        out = model(pose_parameters=_pose(model, arm_deg), phenotype_kwargs=phenotype)
    v = out["vertices"][0].numpy().astype(float) @ _R.T
    labels = list(model.bone_labels)
    heads = out["bone_poses"][0, :, :3, 3].numpy().astype(float) @ _R.T
    if heads[labels.index("toe3-1.L")][2] < heads[labels.index("foot.L")][2]:
        v = v @ np.diag([-1, 1, -1.0]).T
    v[:, 1] -= v[:, 1].min()
    return v * 100.0, model.faces.numpy().astype(np.int64)
