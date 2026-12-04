"""Tailor measurements (vault women 17 / men 14) read from a body mesh.

Girths are tape-style: the convex hull perimeter of a horizontal section. Lengths are
vertical drops from the high point of the shoulder, as the capture pipeline defines them.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .body import ARM, FOOT, HEAD, LEG, TORSO, Body
from .geometry import hull_perimeter, plane_section

WOMEN = (
    "shoulder", "bust", "under_bust", "bust_span", "waist", "hip", "shoulder_to_bust_point",
    "shoulder_to_under_bust", "shoulder_to_waist", "half_length", "waist_to_knee",
    "gown_length", "skirt_length", "trouser_length", "thigh", "knee", "sleeve_length", "sleeve_width",
)  # fmt: skip
MEN = (
    "shoulder", "chest", "waist", "top_length", "thigh", "hip", "knee", "shin",
    "waist_to_knee", "trouser_length", "trouser_inseam", "biceps", "sleeve_length", "neck",
)  # fmt: skip
# Advisory ranges in cm (docs/flows/vault.md section 2); the women's hip takes the men's hip range.
RANGES: dict[str, tuple[float, float]] = {
    "shoulder": (30, 60), "bust": (60, 160), "under_bust": (55, 140), "bust_span": (12, 30), "waist": (50, 150),
    "hip": (70, 160), "shoulder_to_bust_point": (18, 40), "shoulder_to_under_bust": (25, 50),
    "shoulder_to_waist": (30, 60), "half_length": (30, 70), "waist_to_knee": (40, 75), "gown_length": (90, 170),
    "skirt_length": (40, 120), "trouser_length": (80, 120), "thigh": (40, 90), "knee": (25, 60),
    "sleeve_length": (15, 70), "sleeve_width": (20, 50), "chest": (70, 160), "top_length": (55, 100),
    "shin": (20, 50), "trouser_inseam": (60, 95), "biceps": (20, 50), "neck": (25, 55),
}  # fmt: skip
HARD_RANGE = (10.0, 200.0)  # the vault rejects a value outside this
Z_AXIS = np.array([0.0, 0.0, 1.0])


@dataclass(frozen=True)
class Landmarks:
    hps: float
    bust: float
    under_bust: float
    waist: float
    hip: float
    crotch: float
    knee: float
    ankle: float
    floor: float


def girth_at(body: Body, z: float, groups: tuple[int, ...]) -> float:
    ok = np.isin(body.groups[body.faces], groups).all(1)
    p = plane_section(body.vertices, body.faces, ok, np.array([0.0, 0.0, z]), Z_AXIS)
    return hull_perimeter(p[:, :2]) if len(p) >= 3 else 0.0


def _profile(body: Body, zs: np.ndarray, groups: tuple[int, ...]) -> np.ndarray:
    return np.array([girth_at(body, z, groups) for z in zs])


def landmarks(body: Body) -> Landmarks:
    v = body.vertices
    tor = v[body.groups == TORSO]
    hps = float(tor[np.abs(tor[:, 0]) >= 7.0, 2].max())
    ok = np.isin(body.groups[body.faces], (TORSO, LEG, FOOT)).all(1)
    # crotch: highest height where no section point lies on the centre plane
    crotch = None
    for z in np.arange(body.joint("upperleg01.L")[2] + 5.0, body.joint("lowerleg01.L")[2], -0.5):
        p = plane_section(v, body.faces, ok, np.array([0.0, 0.0, z]), Z_AXIS)
        if len(p) and np.abs(p[:, 0]).min() > 0.4:
            crotch = float(z)
            break
    assert crotch is not None
    knee = float(body.joint("lowerleg01.L")[2])
    ankle = float(body.joint("foot.L")[2])
    # bust: most forward torso point between the armpit and the waist
    chest = tor[(tor[:, 2] > hps - 30.0) & (tor[:, 2] < hps - 8.0)]
    bust = float(chest[chest[:, 1].argmin(), 2])
    zs = np.arange(crotch + 4.0, bust - 2.0, 0.5)
    prof = _profile(body, zs, (TORSO,))
    ub_zone = (zs > bust - 11.0) & (zs < bust - 3.0)
    under_bust = float(zs[ub_zone][prof[ub_zone].argmin()])
    waist_zone = (zs > crotch + 0.3 * (bust - crotch)) & (zs < under_bust - 4.0)
    waist = float(zs[waist_zone][prof[waist_zone].argmin()])
    hz = np.arange(crotch + 1.0, waist - 6.0, 0.5)
    hip = float(hz[_profile(body, hz, (TORSO, LEG)).argmax()])
    return Landmarks(hps, bust, under_bust, waist, hip, crotch, knee, ankle, body.floor_z)


def _limb_girth(body: Body, z: float, side: str) -> float:
    ok = np.isin(body.groups[body.faces], (LEG,)).all(1)
    p = plane_section(body.vertices, body.faces, ok, np.array([0.0, 0.0, z]), Z_AXIS)
    p = p[p[:, 0] > 0] if side == "L" else p[p[:, 0] < 0]
    return hull_perimeter(p[:, :2])


def _arm_girth(body: Body, frac: float) -> float:
    s, e = body.joint("upperarm01.L"), body.joint("lowerarm01.L")
    o, a = s + frac * (e - s), (e - s) / np.linalg.norm(e - s)
    ok = np.isin(body.groups[body.faces], (ARM,)).all(1)
    p = plane_section(body.vertices, body.faces, ok, o, a)
    p = p[np.linalg.norm(p - o, axis=1) < 14.0]
    u = np.cross(a, [0.0, 1.0, 0.0])
    u /= np.linalg.norm(u)
    w = np.cross(a, u)
    return hull_perimeter(np.stack([(p - o) @ u, (p - o) @ w], axis=1))


def measure_body(body: Body, sex: str | None = None) -> dict[str, float]:
    """Every vault measure of the sex's template (women 18 with hip, men 14)."""
    sex = sex or body.sex
    lm = landmarks(body)
    tor = body.group_points(TORSO, ARM)
    near = tor[(np.abs(tor[:, 2] - body.joint("upperarm01.L")[2]) < 2.0)]
    shoulder = float(near[:, 0].max() - near[:, 0].min()) - 4.0
    elbow_len = float(np.linalg.norm(body.joint("lowerarm01.L") - body.joint("upperarm01.L")) + np.linalg.norm(body.joint("wrist.L") - body.joint("lowerarm01.L")))
    hip_girth = girth_at(body, lm.hip, (TORSO, LEG))
    thigh_z = lm.crotch - 4.0
    knee_g = _limb_girth(body, lm.knee, "L")
    thigh_g = _limb_girth(body, thigh_z, "L")
    biceps = _arm_girth(body, 0.5)
    drop = lambda z: lm.hps - z  # noqa: E731
    half_length = drop(lm.hip)
    sleeve = elbow_len + 2.0
    common = {
        "shoulder": shoulder,
        "waist": girth_at(body, lm.waist, (TORSO,)),
        "thigh": thigh_g,
        "knee": knee_g,
        "sleeve_length": sleeve,
        "trouser_length": lm.waist - lm.ankle,
        "waist_to_knee": lm.waist - lm.knee,
        "hip": hip_girth,
    }
    if sex == "female":
        chest = body.group_points(TORSO)
        band = chest[np.abs(chest[:, 2] - lm.bust) < 1.5]
        left, right = band[band[:, 0] > 0], band[band[:, 0] < 0]
        span = float(left[left[:, 1].argmin(), 0] - right[right[:, 1].argmin(), 0])
        out = {
            **common,
            "bust": girth_at(body, lm.bust, (TORSO,)),
            "under_bust": girth_at(body, lm.under_bust, (TORSO,)),
            "bust_span": span,
            "shoulder_to_bust_point": drop(lm.bust),
            "shoulder_to_under_bust": drop(lm.under_bust),
            "shoulder_to_waist": drop(lm.waist),
            "half_length": half_length,
            "gown_length": drop(lm.ankle),
            "skirt_length": lm.waist - lm.ankle,
            "sleeve_width": biceps,
        }
        keys = WOMEN
    else:
        out = {
            **common,
            "chest": girth_at(body, lm.bust, (TORSO,)),
            "top_length": 1.35 * half_length,
            "shin": lm.knee - lm.ankle,
            "trouser_inseam": lm.crotch - lm.ankle,
            "biceps": biceps,
            "neck": girth_at(body, body.joint("neck01")[2] + 3.0, (TORSO, HEAD)),
        }
        keys = MEN
    return {k: round(float(out[k]), 1) for k in keys}
