"""Tape-measure truth from a body mesh: every vault field, the way a tailor tapes it.

The mesh is in metres, z up, x towards the body's left, the front facing -y
(Anny's frame). Circumferences are the convex-hull perimeter of a section at the
landmark's height (a taut tape); limbs are cut square to the limb. Lengths run
along the body: down a vertical section for the front lengths, along the side
outline for the leg lengths. Landmarks are found on the surface (fullest bust,
narrowest waist, fullest hip, crotch) inside anatomical bands of the stature, and
the joints come from the skeleton. Every definition is one line in
docs/capture-qc.md §3; values come back in cm.
"""

from dataclasses import dataclass, field

import numpy as np

from benchmark.fields import TEMPLATES
from benchmark.slicing import Loop, Mesh, arc_down, hull_perimeter, loop_around, polyline_length

UP = np.array([0.0, 0.0, 1.0])
FRONT_AXIS, FRONT_SIGN = 1, -1.0  # the front faces -y
GRID = 0.004  # metres between scan sections
ACROMION_OFFSET = 0.02  # the shoulder tip lies this far outboard of the shoulder joint centre

JOINTS = (
    "pelvis",
    "neck_base",
    "skull_base",
    "shoulder_l",
    "shoulder_r",
    "elbow_l",
    "elbow_r",
    "wrist_l",
    "wrist_r",
    "hip_l",
    "hip_r",
    "knee_l",
    "knee_r",
    "ankle_l",
    "ankle_r",
)


class MeasureError(ValueError):
    """A landmark could not be found (the body is outside what the definitions cover)."""


@dataclass
class Truth:
    cm: dict[str, float]
    landmarks: dict[str, float] = field(default_factory=dict)  # heights in metres, for tracing


