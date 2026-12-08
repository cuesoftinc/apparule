"""Measures the fitted body with the benchmark's tailor tape (benchmark.body_truth.BodyTape), the code that tapes the truth.

The tape is laid on the body with both arms hanging (anny_fit.body.DOWN_DEG), the posture a tailor and ANSUR II tape in and the one the
synthetic truth is taped in, whatever pose the photo shows; the front-photo pose is kept for the overlay and for comparison.
"""

from dataclasses import dataclass

import numpy as np
import torch

from anny_fit.body import ARM_BONES, FitModel
from anny_fit.refine import Refinement
from benchmark.body_truth import BodyTape, MeasureError

POSES = ("down", "front")


@dataclass
class FittedBody:
    posed_vertices: np.ndarray  # (V, 3) metres, in the front photo's arm pose, scaled to the stature
    rest_vertices: np.ndarray  # (V, 3) metres, the same shape in Anny's own rest pose
    joints: dict[str, np.ndarray]  # of the front-pose body
    scale: float  # the stature correction applied to every mesh (the stated height over the mesh's)
    down_vertices: np.ndarray | None = None  # (V, 3) metres, the same shape with both arms hanging DOWN_DEG from the sides
    down_joints: dict[str, np.ndarray] | None = None


def shape_kwargs(shape: dict[str, float]) -> dict[str, torch.Tensor]:
    return {k: torch.tensor([float(v)]) for k, v in shape.items()}


def _scaled(a: np.ndarray, scale: float, floor_z: float) -> np.ndarray:
    out = a * scale
    out[..., 2] -= floor_z * scale - floor_z
    return out


def build_shape(model: FitModel, shape: dict[str, float], stature_m: float, front_rotvec: np.ndarray | None = None) -> FittedBody:
    """One body in three poses (the front photo's arms, rest, arms hanging), every mesh scaled so the stature is exactly `stature_m`.
    Without a front pose the arms-down body stands in for it."""
    kw = shape_kwargs(shape)
    down = model.hang_arms(kw)[0]
    with torch.no_grad():
        front = down if front_rotvec is None else torch.tensor(front_rotvec, dtype=torch.float32)
        arms = torch.stack([front, torch.zeros(len(ARM_BONES), 3), down])[None]  # front, rest, down
        out = model.forward(kw, arms)
    v, r, d = (out["vertices"][k].numpy().astype(float) for k in range(3))
    floor = v[:, 2].min()
    scale = stature_m / (v[:, 2].max() - floor)
    joints = {k: _scaled(p.copy(), scale, floor) for k, p in model.joints(out["bone_poses"][0]).items()}
    d_floor = d[:, 2].min()
    d_joints = {k: _scaled(p.copy(), scale, d_floor) for k, p in model.joints(out["bone_poses"][2]).items()}
    return FittedBody(_scaled(v, scale, floor), _scaled(r, scale, r[:, 2].min()), joints, float(scale), _scaled(d, scale, d_floor), d_joints)


def build_body(model: FitModel, fit: Refinement, stature_m: float) -> FittedBody:
    """The refined body: posed like the front photo, at rest and with the arms hanging."""
    return build_shape(model, fit.shape, stature_m, fit.arm_rotvec[0])


def tape_measure(model: FitModel, body: FittedBody, sex: str, pose: str = "down") -> dict[str, float]:
    """Every field of the sex's template, taped on the fitted body with the arms hanging (`down`) or in the front photo's pose (`front`);
    a field the tape cannot find is left out."""
    if pose not in POSES:
        raise ValueError(f"pose is one of {POSES}")
    if pose == "down" and body.down_vertices is None:
        raise ValueError("the body was built without its arms-down pose")
    v, j = (body.down_vertices, body.down_joints) if pose == "down" else (body.posed_vertices, body.joints)
    tape = BodyTape(v, model.faces, j, model.bodies.arm_mask, model.bodies.waist_ring(v))
    try:
        return tape.measure(sex).cm
    except MeasureError:
        return {}
