"""Tape-measure truth from a body mesh: every vault field, the way a tailor tapes it.

The mesh is in metres, z up, x towards the body's left, the front facing -y
(Anny's frame). Circumferences are the convex-hull perimeter of a section at the
landmark's height (a taut tape); limbs are cut square to the limb. Lengths run
along the body: down a vertical section for the front lengths, along the side
outline for the leg lengths. Landmarks are found on the surface (fullest bust,
inframammary fold, natural waist, fullest buttocks, crotch) inside anatomical bands of the stature, and
the joints come from the skeleton. The natural waist is the body model's own waist ring when it has one.
Every definition is one line in docs/capture-qc.md §3; values come back in cm.
"""

from dataclasses import dataclass, field

import numpy as np

from benchmark.fields import TEMPLATES
from benchmark.slicing import Loop, Mesh, arc_down, hull_perimeter, loop_around, polyline_length

# The definitions' version: a model learns the truth of one version and is refused with another (anny_fit.estimate).
TRUTH_DEFINITIONS = "2026-12-08: arms hanging, thigh at the gluteal furrow, sleeve outseam"
UP = np.array([0.0, 0.0, 1.0])
FRONT_AXIS, FRONT_SIGN = 1, -1.0  # the front faces -y
GRID = 0.004  # metres between scan sections
ACROMION_OFFSET = 0.02  # the shoulder tip lies this far outboard of the shoulder joint centre
RING_TOLERANCE_CM = 2.0  # the taped waist may differ from the body model's own waist ring by this much, either way
FOLD_MIN_DROP = 0.01  # metres: the inframammary fold lies at least this far below the bust apex
FOLD_MAX_DROP = 0.14  # as a fraction of stature: and no further than this
FURROW_BELOW_CROTCH = 0.01  # metres: ANSUR's gluteal furrow; on Anny meshes the buttock-thigh bend lies at the crotch, the leg section is clean 1 cm under it
SLEEVE_PLANES_DEG = (-30.0, 0.0, 30.0)  # the outseam tape's plane turned about the acromion-wrist line; 0 is the frontal plane, the outside of the arm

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
    def __init__(
        self,
        vertices: np.ndarray,
        faces: np.ndarray,
        joints: dict[str, np.ndarray],
        arm_mask: np.ndarray | None = None,
        waist_ring: tuple[float, float] | None = None,
    ):
        missing = [j for j in JOINTS if j not in joints]
        if missing:
            raise MeasureError(f"joints missing: {missing}")
        self.mesh = Mesh(vertices, faces)
        self.arm_mask = arm_mask  # per vertex: skinned to an arm; left out of trunk sections so an arm touching the trunk is not taped with it
        self.waist_ring = waist_ring  # the body model's natural waist: (height in metres, girth in metres), or None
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

    def limb_girth(self, origin: np.ndarray, axis: np.ndarray, arm: bool = False) -> float:
        """The girth square to a limb at `origin`. An arm is cut on its own vertices, so a hanging arm that touches the trunk is not taped with it."""
        axis = axis / np.linalg.norm(axis)
        exclude = ~self.arm_mask if arm and self.arm_mask is not None else None
        loop = loop_around(self.mesh.section(origin, axis, exclude), axis, origin)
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
            loops = [lp for lp in self.mesh.section([0, 0, z], UP, self.arm_mask) if len(lp.points) > 8 and abs(lp.points[:, 0].mean()) < 0.18 * self.stature]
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
            loops = [lp for lp in self.mesh.section([0, 0, z], UP, self.arm_mask) if len(lp.points) > 8 and abs(lp.points[:, 0].mean()) < 0.18 * self.stature]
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

    # -- landmarks found on the section through the bust apex -----------------

    def front_depth(self, loop: Loop, z: float) -> float:
        """How far forward the loop's front face lies at height z (metres, positive forward); nan when the loop does not reach z."""
        a, b = loop.points, np.roll(loop.points, -1, axis=0)
        cross = ((a[:, 2] - z) * (b[:, 2] - z) <= 0) & (a[:, 2] != b[:, 2])
        if not cross.any():
            return float("nan")
        t = (z - a[cross, 2]) / (b[cross, 2] - a[cross, 2])
        raw = a[cross, FRONT_AXIS] + t * (b[cross, FRONT_AXIS] - a[cross, FRONT_AXIS])
        on_front = FRONT_SIGN * raw > FRONT_SIGN * self.trunk_point[FRONT_AXIS]
        return float((FRONT_SIGN * raw[on_front]).max()) if on_front.any() else float("nan")

    def inframammary_fold(self, section: Loop, apex_z: float) -> float:
        """Height of the fold under the breast: on the sagittal profile through the apex, the point below the apex where the
        front face turns most sharply from the breast's underside back to the chest wall (the largest concave bend)."""
        zs = np.arange(apex_z - FOLD_MAX_DROP * self.stature, apex_z + 0.02, 0.002)
        depth = np.array([self.front_depth(section, z) for z in zs])
        ok = ~np.isnan(depth)
        if ok.sum() < 0.7 * len(zs):
            raise MeasureError("the sagittal section through the bust apex is broken")
        depth = np.interp(zs, zs[ok], depth[ok])
        smooth = np.convolve(np.pad(depth, 2, mode="edge"), np.ones(5) / 5, "valid")
        n = 3  # 6 mm either side for the second difference
        bend = np.full(len(zs), -np.inf)
        bend[n:-n] = (smooth[2 * n :] - 2 * smooth[n:-n] + smooth[: -2 * n]) / (n * 0.002) ** 2
        bend[zs > apex_z - FOLD_MIN_DROP] = -np.inf
        best = int(np.argmax(bend))
        if best < n + 2:
            raise MeasureError("no inframammary fold: the bend is at the edge of the search band")
        return float(zs[best])

    def hip_height(self, lo: float, hi: float) -> float:
        """The fullest part of the buttocks: the height where the trunk reaches furthest back."""
        zs = np.arange(lo, hi + 1e-9, GRID)
        rear = []
        for z in zs:
            pts = self.trunk_points(z)
            rear.append(-np.inf if pts is None else -FRONT_SIGN * pts[:, FRONT_AXIS].max())
        best = int(np.argmax(rear))
        if best in (0, len(zs) - 1):
            raise MeasureError("the buttocks' fullest height is at the edge of the search band")
        return float(zs[best])

    def sleeve_outseam(self, side: str, acromion: np.ndarray | None = None, planes_deg: tuple[float, ...] = SLEEVE_PLANES_DEG) -> float:
        """ANSUR II's sleeve outseam on one arm, metres (handbook 6.4.74): from the acromion to the wrist, a tape that follows the surface of
        the shoulder and deltoid and spans the hollows down the outside of the arm. Taken in planes through the acromion and the wrist joint,
        turned by `planes_deg` about that line from the frontal plane, as the upper convex chain of each section, and averaged."""
        ac = self.acromion(side) if acromion is None else acromion
        wrist = self.j[f"wrist_{side}"]
        chord = wrist - ac
        reach = float(np.linalg.norm(chord))
        along = chord / reach
        # the outside of the arm: away from the body and up, square to the arm (the side outward when it hangs, the top when it is raised)
        out = np.array([1.0 if side == "l" else -1.0, 0.0, 1.0])
        lateral = out - (out @ along) * along
        lateral /= np.linalg.norm(lateral)
        depth = np.cross(along, lateral)
        lengths = []
        for deg in planes_deg:
            a = np.radians(deg)
            lat = np.cos(a) * lateral + np.sin(a) * depth
            loops = self.mesh.section(ac, np.cross(along, lat))
            best = None
            for lp in loops:
                d = np.linalg.norm(lp.points - ac, axis=1)
                k = int(np.argmin(d))
                if d[k] < 0.01 and (best is None or d[k] < best[0]):
                    best = (d[k], lp.points, k)
            if best is None:
                raise MeasureError("no section through the acromion")
            _, pts, k = best
            paths = [p for p in (_walk(pts, k, step, along, reach, 1.6 * reach) for step in (1, -1)) if p is not None]
            if not paths:
                raise MeasureError("the section never reaches the wrist level")
            path = max(paths, key=lambda p: float(((p - pts[k]) @ lat).max()))  # the way down the outside swings further out
            st = np.stack([(path - pts[k]) @ along, (path - pts[k]) @ lat], axis=1)
            lengths.append(polyline_length(_upper_chain(st[st[:, 0] >= 0.0])))
        return float(np.mean(lengths))

    # -- the measures -------------------------------------------------------

    def measure(self, template: str) -> Truth:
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
        if not len(zs):
            raise MeasureError("the bust band is empty: the shoulder joints lie too low")
        fronts = []
        for z in zs:
            pts = self.trunk_points(z)
            fronts.append(-np.inf if pts is None else FRONT_SIGN * pts[:, FRONT_AXIS].min())
        bust_z = float(zs[int(np.argmax(fronts))])
        lm["bust"] = bust_z
        pts = self.trunk_points(bust_z)
        left, right = pts[pts[:, 0] > 0.0], pts[pts[:, 0] < 0.0]
        apex_l, apex_r = left[np.argmin(left[:, 1])], right[np.argmin(right[:, 1])]

        # The vertical section through the left bust apex (women) or the centre front (men) carries the front lengths and the fold.
        plane_x = float(apex_l[0]) if template == "women" else 0.0
        sect = self.mesh.section([plane_x, 0.0, 0.0], np.array([1.0, 0.0, 0.0]))
        front = loop_around(sect, np.array([1.0, 0.0, 0.0]), np.array([plane_x, self.trunk_point[1], bust_z - 0.10]))
        if front is None:
            raise MeasureError("no vertical section down the front")

        # Under the bust: the girth at the inframammary fold.
        under_z = self.inframammary_fold(front, float(apex_l[2])) if template == "women" else bust_z - 0.06 * h
        lm["under_bust"] = under_z

        # Hip: the fullest part of the buttocks, with no floor under the search.
        hip_z = self.hip_height(*self.band(0.46, 0.58))
        if hip_z <= crotch:
            raise MeasureError("the fullest buttocks lie below the crotch")
        lm["hip"] = hip_z

        # Natural waist: the body model's own ring when it has one, else the narrowest girth between the fold and the hip.
        if self.waist_ring is not None:
            waist_z = float(self.waist_ring[0])
        else:
            wz, wg = self.scan(hip_z + 0.02 * h, under_z - 0.02 * h)
            k = int(np.nanargmin(wg))
            if k in (0, len(wz) - 1):
                raise MeasureError("no waist: the narrowest girth is at the edge of the search band")
            waist_z = float(wz[k])
        lm["waist"] = waist_z
        if not hip_z < waist_z < (under_z if template == "women" else bust_z):
            raise MeasureError("the waist is not between the hip and the bust")
        waist_girth = self.trunk_girth(waist_z)
        if self.waist_ring is not None and abs(waist_girth - self.waist_ring[1]) * 100 > RING_TOLERANCE_CM:
            raise MeasureError(f"the taped waist {waist_girth * 100:.1f} cm is not the body model's waist ring {self.waist_ring[1] * 100:.1f} cm")

        # Neck: the narrowest girth between the neck base and the skull.
        nz, ng = self.scan(j["neck_base"][2] + 0.005, j["skull_base"][2])
        neck_z = float(nz[int(np.nanargmin(ng))])
        lm["neck"] = neck_z

        cm: dict[str, float] = {}
        cm["bust"] = cm["chest"] = self.trunk_girth(bust_z) * 100  # the same tape: the fullest chest girth
        cm["under_bust"] = self.trunk_girth(under_z) * 100
        cm["waist"] = waist_girth * 100
        cm["hip"] = self.trunk_girth(hip_z) * 100
        cm["neck"] = self.trunk_girth(neck_z) * 100

        # Limbs, cut square to the limb: the left thigh at the gluteal furrow, the knee, the arm halfway to the elbow.
        hip_l, knee_l = j["hip_l"], j["knee_l"]
        leg = knee_l - hip_l
        t = np.clip((crotch - FURROW_BELOW_CROTCH - hip_l[2]) / leg[2], 0.0, 1.0)
        cm["thigh"] = self.limb_girth(hip_l + t * leg, leg) * 100
        cm["knee"] = self.limb_girth(knee_l, leg) * 100
        sh_l, el_l = j["shoulder_l"], j["elbow_l"]
        cm["biceps"] = cm["sleeve_width"] = self.limb_girth((sh_l + el_l) / 2, el_l - sh_l, arm=True) * 100  # the same tape: the upper arm's girth at its middle

        # Shoulder: acromion to acromion, straight.
        ac_l, ac_r = self.acromion("l"), self.acromion("r")
        cm["shoulder"] = float(np.linalg.norm(ac_l - ac_r)) * 100

        # Sleeve: ANSUR's outseam, a tape from the shoulder tip over the shoulder and deltoid to the wrist; both arms averaged.
        cm["sleeve_length"] = float(np.mean([self.sleeve_outseam(s, ac) for s, ac in (("l", ac_l), ("r", ac_r))])) * 100

        # Shin: knee joint to ankle joint, both legs averaged.
        cm["shin"] = float(np.mean([np.linalg.norm(j[f"knee_{s}"] - j[f"ankle_{s}"]) for s in "lr"])) * 100

        # Bust span: apex to apex, the most forward point of each side at the bust height.
        cm["bust_span"] = float(np.linalg.norm(apex_l - apex_r)) * 100

        # Front lengths: from the neck base down the section, over the bust apex for women.
        top = float(j["neck_base"][2])

        def down(z: float) -> float:
            return arc_down(front, top, z, FRONT_AXIS, FRONT_SIGN) * 100

        cm["shoulder_to_bust_point"] = down(float(apex_l[2]))
        cm["shoulder_to_under_bust"] = down(under_z)
        cm["shoulder_to_waist"] = down(waist_z)
        cm["half_length"] = down(hip_z)
        cm["top_length"] = down(crotch)

        # Leg lengths: the outseam follows the side outline; a full-length skirt hangs plumb from the waist; a gown hangs plumb from the bust apex.
        cm["waist_to_knee"] = self.outline(waist_z, knee_z, "lateral") * 100
        cm["trouser_length"] = self.outline(waist_z, ankle_z, "lateral") * 100
        cm["skirt_length"] = (waist_z - ankle_z) * 100
        cm["gown_length"] = cm["shoulder_to_bust_point"] + (float(apex_l[2]) - ankle_z) * 100
        cm["trouser_inseam"] = self.outline(crotch - 0.005, ankle_z, "inner") * 100

        wanted = TEMPLATES[template]
        return Truth({n: round(float(cm[n]), 2) for n in wanted}, lm)


