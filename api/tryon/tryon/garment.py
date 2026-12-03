"""Fit a draft to a body: loft the shells, mesh them, keep clear of the skin."""

from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
from scipy.interpolate import PchipInterpolator

from .body import FOOT, LEG, TORSO, Body
from .draft import Draft
from .geometry import RING_COLUMNS, phis
from .loft import Panel, Shell, body_rings, level_index, ring_points3d, solve_rings, vertical_stations
from .measure import Landmarks, landmarks
from .mesh import BodyField, GarmentMesh, build_mesh

K = RING_COLUMNS
ROW_STEP = 0.5  # cm between stations
ROWS = 150


def _at(zs: np.ndarray, arr: np.ndarray, z: float) -> float:
    return float(np.interp(z, zs[::-1], arr[::-1]))


def _column_angles() -> np.ndarray:
    ph = np.degrees(phis(K))
    return np.minimum(ph, 360.0 - ph)


def circular_smooth(a: np.ndarray, width: int = 3) -> np.ndarray:
    pad = np.concatenate([a[-width:], a, a[:width]])
    ker = np.ones(2 * width + 1) / (2 * width + 1)
    return np.convolve(pad, ker, mode="same")[width:-width]


def _cols(deg: float) -> int:
    return int(round(deg / (360.0 / K)))


def panels_six() -> list[Panel]:
    c = lambda d: _cols(d)  # noqa: E731
    return [
        Panel("Centre front", (-c(35)) % K, c(35), 1),
        Panel("Side front", c(35), c(90), 2),
        Panel("Side back", c(90), c(145), 2),
        Panel("Centre back", c(145), c(215), 1),
    ]


def _panel_list_with_mirror() -> list[Panel]:
    # six physical panels; mirrored pairs share one pattern piece (cut 2, mirror)
    c = _cols
    return [
        Panel("Centre front", (-c(35)) % K, c(35)),
        Panel("Side front L", c(35), c(90)),
        Panel("Side back L", c(90), c(145)),
        Panel("Centre back", c(145), c(215)),
        Panel("Side back R", c(215), c(270)),
        Panel("Side front R", c(270), (-c(35)) % K),
    ]


@dataclass
class Garment:
    draft: Draft
    body_name: str
    shells: list[Shell]
    mesh: GarmentMesh
    lm: Landmarks
    corrected_vertices: int = 0
    min_clearance: float = 0.0
    params: dict = field(default_factory=dict)

    @property
    def vertices(self) -> np.ndarray:
        return self.mesh.vertices


def finalize(draft: Draft, body: Body, shells: list[Shell], lm: Landmarks, extra: dict | None = None) -> Garment:
    mesh = build_mesh(shells)
    field_ = BodyField(body)
    sd = field_.signed(mesh.vertices)
    inside, deep = sd < -0.3, sd < -1.5
    trim = np.array([bool(sh.meta.get("trim")) for sh in shells])[mesh.face_part]
    below = np.array([sh.meta.get("trim_below_z", np.inf) for sh in shells])[mesh.face_part]
    fz = mesh.vertices[mesh.faces][:, :, 2].mean(1)
    drop = trim & (fz < below) & (deep[mesh.faces].any(1) | (inside[mesh.faces].sum(1) >= 3))
    mesh.faces, mesh.face_part = mesh.faces[~drop], mesh.face_part[~drop]
    pushed, n = field_.push_out(mesh.vertices)
    mesh.vertices = pushed
    used = np.unique(mesh.faces)
    clear = float(field_.signed(mesh.vertices[used]).min())
    return Garment(draft, body.name, shells, mesh, lm, n, clear, extra or {})


