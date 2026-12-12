"""Bodies from the Anny parametric model (NAVER Labs; code Apache 2.0, assets CC0).

Needs torch and anny, which the unit tests do not: they use `mannequin.py`.
"""

from __future__ import annotations

import itertools

import numpy as np

from .body import ARM, FOOT, HAND, HEAD, LEG, TORSO, Body

POSE_TOLERANCE = 0.002  # m; the elbow and the wrist must land this close to where the pose puts them
POSE_STARTS = 0.6  # rad; spread of the restart rotations when the rest pose is not near enough
POSE_LIMIT = 1.2  # rad; the arms start from the rest pose, so a larger turn is a flipped solution
POSE_PULL = 2e-4  # m per rad pulling the arm rotations towards the rest pose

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


class PoseError(RuntimeError):
    """The arm did not reach the pose asked for."""


def _fit_rotation(resid, label: str):
    """Smallest axis-angle vector that zeroes `resid`: from the rest pose first, then from rotations spread about it.

    The small pull towards zero keeps the arm from twisting about its own axis, which the position targets leave free.
    """
    from scipy.optimize import least_squares

    starts = [np.zeros(3)] + sorted((np.array(c) * POSE_STARTS for c in itertools.product((-1.0, 0.0, 1.0), repeat=3) if any(c)), key=np.linalg.norm)
    best_err, best_x = np.inf, np.zeros(3)
    for x0 in starts:
        sol = least_squares(
            lambda x: np.concatenate([resid(x), POSE_PULL * x]), x0, diff_step=1e-2, bounds=(-POSE_LIMIT, POSE_LIMIT), max_nfev=100, xtol=1e-12, ftol=1e-12, gtol=1e-12
        )
        err = float(np.abs(resid(sol.x)).max()) if np.linalg.norm(sol.x) <= POSE_LIMIT else np.inf
        if err < best_err:
            best_err, best_x = err, sol.x
        if err < POSE_TOLERANCE / 4:
            break
    if best_err > POSE_TOLERANCE:
        raise PoseError(f"{label} is {best_err * 100:.2f} cm from its target after {len(starts)} starts; the arm pose did not converge")
    return best_x


NEUTRAL_MODEL = dict(topology="anny", phenotypes="default", local_changes="none")
LOOK_MODEL = dict(topology="anny", phenotypes="all", local_changes="default", facial_actions="all")


def build_anny_body(name: str, sex: str, params: dict[str, float], arm_angle_deg: float = 28.0, look: dict | None = None) -> Body:
    """Pose arms straight at `arm_angle_deg` from vertical and return the body in cm.

    `look` gives the body a person's face and morphology, the model the 3D body exporter uses:
    {"phenotype": extra phenotype values (race weights), "local_changes_kwargs": face, "facial_actions": expression}.
    Without it the body is the neutral, faceless one the measurements and fit tests run on.
    """
    import torch
    from anny import Anny

    if look is None:
        model = Anny(**NEUTRAL_MODEL).to(dtype=torch.float32)
        extra: dict[str, dict[str, float]] = {}
    else:
        model = Anny(**LOOK_MODEL).to(dtype=torch.float32)
        extra = {"local_changes_kwargs": dict(look.get("local_changes_kwargs", {})), "facial_actions": dict(look.get("facial_actions", {}))}
    labels = model.bone_labels
    idx = {k: labels.index(k) for k in labels}
    pheno = {k: float(params.get(k, 0.5)) for k in PHENOTYPES}
    if look is not None:
        pheno.update({"cupsize": 0.5, "firmness": 0.5, **look.get("phenotype", {})})

    def forward(arm_rot: dict[str, np.ndarray]):
        pose = torch.eye(4)[None, None].repeat(1, model.bone_count, 1, 1)
        for bone, vec in arm_rot.items():
            ang = float(np.linalg.norm(vec))
            if ang > 1e-9:
                pose[0, idx[bone], :3, :3] = torch.tensor(_rot(vec, ang), dtype=torch.float32)
        with torch.no_grad():
            return model(pose_parameters=pose, phenotype_kwargs=pheno, **extra)

    def head(out, bone):
        return out["bone_poses"][0, idx[bone], :3, 3].numpy().astype(float)

    rest = forward({})
    alpha = np.deg2rad(arm_angle_deg)
    rots: dict[str, np.ndarray] = {}

    def pose_arm(side: str, sign: float) -> None:
        upper, lower, wrist = f"upperarm01.{side}", f"lowerarm01.{side}", f"wrist.{side}"
        s, e, w = (head(rest, b) for b in (upper, lower, wrist))
        l1, l2 = np.linalg.norm(e - s), np.linalg.norm(w - e)
        d = np.array([sign * np.sin(alpha), 0.0, -np.cos(alpha)])
        elbow, hand = s + l1 * d, s + l1 * d + l2 * d
        rots[upper] = _fit_rotation(lambda x: head(forward({upper: x}), lower) - elbow, f"{upper} elbow")
        rots[lower] = _fit_rotation(lambda x: head(forward({upper: rots[upper], lower: x}), wrist) - hand, f"{lower} wrist")

    pose_arm("L", 1.0)
    pose_arm("R", -1.0)
    out = forward(rots)
    wl, wr = head(out, "wrist.L"), head(out, "wrist.R")
    asym = float(np.abs(np.array([wl[0] + wr[0], wl[1] - wr[1], wl[2] - wr[2]])).max())
    if asym > 2 * POSE_TOLERANCE:
        raise PoseError(f"the two wrists are {asym * 100:.2f} cm from mirror images; the arm pose is asymmetric")

    v = out["vertices"][0].numpy().astype(float) * 100.0
    dominant = model.vertex_bone_indices[np.arange(v.shape[0]), model.vertex_bone_weights.argmax(1)]
    groups = np.array([_group_of(labels[int(b)]) for b in dominant.numpy()])
    joints = {j: head(out, j) * 100.0 for j in _JOINTS}
    return Body(name, v, model.faces.numpy().astype(np.int64), groups, joints, pheno, sex, {b: r.copy() for b, r in rots.items()})


# Three adult bodies per sex, deliberately different in height and build.
PRESETS: dict[str, tuple[str, dict[str, float]]] = {
    "f_average": ("female", dict(gender=1.0, age=0.5, muscle=0.5, weight=0.5, height=0.57, proportions=0.5)),
    "f_petite_curvy": ("female", dict(gender=1.0, age=0.5, muscle=0.35, weight=0.85, height=0.46, proportions=0.5)),
    "f_tall_slim": ("female", dict(gender=1.0, age=0.5, muscle=0.4, weight=0.2, height=0.7, proportions=0.5)),
    "m_average": ("male", dict(gender=0.0, age=0.5, muscle=0.5, weight=0.5, height=0.56, proportions=0.5)),
    "m_tall_athletic": ("male", dict(gender=0.0, age=0.5, muscle=0.8, weight=0.55, height=0.68, proportions=0.5)),
    "m_stocky": ("male", dict(gender=0.0, age=0.5, muscle=0.45, weight=0.9, height=0.49, proportions=0.5)),
}