def _upper_chain(pts: np.ndarray) -> np.ndarray:
    """The upper convex chain (largest t for each s) of 2-D points (s, t) from the smallest s to the largest: a tape pulled taut over the outside."""
    pts = pts[np.lexsort((pts[:, 1], pts[:, 0]))]
    chain: list[np.ndarray] = []
    for p in pts:
        while len(chain) >= 2 and (chain[-1][0] - chain[-2][0]) * (p[1] - chain[-2][1]) - (chain[-1][1] - chain[-2][1]) * (p[0] - chain[-2][0]) >= 0:
            chain.pop()
        chain.append(p)
    return np.array(chain)


def _walk(points: np.ndarray, start: int, step: int, along: np.ndarray, s_end: float, limit: float) -> np.ndarray | None:
    """Points of a closed section walked from `start` in one direction until their position along the line reaches s_end (the last one
    interpolated); None when that never happens within `limit` of path length."""
    n = len(points)
    path = [points[start]]
    length = 0.0
    i = start
    for _ in range(n):
        k = (i + step) % n
        a, b = points[i], points[k]
        sa, sb = float((a - points[start]) @ along), float((b - points[start]) @ along)
        length += float(np.linalg.norm(b - a))
        if length > limit:
            return None
        if sa < s_end <= sb or (sb >= s_end and sa >= s_end):
            t = (s_end - sa) / (sb - sa) if sb != sa else 0.0
            path.append(a + np.clip(t, 0.0, 1.0) * (b - a))
            return np.array(path)
        path.append(b)
        i = k
    return None
