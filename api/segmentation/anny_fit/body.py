"""The Anny model: the batched, differentiable FitModel the refinement drives, and the BodyBuilder that makes one body from shape parameters.

The tape is benchmark/body_truth.py, the same code that tapes the synthetic truth. Needs torch and anny (requirements-benchmark.txt);
the default topology only (ruling C5): never smplx or smpl.
"""

import anny
import numpy as np
import torch
import warp

from benchmark.synth.anny_body import JOINT_BONES, AnnyBodies

# Under warp's default -march=native its CPU kernel cache is keyed by the host's CPU features, so the skinning kernel the image build
# compiles would be compiled again on Cloud Run's CPU at every cold start. Without it the key is only LLVM's version and the target
# triple, the same on every x86-64 host (20 skinning passes: 0.71 s against 0.68 s native).
warp.config.cpu_compiler_flags = " ".join(f for f in (warp.config.cpu_compiler_flags or "").split() if f != "-march=native")

PHENOTYPES = ("gender", "age", "muscle", "weight", "height", "proportions", "cupsize", "firmness")
RACES = ("african", "asian", "caucasian")
RANGES = {"age": (0.0, 1.0), "muscle": (0.0, 1.0), "weight": (0.0, 3.0), "proportions": (0.0, 1.0), "cupsize": (0.0, 1.0), "firmness": (0.0, 1.0)}
GENDER_SIDE = {"women": (0.5, 1.0), "men": (0.0, 0.5), "neutral": (0.35, 0.65)}  # the template's sex bounds the predicted gender to its side
# The four bones a photo pose moves: upper arm and forearm, left then right.
ARM_BONES = ("upperarm01.L", "lowerarm01.L", "upperarm01.R", "lowerarm01.R")
# The tape's posture (ANSUR II's standing position, handbook 6.4): both arms straight and hanging, this far out from the sides so an arm
# stays off the hip of a heavy body. Every measure is taped on the body in this pose, the truth and the estimate alike.
DOWN_DEG = 5.0
HANG_STEPS = 150
# (Anny COCO keypoint, MediaPipe landmark index, weight)
KEYPOINTS = (
    ("nose", 0, 0.6),
    ("left_shoulder", 11, 1.0),
    ("right_shoulder", 12, 1.0),
    ("left_elbow", 13, 1.0),
    ("right_elbow", 14, 1.0),
    ("left_wrist", 15, 1.0),
    ("right_wrist", 16, 1.0),
    ("left_hip", 23, 1.0),
    ("right_hip", 24, 1.0),
    ("left_knee", 25, 1.0),
    ("right_knee", 26, 1.0),
    ("left_ankle", 27, 1.0),
    ("right_ankle", 28, 1.0),
    ("left_heel", 29, 0.5),
    ("right_heel", 30, 0.5),
    ("left_big_toe", 31, 0.5),
    ("right_big_toe", 32, 0.5),
)


def rotation_matrices(rotvec: torch.Tensor) -> torch.Tensor:
    """Homogeneous 4x4 matrices (..., 4, 4) from axis-angle vectors (..., 3), Rodrigues, differentiable at zero."""
    theta = torch.sqrt((rotvec**2).sum(-1, keepdim=True) + 1e-12)
    k = rotvec / theta
    zero = torch.zeros_like(k[..., 0])
    kx = torch.stack(
        [
            torch.stack([zero, -k[..., 2], k[..., 1]], dim=-1),
            torch.stack([k[..., 2], zero, -k[..., 0]], dim=-1),
            torch.stack([-k[..., 1], k[..., 0], zero], dim=-1),
        ],
        dim=-2,
    )
    th = theta[..., None]
    r = torch.eye(3, dtype=rotvec.dtype) + torch.sin(th) * kx + (1 - torch.cos(th)) * (kx @ kx)
    out = torch.zeros(*rotvec.shape[:-1], 4, 4, dtype=rotvec.dtype)
    out[..., :3, :3] = r
    out[..., 3, 3] = 1.0
    return out


def hang_arms(model, shape: dict[str, torch.Tensor], deg: float = DOWN_DEG, steps: int = HANG_STEPS) -> torch.Tensor:
    """Arm rotations (R, 4, 3) for ARM_BONES that hang both arms of every body of an Anny `model` straight, `deg` out from its sides in the
    frontal plane: the loss of benchmark.synth.anny_body.arm_pose (each upper arm and forearm onto the target direction), solved on the bone
    poses alone, so the rest body is built once, nothing is skinned while solving and it runs to convergence (under 0.05 degrees)."""
    _, pheno, loc, facial = model.get_tensor_inputs(None, shape, None, None)
    with torch.no_grad():
        bones = model.get_rest_model(model._get_phenotype_blendshape_coefficients(pheno, loc, facial))["rest_bone_poses"]
    a = np.radians(deg)
    target = torch.tensor([[np.sin(a), 0.0, -np.cos(a)], [-np.sin(a), 0.0, -np.cos(a)]], dtype=torch.float32)
    chain = [[model.bone_labels.index(b) for b in (f"upperarm01.{s}", f"lowerarm01.{s}", f"wrist.{s}")] for s in "LR"]
    rv = torch.zeros(bones.shape[0], len(ARM_BONES), 3, requires_grad=True)
    opt = torch.optim.Adam([rv], lr=0.08)
    for _ in range(steps):
        opt.zero_grad()
        _, poses = model.get_bone_transforms(arm_pose_dict(rv), bones)
        loss = 0.0
        for side, (up, low, wrist) in enumerate(chain):
            heads = poses[:, [up, low, wrist], :3, 3]
            for seg in (heads[:, 1] - heads[:, 0], heads[:, 2] - heads[:, 1]):
                loss = loss + (1 - torch.cosine_similarity(seg, target[side].expand_as(seg), dim=-1)).sum()
        loss.backward()
        opt.step()
    return rv.detach()


