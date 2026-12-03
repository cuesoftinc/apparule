"""Bodies from the Anny parametric model (NAVER Labs; code Apache 2.0, assets CC0).

Needs torch and anny, which the unit tests do not: they use `mannequin.py`.
"""

from __future__ import annotations

import numpy as np

from .body import ARM, FOOT, HAND, HEAD, LEG, TORSO, Body

PHENOTYPES = ("gender", "age", "muscle", "weight", "height", "proportions")
_JOINTS = (
    "pelvis.L", "upperleg01.L", "lowerleg01.L", "foot.L", "toe1-1.L",
    "upperleg01.R", "lowerleg01.R", "foot.R",
    "spine01", "spine03", "clavicle.L", "clavicle.R",
    "shoulder01.L", "shoulder01.R", "upperarm01.L", "upperarm01.R",
    "lowerarm01.L", "lowerarm01.R", "wrist.L", "wrist.R", "neck01", "head",
)  # fmt: skip


def _group_of(label: str) -> int:
    if label.startswith(("neck", "head", "eye")):
        return HEAD
    if label.startswith(("finger", "metacarpal")):
        return HAND
    if label.startswith(("shoulder", "upperarm", "lowerarm", "wrist")):
        return ARM
    if label.startswith(("toe", "foot")):
        return FOOT
    if label.startswith(("upperleg", "lowerleg")):
        return LEG
    return TORSO


def _rot(axis: np.ndarray, angle: float) -> np.ndarray:
    axis = axis / np.linalg.norm(axis)
    k = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    return np.eye(3) + np.sin(angle) * k + (1 - np.cos(angle)) * k @ k


def build_anny_body(name: str, sex: str, params: dict[str, float], arm_angle_deg: float = 28.0) -> Body:
    """Pose arms straight at `arm_angle_deg` from vertical and return the body in cm."""
    import torch
    from anny import Anny
    from scipy.optimize import least_squares

    model = Anny(topology="anny", phenotypes="default", local_changes="none").to(dtype=torch.float32)
    labels = model.bone_labels
    idx = {k: labels.index(k) for k in labels}
    pheno = {k: float(params.get(k, 0.5)) for k in PHENOTYPES}

    def forward(arm_rot: dict[str, np.ndarray]):
        pose = torch.eye(4)[None, None].repeat(1, model.bone_count, 1, 1)
        for bone, vec in arm_rot.items():
            ang = float(np.linalg.norm(vec))
            if ang > 1e-9:
                pose[0, idx[bone], :3, :3] = torch.tensor(_rot(vec, ang), dtype=torch.float32)
        with torch.no_grad():
            return model(pose_parameters=pose, phenotype_kwargs=pheno)

    def head(out, bone):
        return out["bone_poses"][0, idx[bone], :3, 3].numpy().astype(float)

    rest = forward({})
    alpha = np.deg2rad(arm_angle_deg)
    rots: dict[str, np.ndarray] = {}
    for side, sign in (("L", 1.0), ("R", -1.0)):
        s, e, w = (head(rest, f"{b}.{side}") for b in ("upperarm01", "lowerarm01", "wrist"))
        l1, l2 = np.linalg.norm(e - s), np.linalg.norm(w - e)
        d = np.array([sign * np.sin(alpha), 0.0, -np.cos(alpha)])
        te, tw = s + l1 * d, s + l1 * d + l2 * d

        def resid(x, side=side, te=te, tw=tw):
            out = forward({f"upperarm01.{side}": x[:3], f"lowerarm01.{side}": x[3:]})
            return np.concatenate([head(out, f"lowerarm01.{side}") - te, head(out, f"wrist.{side}") - tw])

        sol = least_squares(resid, np.zeros(6), diff_step=1e-2, max_nfev=40)
        rots[f"upperarm01.{side}"], rots[f"lowerarm01.{side}"] = sol.x[:3], sol.x[3:]
    out = forward(rots)

    v = out["vertices"][0].numpy().astype(float) * 100.0
    dominant = model.vertex_bone_indices[np.arange(v.shape[0]), model.vertex_bone_weights.argmax(1)]
    groups = np.array([_group_of(labels[int(b)]) for b in dominant.numpy()])
    joints = {j: head(out, j) * 100.0 for j in _JOINTS}
    return Body(name, v, model.faces.numpy().astype(np.int64), groups, joints, pheno, sex)


# Three adult bodies per sex, deliberately different in height and build.
PRESETS: dict[str, tuple[str, dict[str, float]]] = {
    "f_average": ("female", dict(gender=1.0, age=0.5, muscle=0.5, weight=0.5, height=0.57, proportions=0.5)),
    "f_petite_curvy": ("female", dict(gender=1.0, age=0.5, muscle=0.35, weight=0.85, height=0.46, proportions=0.5)),
    "f_tall_slim": ("female", dict(gender=1.0, age=0.5, muscle=0.4, weight=0.2, height=0.7, proportions=0.5)),
    "m_average": ("male", dict(gender=0.0, age=0.5, muscle=0.5, weight=0.5, height=0.56, proportions=0.5)),
    "m_tall_athletic": ("male", dict(gender=0.0, age=0.5, muscle=0.8, weight=0.55, height=0.68, proportions=0.5)),
    "m_stocky": ("male", dict(gender=0.0, age=0.5, muscle=0.45, weight=0.9, height=0.49, proportions=0.5)),
}
