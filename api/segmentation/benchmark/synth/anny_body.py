"""Anny bodies for the synthetic benchmark: sample, fit to a stature, pose, take joints.

Needs torch and the `anny` package (code Apache 2.0, assets CC0, ruling C5), which are
not in requirements.txt: see requirements-benchmark.txt. The default topology is
used; the non-commercial SMPL and SMPL-X topologies are never loaded. Phenotype
extrapolation is on, so `weight` can go past 1 to reach heavier bodies.
Frame: metres, z up, +x the body's left, the front faces -y.
"""

from dataclasses import dataclass

import anny
import numpy as np
import torch

from benchmark.body_truth import JOINTS, BodyTape

JOINT_BONES = {
    "pelvis": "root",
    "neck_base": "neck01",
    "skull_base": "head",
    "shoulder_l": "upperarm01.L",
    "shoulder_r": "upperarm01.R",
    "elbow_l": "lowerarm01.L",
    "elbow_r": "lowerarm01.R",
    "wrist_l": "wrist.L",
    "wrist_r": "wrist.R",
    "hip_l": "upperleg01.L",
    "hip_r": "upperleg01.R",
    "knee_l": "lowerleg01.L",
    "knee_r": "lowerleg01.R",
    "ankle_l": "foot.L",
    "ankle_r": "foot.R",
}
assert set(JOINT_BONES) == set(JOINTS)

ARM_BONE_PARTS = ("shoulder01", "upperarm", "lowerarm", "wrist", "finger", "metacarpal")

PHENOTYPES = ("gender", "age", "muscle", "weight", "height", "proportions")


@dataclass
class Body:
    params: dict[str, float]
    vertices: np.ndarray  # (V, 3) metres
    joints: dict[str, np.ndarray]
    pose: dict[str, torch.Tensor] | None = None


class AnnyBodies:
    def __init__(self, phenotypes: str = "default", local_changes: str = "none") -> None:
        self.model = anny.Anny(topology="anny", phenotypes=phenotypes, local_changes=local_changes, extrapolate_phenotypes=True).to(dtype=torch.float32)
        self.faces = self.model.faces.numpy().astype(np.int64)
        self.labels = list(self.model.bone_labels)
        self.region = self._regions()
        self.arm_mask = self._arm_mask()
        self.anthro = anny.Anthropometry(self.model)

    def _regions(self) -> np.ndarray:
        """Per vertex: 0 skin, 1 top (trunk and upper arms), 2 bottom (hips and thighs); the region holding most skinning weight."""
        top = ("spine", "clavicle", "shoulder01", "upperarm")
        bottom = ("pelvis", "upperleg", "root")
        of_bone = np.array([1 if any(p in lab for p in top) else 2 if any(p in lab for p in bottom) else 0 for lab in self.labels])
        w = self.model.vertex_bone_weights.numpy()
        idx = self.model.vertex_bone_indices.numpy()
        score = np.zeros((w.shape[0], 3))
        for r in range(3):
            score[:, r] = (w * (of_bone[idx] == r)).sum(axis=1)
        return score.argmax(axis=1)

    def _arm_mask(self) -> np.ndarray:
        """Per vertex: True when most of its skinning weight is on an arm bone (the clavicle counts as trunk)."""
        is_arm = np.array([any(p in lab for p in ARM_BONE_PARTS) for lab in self.labels])
        w = self.model.vertex_bone_weights.numpy()
        idx = self.model.vertex_bone_indices.numpy()
        return (w * is_arm[idx]).sum(axis=1) > 0.5

    def waist_ring(self, vertices: np.ndarray) -> tuple[float, float]:
        """The model's natural waist on a mesh: the ring's mean height and its girth, in metres."""
        girth = float(self.anthro.waist_circumference(torch.tensor(vertices, dtype=torch.float32)[None])[0])
        return float(vertices[list(self.anthro.waist_vertex_indices), 2].mean()), girth

    def tape(self, body: "Body") -> BodyTape:
        return BodyTape(body.vertices, self.faces, body.joints, self.arm_mask, self.waist_ring(body.vertices))

    def _shape(self, params: dict[str, float]) -> dict[str, torch.Tensor]:
        return {k: torch.tensor([float(v)]) for k, v in params.items()}

    def build(self, params: dict[str, float], pose: dict[str, torch.Tensor] | None = None) -> Body:
        with torch.no_grad():
            out = self.model(pose_parameters=pose, phenotype_kwargs=self._shape(params))
        poses = out["bone_poses"][0].numpy()
        joints = {name: poses[self.labels.index(bone)][:3, 3].astype(float) for name, bone in JOINT_BONES.items()}
        return Body(dict(params), out["vertices"][0].numpy().astype(float), joints, pose)

    def stature_m(self, params: dict[str, float]) -> float:
        with torch.no_grad():
            v = self.model(pose_parameters=None, phenotype_kwargs=self._shape(params))["vertices"][0]
        return float(v[:, 2].max() - v[:, 2].min())

    def fit_height(self, params: dict[str, float], stature_cm: float, tol_cm: float = 0.05) -> dict[str, float]:
        """Set the `height` parameter so the body is `stature_cm` tall (bisection; stature rises with it)."""
        lo, hi = 0.0, 1.0
        p = dict(params)
        for _ in range(24):
            p["height"] = (lo + hi) / 2
            h = self.stature_m(p) * 100
            if abs(h - stature_cm) <= tol_cm:
                break
            lo, hi = (p["height"], hi) if h < stature_cm else (lo, p["height"])
        return p