def build_dress(draft: Draft, body: Body) -> Garment:
    lm = landmarks(body)
    {k.name: k for k in draft.knots}
    z_of = lambda drop: lm.hps - drop  # noqa: E731
    lift_max = draft.params["lift_max"]
    z_bust = z_of(draft.lengths["bust"])
    z_top = z_bust + lift_max + 1.0
    z_hem = max(z_of(draft.lengths["gown_length"]), body.floor_z + 1.0)  # a stock length stops at the floor
    zs = np.arange(z_top, z_hem - 0.01, -ROW_STEP)
    st = vertical_stations(zs)
    br = body_rings(body, st, (TORSO, LEG, FOOT))

    kz = np.array([z_of(k.drop) for k in draft.knots])
    ke = np.array([k.value - _at(zs, br.perim, z_of(k.drop)) if k.kind == "abs" else k.value for k in draft.knots])
    order = np.argsort(kz)
    ease_fn = PchipInterpolator(kz[order], ke[order], extrapolate=True)
    z_fs = z_of(draft.lengths["flare_start"])
    zc = np.clip(zs, z_fs, kz.max())
    ease_base = ease_fn(zc)
    ease_fs = float(ease_fn(z_fs))
    s = np.clip((z_fs - zs) / max(z_fs - z_hem, 1.0), 0.0, 1.0)
    g = s**2.2
    f_hem = draft.params["hem_fabric"]
    e_hem = f_hem * (1.0 - draft.params["fold_fraction"])
    extra = e_hem - (_at(zs, br.perim, z_hem) + ease_fs)
    envelope = br.perim + ease_base + extra * g
    fabric = envelope + (f_hem - e_hem) * g
    G, clamped = solve_rings(br, envelope, fabric, int(draft.params["folds"]), zs)
    P = ring_points3d(st, br.centre, G)

    ang = _column_angles()
    lift = circular_smooth(np.interp(ang, [0, 25, 60, 90, 135, 180], [2.5, 6.0, 5.0, 3.5, 5.0, 6.0]), 3)
    top = np.array([level_index(zs, z_bust + lift[j]) for j in range(K)])
    bottom = np.full(K, float(len(zs) - 1))
    shell = Shell("dress", br, P, zs, top, bottom, _panel_list_with_mirror(), ROWS, clamped, fabric, envelope)
    return finalize(draft, body, [shell], lm, {"z_top": z_top, "z_hem": z_hem})


def _knot_ease(draft: Draft, zs: np.ndarray, perim: np.ndarray, z_of, ref=None) -> PchipInterpolator:
    """Ease as a function of height: `abs` knots become ease against the body's own girth there."""
    kz, ke = [], []
    for k in draft.knots:
        z = z_of(k.drop)
        base = ref(z) if ref is not None else _at(zs, perim, z)
        kz.append(z)
        ke.append(k.value - base if k.kind == "abs" else k.value)
    order = np.argsort(kz)
    kz, ke = np.array(kz)[order], np.array(ke)[order]
    keep = np.concatenate([[True], np.diff(kz) > 1e-6])
    return PchipInterpolator(kz[keep], ke[keep], extrapolate=True)


def build_trousers(draft: Draft, body: Body) -> Garment:
    from .loft import body_rings_half
    from .measure import girth_at

    lm = landmarks(body)
    z_top = lm.waist
    z_hem = max(z_top - draft.lengths["trouser_length"], body.floor_z + 1.0)
    zs = np.arange(z_top, z_hem - 0.01, -ROW_STEP)
    z_of = lambda drop: z_top - drop  # noqa: E731
    shells = []
    for side in ("L", "R"):
        sgn = 1.0 if side == "L" else -1.0
        st = vertical_stations(zs, e_f=(-sgn, 0.0, 0.0), e_l=(0.0, -1.0, 0.0))
        br = body_rings_half(body, st, (TORSO, LEG, FOOT), lambda x, s=sgn: x * s > 0)
        full = lambda z: girth_at(body, z, (TORSO, LEG, FOOT))  # noqa: E731
        kz, ke = [], []
        for k in draft.knots:
            z = z_of(k.drop)
            ref = full(z) if k.name in ("waist", "hip") else _at(zs, br.perim, z)
            kz.append(z)
            ke.append(k.value - ref)
        order = np.argsort(kz)
        fn = PchipInterpolator(np.array(kz)[order], np.array(ke)[order], extrapolate=True)
        e = fn(np.clip(zs, min(kz), max(kz)))
        envelope = br.perim + e
        G, clamped = solve_rings(br, envelope, envelope, 0)
        P = ring_points3d(st, br.centre, G)
        flag = P[..., 0] * sgn <= 1e-3
        P[..., 0] = np.maximum(P[..., 0], 0.0) if side == "L" else np.minimum(P[..., 0], 0.0)
        top = np.zeros(K)
        bottom = np.full(K, float(len(zs) - 1))
        c = K // 2
        panels = [Panel(f"Front leg {side}", 0, c), Panel(f"Back leg {side}", c, 0)]
        shells.append(Shell(f"trousers_{side}", br, P, zs, top, bottom, panels, ROWS, clamped, envelope, envelope, flag=flag))
    return finalize(draft, body, shells, lm, {"z_top": z_top, "z_hem": z_hem})


