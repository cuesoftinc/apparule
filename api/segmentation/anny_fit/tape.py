"""Measures the fitted body with the benchmark's tailor tape (benchmark.body_truth.BodyTape), the code that tapes the truth."""

from dataclasses import dataclass

import numpy as np
import torch

from anny_fit.body import ARM_BONES, FitModel
from anny_fit.refine import Refinement
from benchmark.body_truth import BodyTape, MeasureError


@dataclass
class FittedBody:
    posed_vertices: np.ndarray  # (V, 3) metres, in the front photo's arm pose, scaled to the stature
    rest_vertices: np.ndarray  # (V, 3) metres, the same shape in Anny's own rest pose
    joints: dict[str, np.ndarray]
    scale: float  # the stature correction applied to both meshes (the stated height over the mesh's)


def shape_kwargs(shape: dict[str, float]) -> dict[str, torch.Tensor]:
    return {k: torch.tensor([float(v)]) for k, v in shape.items()}


def build_body(model: FitModel, fit: Refinement, stature_m: float) -> FittedBody:
    """The fitted body twice, posed like the front photo and at rest, both scaled so the stature is exactly `stature_m`."""
    shape = shape_kwargs(fit.shape)
    with torch.no_grad():
        arms = torch.stack([torch.tensor(fit.arm_rotvec[0], dtype=torch.float32), torch.zeros(len(ARM_BONES), 3)])[None]  # front pose, rest
        out = model.forward(shape, arms)
    v = out["vertices"][0].numpy().astype(float)
    r = out["vertices"][1].numpy().astype(float)
    joints = model.joints(out["bone_poses"][0])
    floor = v[:, 2].min()
    scale = stature_m / (v[:, 2].max() - floor)

    def scaled(a: np.ndarray, floor_z: float) -> np.ndarray:
        out = a * scale
        out[..., 2] -= floor_z * scale - floor_z
        return out

    v2 = scaled(v, floor)
    rest_floor = r[:, 2].min()
    r2 = scaled(r, rest_floor)
    j2 = {k: scaled(p.copy(), floor) for k, p in joints.items()}
    return FittedBody(v2, r2, j2, float(scale))


def tape_measure(model: FitModel, body: FittedBody, sex: str) -> dict[str, float]:
    """Every field of the sex's template, taped on the fitted front-pose mesh; a field the tape cannot find is left out."""
    ring = model.bodies.waist_ring(body.posed_vertices)
    tape = BodyTape(body.posed_vertices, model.faces, body.joints, model.bodies.arm_mask, ring)
    try:
        return tape.measure(sex).cm
    except MeasureError:
        return {}