class BodyTape:
    def __init__(self, vertices: np.ndarray, faces: np.ndarray, joints: dict[str, np.ndarray], arm_mask: np.ndarray | None = None):
        missing = [j for j in JOINTS if j not in joints]
        if missing:
            raise MeasureError(f"joints missing: {missing}")
        self.mesh = Mesh(vertices, faces)
        self.arm_mask = arm_mask  # per vertex: skinned to an arm; left out of trunk sections so an arm touching the trunk is not taped with it
        self.v = self.mesh.vertices
        self.j = {k: np.asarray(p, dtype=float) for k, p in joints.items()}
        self.floor = float(self.v[:, 2].min())
        self.stature = float(self.v[:, 2].max() - self.floor)
        self.trunk_point = np.array([0.0, (self.j["pelvis"][1] + self.j["neck_base"][1]) / 2, 0.0])
        self._girth_cache: dict[int, float | None] = {}

    # -- sections -----------------------------------------------------------

    def band(self, lo: float, hi: float) -> tuple[float, float]:
        """A band of the stature, as heights."""
        return self.floor + lo * self.stature, self.floor + hi * self.stature

    def trunk_points(self, z: float) -> np.ndarray | None:
        """The trunk's section points at height z: every section point that is not on an arm."""
        loops = self.mesh.section([0.0, 0.0, z], UP, self.arm_mask)
        pts = np.concatenate([lp.points for lp in loops]) if loops else np.empty((0, 3))
        return pts if len(pts) >= 8 else None

    def trunk_girth(self, z: float) -> float | None:
        key = int(round(z * 1e6))
        if key not in self._girth_cache:
            pts = self.trunk_points(z)
            self._girth_cache[key] = None if pts is None else hull_perimeter(Loop(pts), UP)
        return self._girth_cache[key]

    def scan(self, lo: float, hi: float) -> tuple[np.ndarray, np.ndarray]:
        zs = np.arange(lo, hi + 1e-9, GRID)
        gs = np.array([self.trunk_girth(z) or np.nan for z in zs])
        if np.isnan(gs).all():
            raise MeasureError("no trunk section in the band")
        return zs, gs

    def limb_girth(self, origin: np.ndarray, axis: np.ndarray) -> float:
        axis = axis / np.linalg.norm(axis)
        loop = loop_around(self.mesh.section(origin, axis), axis, origin)
        if loop is None:
            raise MeasureError("no limb section around the axis")
        return hull_perimeter(loop, axis)

    # -- landmarks ----------------------------------------------------------

    def crotch_z(self) -> float:
        """Where the trunk section splits into two legs, scanning down from the hips."""
        hip_z = float((self.j["hip_l"][2] + self.j["hip_r"][2]) / 2)
        knee_z = float((self.j["knee_l"][2] + self.j["knee_r"][2]) / 2)
        z = hip_z
        last_single = None
        while z > knee_z:
            loops = [lp for lp in self.mesh.section([0, 0, z], UP) if len(lp.points) > 8 and abs(lp.points[:, 0].mean()) < 0.18 * self.stature]
            xs = sorted(float(lp.points[:, 0].mean()) for lp in loops)
            two_legs = len(loops) >= 2 and xs[0] < -0.02 and xs[-1] > 0.02
            if two_legs:
                if last_single is None:
                    raise MeasureError("the legs are already apart at the hip joint")
                return last_single
            if loops:
                last_single = z
            z -= GRID
        raise MeasureError("the legs never separate")

    def acromion(self, side: str) -> np.ndarray:
        """The shoulder tip: the top of the shoulder cap 2 cm outboard of the joint centre."""
        gh = self.j[f"shoulder_{side}"]
        sign = 1.0 if side == "l" else -1.0
        x = gh[0] + sign * ACROMION_OFFSET
        pts = [lp.points for lp in self.mesh.section([x, 0.0, 0.0], np.array([1.0, 0.0, 0.0]))]
        cap = np.concatenate(pts) if pts else np.empty((0, 3))
        cap = cap[(np.abs(cap[:, 1] - gh[1]) <= 0.06) & (cap[:, 2] >= gh[2] - 0.02) & (cap[:, 2] <= gh[2] + 0.10)]
        if not len(cap):
            raise MeasureError("no shoulder cap above the joint")
        return cap[np.argmax(cap[:, 2])]

    def outline(self, z_hi: float, z_lo: float, edge: str) -> float:
        """Length of the left side of the body's front-view outline between two heights.

        `lateral` follows the outermost surface of the hip and leg, `inner` the
        inside of the left leg. Taken from horizontal sections one centimetre apart
        (the arms' sections lie too far out to count) and smoothed by a 3-wide median."""
        step = 0.01
        zs = np.arange(z_lo, z_hi + 1e-9, step)
        xs = []
        for z in zs:
            loops = [lp for lp in self.mesh.section([0, 0, z], UP) if len(lp.points) > 8 and abs(lp.points[:, 0].mean()) < 0.18 * self.stature]
            if edge == "lateral":
                xs.append(max(lp.points[:, 0].max() for lp in loops))
            else:
                left = [lp for lp in loops if lp.points[:, 0].mean() > 0.02]
                xs.append(min(lp.points[:, 0].min() for lp in left))
        xs = np.array(xs)
        sm = xs.copy()
        for i in range(1, len(xs) - 1):
            sm[i] = np.median(xs[i - 1 : i + 2])
        return polyline_length(np.stack([sm, zs], axis=1)) + (z_hi - z_lo) - (zs[-1] - zs[0])

    # -- the measures -------------------------------------------------------

    def measure(self, sex: str) -> Truth:
        j = self.j
        h = self.stature
        lm: dict[str, float] = {}

        crotch = self.crotch_z()
        lm["crotch"] = crotch
        ankle_z = float((j["ankle_l"][2] + j["ankle_r"][2]) / 2)
        knee_z = float((j["knee_l"][2] + j["knee_r"][2]) / 2)
        gh_z = float((j["shoulder_l"][2] + j["shoulder_r"][2]) / 2)

        # Fullest part of the chest: the most forward point of the trunk within the nipple-level band.
        lo, hi = self.band(0.705, 0.745)
        hi = min(hi, gh_z - 0.04)
        zs = np.arange(lo, hi + 1e-9, GRID)
        fronts = []
        for z in zs:
            pts = self.trunk_points(z)
            fronts.append(-np.inf if pts is None else FRONT_SIGN * pts[:, FRONT_AXIS].min())
        bust_z = float(zs[int(np.argmax(fronts))])
        lm["bust"] = bust_z

        # Under the bust: the narrowest girth just below it.
        uz, ug = self.scan(bust_z - 0.10 * h, bust_z - 0.035 * h)
        under_z = float(uz[int(np.nanargmin(ug))])
        lm["under_bust"] = under_z

        # Natural waist: the narrowest girth in the band below the bust.
        lo, hi = self.band(0.57, 0.67)
        hi = min(hi, under_z - 0.01)
        wz, wg = self.scan(lo, hi)
        waist_z = float(wz[int(np.nanargmin(wg))])
        lm["waist"] = waist_z

        # Hip: the fullest girth between the crotch and the top of the buttocks.
        lo, hi = self.band(0.47, 0.56)
        lo = max(lo, crotch + 0.01)
        hz, hg = self.scan(lo, hi)
        hip_z = float(hz[int(np.nanargmax(hg))])
        lm["hip"] = hip_z

        # Neck: the narrowest girth between the neck base and the skull.
        nz, ng = self.scan(j["neck_base"][2] + 0.005, j["skull_base"][2])
        neck_z = float(nz[int(np.nanargmin(ng))])
        lm["neck"] = neck_z

        cm: dict[str, float] = {}
        cm["bust"] = cm["chest"] = self.trunk_girth(bust_z) * 100
        cm["under_bust"] = self.trunk_girth(under_z) * 100
        cm["waist"] = self.trunk_girth(waist_z) * 100
        cm["hip"] = self.trunk_girth(hip_z) * 100
        cm["neck"] = self.trunk_girth(neck_z) * 100

        # Limbs, cut square to the limb: the left thigh just under the crotch, the knee, the arm halfway to the elbow.
        hip_l, knee_l = j["hip_l"], j["knee_l"]
        leg = knee_l - hip_l
        t = np.clip((crotch - 0.05 - hip_l[2]) / leg[2], 0.0, 1.0)
        cm["thigh"] = self.limb_girth(hip_l + t * leg, leg) * 100
        cm["knee"] = self.limb_girth(knee_l, leg) * 100
        sh_l, el_l = j["shoulder_l"], j["elbow_l"]
        cm["biceps"] = cm["sleeve_width"] = self.limb_girth((sh_l + el_l) / 2, el_l - sh_l) * 100

        # Shoulder: acromion to acromion, straight.
        ac_l, ac_r = self.acromion("l"), self.acromion("r")
        cm["shoulder"] = float(np.linalg.norm(ac_l - ac_r)) * 100

        # Sleeve: shoulder point, elbow, wrist; both arms averaged.
        sleeves = []
        for s, ac in (("l", ac_l), ("r", ac_r)):
            sleeves.append(np.linalg.norm(ac - j[f"elbow_{s}"]) + np.linalg.norm(j[f"elbow_{s}"] - j[f"wrist_{s}"]))
        cm["sleeve_length"] = float(np.mean(sleeves)) * 100

        # Shin: knee joint to ankle joint, both legs averaged.
        cm["shin"] = float(np.mean([np.linalg.norm(j[f"knee_{s}"] - j[f"ankle_{s}"]) for s in "lr"])) * 100

        # Bust span: apex to apex, the most forward point of each side at the bust height.
        pts = self.trunk_points(bust_z)
        left, right = pts[pts[:, 0] > 0.0], pts[pts[:, 0] < 0.0]
        apex_l, apex_r = left[np.argmin(left[:, 1])], right[np.argmin(right[:, 1])]
        cm["bust_span"] = float(np.linalg.norm(apex_l - apex_r)) * 100

        # Front lengths: from the top of the shoulder down a vertical section, through the bust apex for
        # women and down the centre front for men.
        plane_x = float(apex_l[0]) if sex == "women" else 0.0
        sect = self.mesh.section([plane_x, 0.0, 0.0], np.array([1.0, 0.0, 0.0]))
        front = loop_around(sect, np.array([1.0, 0.0, 0.0]), np.array([plane_x, self.trunk_point[1], waist_z]))
        if front is None:
            raise MeasureError("no vertical section down the front")
        top = float(j["neck_base"][2])

        def down(z: float) -> float:
            return arc_down(front, top, z, FRONT_AXIS, FRONT_SIGN) * 100

        cm["shoulder_to_bust_point"] = down(float(apex_l[2]))
        cm["shoulder_to_under_bust"] = down(under_z)
        cm["shoulder_to_waist"] = down(waist_z)
        cm["half_length"] = down(hip_z)
        cm["top_length"] = down(crotch)

        # Leg lengths follow the side outline of the body.
        cm["waist_to_knee"] = self.outline(waist_z, knee_z, "lateral") * 100
        cm["trouser_length"] = self.outline(waist_z, ankle_z, "lateral") * 100
        cm["skirt_length"] = cm["trouser_length"]
        cm["gown_length"] = cm["shoulder_to_waist"] + cm["trouser_length"]
        cm["trouser_inseam"] = self.outline(crotch - 0.005, ankle_z, "inner") * 100

        wanted = TEMPLATES[sex]
        return Truth({n: round(float(cm[n]), 2) for n in wanted}, lm)
