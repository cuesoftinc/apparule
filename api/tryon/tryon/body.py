"""A posed body mesh with vertex groups and joint positions.

Units are centimetres. Axes follow Anny: z up, the person faces -y, their
left is +x. Export converts to glTF (y up, facing +z).
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

TORSO, ARM, HAND, LEG, FOOT, HEAD = range(6)


@dataclass
class Body:
    name: str
    vertices: np.ndarray  # (N, 3) cm
    faces: np.ndarray  # (F, 3) int
    groups: np.ndarray  # (N,) int, one of the group constants
    joints: dict[str, np.ndarray]  # posed joint heads, cm
    params: dict[str, float] = field(default_factory=dict)
    sex: str = "female"
    pose: dict[str, np.ndarray] = field(default_factory=dict)  # axis-angle rotation of each posed arm bone; not saved

    @property
    def height(self) -> float:
        return float(self.vertices[:, 2].max() - self.vertices[:, 2].min())

    @property
    def floor_z(self) -> float:
        return float(self.vertices[:, 2].min())

    def joint(self, name: str) -> np.ndarray:
        return self.joints[name]

    def group_points(self, *groups: int) -> np.ndarray:
        return self.vertices[np.isin(self.groups, groups)]

    def normals(self) -> np.ndarray:
        v, f = self.vertices, self.faces
        fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
        n = np.zeros_like(v)
        for k in range(3):
            np.add.at(n, f[:, k], fn)
        return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)

    def save(self, path: Path) -> None:
        np.savez_compressed(
            path,
            vertices=self.vertices,
            faces=self.faces,
            groups=self.groups,
            joint_names=np.array(list(self.joints)),
            joint_xyz=np.array(list(self.joints.values())),
            name=self.name,
            sex=self.sex,
            params_keys=np.array(list(self.params)),
            params_vals=np.array(list(self.params.values())),
        )

    @classmethod
    def load(cls, path: Path) -> Body:
        z = np.load(path, allow_pickle=False)
        return cls(
            name=str(z["name"]),
            vertices=z["vertices"],
            faces=z["faces"],
            groups=z["groups"],
            joints={str(k): v for k, v in zip(z["joint_names"], z["joint_xyz"], strict=True)},
            params={str(k): float(v) for k, v in zip(z["params_keys"], z["params_vals"], strict=True)},
            sex=str(z["sex"]),
        )