def build_kaftan(draft: Draft, body: Body) -> Garment:
    from .body import ARM, HAND, HEAD
    from .loft import obstacle_cap

    lm = landmarks(body)
    z_top = lm.hps + 1.0
    z_hem = lm.hps - draft.lengths["top_length"]
    zs = np.arange(z_top, z_hem - 0.01, -ROW_STEP)
    z_of = lambda drop: lm.hps - drop  # noqa: E731
    st = vertical_stations(zs)
    br = body_rings(body, st, (TORSO, LEG, FOOT, HEAD))
    z_sh = float(body.joint("upperarm01.L")[2])
    near = np.where(zs > z_sh - 4.0)[0]
    ra = body_rings(body, vertical_stations(zs[near]), (TORSO, ARM, HEAD), radius_limit=20.0)
    w = np.clip((zs[near] - (z_sh - 4.0)) / 4.0, 0.0, 1.0)[:, None]
    br.r[near] = (1.0 - w) * br.r[near] + w * np.maximum(ra.r, br.r[near])
    br.centre[near] = (1.0 - w) * br.centre[near] + w * ra.centre
    fn = _knot_ease(draft, zs, br.perim, z_of)
    kz = [z_of(k.drop) for k in draft.knots]
    e = fn(np.clip(zs, min(kz), max(kz)))
    envelope = br.perim + e
    cap = obstacle_cap(body, br, (ARM, HAND))
    G, clamped = solve_rings(br, envelope, envelope, 0, cap=cap)
    P = ring_points3d(st, br.centre, G)
    ang = _column_angles()
    drop = np.interp(ang, [0, 20, 40, 70, 90, 135, 180], [11.0, 3.0, -0.5, 1.0, 5.0, 0.5, 2.0])
    top = np.array([level_index(zs, lm.hps + 0.5 - drop[j]) for j in range(K)])
    bottom = np.full(K, float(len(zs) - 1))
    c = _cols
    panels = [Panel("Front", (-c(90)) % K, c(90)), Panel("Back", c(90), (-c(90)) % K)]
    shells = [Shell("body", br, P, zs, top, bottom, panels, ROWS, clamped, envelope, envelope, {"trim": True, "trim_below_z": float(body.joint("upperarm01.L")[2]) + 1.0})]
    from .loft import axis_stations as _ax

    for side in ("L", "R"):
        s = body.joint(f"upperarm01.{side}")
        w = body.joint(f"wrist.{side}")
        a = (w - s) / np.linalg.norm(w - s)
        sa = _ax(s - 1.2 * a, w, 72, np.array([0.0, 0.0, -1.0]))
        sbr = body_rings(body, sa, (ARM,), radius_limit=14.0, sigma=1.0)
        t = np.linspace(0.0, 1.0, len(sa))
        kt = np.array([0.0, 0.30, 1.0])
        ref = _at_inc(t, sbr.perim, 0.30)
        ke = np.array([draft.params["sleeve_root"], draft.measures["biceps"] + draft.params["biceps_ease"] - ref, draft.params["cuff_ease"]])
        env = sbr.perim + PchipInterpolator(kt, ke)(t)
        SG, sclamp = solve_rings(sbr, env, env, 0)
        SP = ring_points3d(sa, sbr.centre, SG)
        panels = [Panel(f"Sleeve {side}", 0, K - 1)]
        sh = Shell(f"sleeve_{side}", sbr, SP, t, np.zeros(K), np.full(K, float(len(sa) - 1)), panels, 64, sclamp, env, env, {"vertical": False, "trim": True})
        shells.append(sh)
    return finalize(draft, body, shells, lm, {"z_top": z_top, "z_hem": z_hem})


def _at_inc(xs: np.ndarray, arr: np.ndarray, x: float) -> float:
    return float(np.interp(x, xs, arr))