ARM_BONES = {"l": ("upperarm01.L", "lowerarm01.L", "wrist.L"), "r": ("upperarm01.R", "lowerarm01.R", "wrist.R")}


def _rotmat(rotvec: torch.Tensor) -> torch.Tensor:
    """Homogeneous 4x4 (batch 1) from an axis-angle vector (Rodrigues)."""
    theta = torch.sqrt((rotvec**2).sum() + 1e-12)
    k = rotvec / theta
    zero = torch.zeros(())
    kx = torch.stack([torch.stack([zero, -k[2], k[1]]), torch.stack([k[2], zero, -k[0]]), torch.stack([-k[1], k[0], zero])])
    r = torch.eye(3) + torch.sin(theta) * kx + (1 - torch.cos(theta)) * (kx @ kx)
    out = torch.eye(4)
    out = torch.cat([torch.cat([r, torch.zeros(3, 1)], dim=1), torch.tensor([[0.0, 0.0, 0.0, 1.0]])], dim=0)
    return out[None]


def arm_pose(bodies: AnnyBodies, params: dict[str, float], abduction_deg: float, steps: int = 80) -> dict[str, torch.Tensor]:
    """Pose deltas that hang both arms straight, `abduction_deg` out from the body's sides.

    Solved on the body itself: the shoulder and elbow rotations that bring the upper arm and
    the forearm onto the target direction in the body's frontal plane."""
    shape = bodies._shape(params)
    rv = {f"{b}_{s}": torch.zeros(3, requires_grad=True) for s in "lr" for b in ("up", "low")}
    opt = torch.optim.Adam(list(rv.values()), lr=0.08)
    a = np.radians(abduction_deg)
    target = {"l": torch.tensor([np.sin(a), 0.0, -np.cos(a)], dtype=torch.float32), "r": torch.tensor([-np.sin(a), 0.0, -np.cos(a)], dtype=torch.float32)}

    def pose_dict():
        out = {}
        for s in "lr":
            up, low, _ = ARM_BONES[s]
            out[up] = _rotmat(rv[f"up_{s}"])
            out[low] = _rotmat(rv[f"low_{s}"])
        return out

    for _ in range(steps):
        opt.zero_grad()
        o = bodies.model(pose_parameters=pose_dict(), phenotype_kwargs=shape)
        poses = o["bone_poses"][0]
        loss = 0.0
        for s in "lr":
            up, low, wr = ARM_BONES[s]
            h1, h2, h3 = (poses[bodies.labels.index(n)][:3, 3] for n in (up, low, wr))
            for seg in (h2 - h1, h3 - h2):
                loss = loss + (1 - torch.cosine_similarity(seg, target[s], dim=0))
        loss.backward()
        opt.step()
    return {k: v.detach() for k, v in pose_dict().items()}