def arm_pose_dict(rotvec: torch.Tensor) -> dict[str, torch.Tensor]:
    """Anny pose parameters for ARM_BONES from rotations (R, 4, 3): bone -> (R, 4, 4)."""
    return dict(zip(ARM_BONES, rotation_matrices(rotvec).unbind(dim=1), strict=True))


class FitModel:
    """One Anny model, its COCO keypoint regressor and the tape's helpers (arm mask, waist ring)."""

    def __init__(self, local_changes: str = "none") -> None:
        self.bodies = AnnyBodies(phenotypes="all", local_changes=local_changes)
        self.model = self.bodies.model
        self.faces = self.bodies.faces
        self.keypoints = anny.KeypointsRegressor.coco(self.model, labels=[k for k, _, _ in KEYPOINTS]).to(dtype=torch.float32)
        self.bone_index = {b: self.model.bone_labels.index(b) for b in JOINT_BONES.values()}
        self.local_labels = list(getattr(self.model, "local_change_labels", []))
        for p in self.model.parameters():
            p.requires_grad_(False)

    def forward(self, shape: dict[str, torch.Tensor], arm_rotvec: torch.Tensor, local: torch.Tensor | None = None) -> dict[str, torch.Tensor]:
        """Bodies for a batch of shapes, each posed once per view. shape: name -> (R,); arm_rotvec: (R, V, 4, 3) for ARM_BONES;
        local: (R, L) or None. The rest model is computed once per shape. Returns vertices and keypoints of shape (V*R, N, 3),
        view-major, and bone_poses (V*R, J, 4, 4)."""
        _, pheno, loc, facial = self.model.get_tensor_inputs(None, shape, local, None)
        rest = self.model.get_rest_model(self.model._get_phenotype_blendshape_coefficients(pheno, loc, facial))
        verts, poses = [], []
        for v in range(arm_rotvec.shape[1]):
            pose = dict(zip(ARM_BONES, rotation_matrices(arm_rotvec[:, v]).unbind(dim=1), strict=True))
            transforms, bone_poses = self.model.get_bone_transforms(pose, rest["rest_bone_poses"])
            verts.append(self.model.get_skinned_vertices(rest["rest_vertices"], transforms))
            poses.append(bone_poses)
        vertices = torch.cat(verts)
        return {"vertices": vertices, "keypoints": self.keypoints({"vertices": vertices}), "bone_poses": torch.cat(poses)}

    def hang_arms(self, shape: dict[str, torch.Tensor], deg: float = DOWN_DEG, steps: int = HANG_STEPS) -> torch.Tensor:
        """Arm rotations (R, 4, 3) for ARM_BONES that hang both arms of every body in the batch straight, `deg` out from its sides."""
        return hang_arms(self.model, shape, deg, steps)

    def joints(self, bone_poses: torch.Tensor) -> dict[str, np.ndarray]:
        return {name: bone_poses[self.bone_index[bone]][:3, 3].detach().numpy().astype(float) for name, bone in JOINT_BONES.items()}

    def stature(self, shape: dict[str, torch.Tensor]) -> torch.Tensor:
        with torch.no_grad():
            v = self.model(pose_parameters=None, phenotype_kwargs=shape)["vertices"]
        return v[..., 2].amax(-1) - v[..., 2].amin(-1)

    def fit_height(self, shape: dict[str, torch.Tensor], stature_m: torch.Tensor, steps: int = 14) -> dict[str, torch.Tensor]:
        """Set the `height` parameter of every batch element so its rest body is `stature_m` tall (batched bisection)."""
        lo, hi = torch.full_like(stature_m, -0.5), torch.full_like(stature_m, 1.5)
        shape = dict(shape)
        for _ in range(steps):
            mid = (lo + hi) / 2
            shape["height"] = mid
            taller = self.stature(shape) > stature_m
            hi = torch.where(taller, mid, hi)
            lo = torch.where(taller, lo, mid)
        shape["height"] = (lo + hi) / 2
        return shape


class BodyBuilder:
    def __init__(self, model: FitModel | None = None) -> None:
        self.model = model or FitModel()
        self.bodies = self.model.bodies

    def phenotype(self, sex: str, fitted: dict[str, float]) -> dict[str, float]:
        """The full parameter set for a sex from the fitted ones: clipped to the model's trained ranges and the sex's side of the gender
        axis, race shares summing to one."""
        lo, hi = GENDER_SIDE[sex]
        p = {"gender": float(np.clip(fitted["gender"], lo, hi)), "height": 0.5}
        for k, (a, b) in RANGES.items():
            p[k] = float(np.clip(fitted[k], a, b))
        race = np.clip([fitted["african"], fitted["asian"], 1.0 - fitted["african"] - fitted["asian"]], 0.0, None)
        race = race / race.sum() if race.sum() > 0 else np.full(3, 1 / 3)
        p["african"], p["asian"], p["caucasian"] = (float(x) for x in race)
        return p

    def shape(self, sex: str, fitted: dict[str, float], stature_cm: float) -> dict[str, float]:
        """Every phenotype parameter of the body, the height solved so its rest body is `stature_cm` tall."""
        params = self.bodies.fit_height(self.phenotype(sex, fitted), stature_cm)
        return {k: float(v) for k, v in params.items()}
