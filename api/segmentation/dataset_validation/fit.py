"""C. The oracle fit: an Anny body fitted to a real subject's own tape values, then taped again by the estimator's code.

For each subject: the stature is solved exactly (as the estimator's BodyBuilder does), the other shape parameters are fitted to the
subject's tape values by a damped Gauss-Newton on the tape itself (the estimator's `BodyTape` on the front-photo pose, arms 45 degrees out)
from several starts (the nearest bodies of the training set, in batches, until one more batch no longer lowers the best cost), and the
final body is taped with arms posed on its own at 45 degrees and hanging down. The error between that mesh measurement and the subject's
tape value is the definition gap plus what the Anny shape space cannot do plus what the search did not find: an upper bound on what a perfect
fit would leave, not a floor. Needs torch and anny (benchmark/requirements-benchmark.txt).
"""

import json
import multiprocessing as mp
import time
from pathlib import Path

import numpy as np
from scipy.optimize import lsq_linear

from benchmark.body_truth import BodyTape, MeasureError
from benchmark.synth.generate import TRAIN
from dataset_validation import landmarks
from dataset_validation.ansur import Table
from dataset_validation.measure_map import fit_names, kind_of, scored_names

SIGMA = {"circumference": 2.0, "length": 1.5}  # cm: the targets of C21 weigh a circumference and a length alike
ARM_DEG = 45.0  # the capture guide's front pose
DOWN_DEG = 5.0  # ANSUR's posture: arms straight down, elbows lightly touching the sides (5 degrees keeps the arm off the hip on a heavy body)
STEP = 0.04  # finite-difference step of the Jacobian, in the unit parameter space
PRIOR = 0.15  # pull of each unit parameter towards the middle of its range, in sigmas per unit; resolves directions no measure sees
HUBER = 2.5  # residuals beyond this many sigmas count linearly
ITERATIONS = 40
BATCH = 3  # starts fitted before the best cost is looked at again
MAX_STARTS = 12
MIN_BATCHES = 2
TOLERANCE = 0.03  # the fit has converged when a batch of starts lowers the best cost by no more than this share of it
READ_ERRORS = (MeasureError, ValueError, IndexError, np.linalg.LinAlgError)  # a body the tape cannot read
STRATA_BMI = (5, 25, 50, 75, 95)  # BMI percentile cuts: the two tails are strata of their own
STRATA_HEIGHT = 3

# The parameter ranges the estimator's training set draws (benchmark/synth/generate.py TRAIN and sample_params), and the wider ranges
# BodyBuilder allows (anny_fit/body.py RANGES, GENDER_SIDE).
SPACES = {
    "trained": {
        "gender": {"women": (0.9, 1.0), "men": (0.0, 0.1)},
        "age": TRAIN.age,
        "muscle": TRAIN.muscle,
        "weight": TRAIN.weight,
        "proportions": TRAIN.proportions,
        "cupsize": (0.0, 1.0),
        "firmness": (0.0, 1.0),
    },
    "wide": {
        "gender": {"women": (0.5, 1.0), "men": (0.0, 0.5)},
        "age": (0.0, 1.0),
        "muscle": (0.0, 1.0),
        "weight": (0.0, 3.0),
        "proportions": (0.0, 1.0),
        "cupsize": (0.0, 1.0),
        "firmness": (0.0, 1.0),
    },
}
RACE_AXES = {"african", "asian"}  # a corner of the ethnicity simplex is a normal fit, not a limit

FREE = {
    "women": ("gender", "age", "muscle", "weight", "proportions", "cupsize", "firmness", "african", "asian"),
    "men": ("gender", "age", "muscle", "weight", "proportions", "african", "asian"),
}


def to_fitted(space: str, sex: str, u: np.ndarray) -> dict[str, float]:
    """Unit parameters to the dict BodyBuilder.phenotype takes (race by stick breaking: african, then asian of the rest)."""
    r = SPACES[space]
    v = dict(zip(FREE[sex], u, strict=True))
    out = {}
    for k in ("gender", "age", "muscle", "weight", "proportions", "cupsize", "firmness"):
        lo, hi = r[k][sex] if k == "gender" else r[k]
        out[k] = lo + v.get(k, 0.5) * (hi - lo)
    out["african"] = float(v["african"])
    out["asian"] = float(v["asian"] * (1.0 - v["african"]))
    return out


def from_phenotype(space: str, sex: str, p: dict[str, float]) -> np.ndarray:
    """A synthetic subject's phenotype as unit parameters of a space (clipped to it)."""
    r = SPACES[space]
    u = []
    for k in FREE[sex]:
        if k == "african":
            u.append(p["african"])
        elif k == "asian":
            u.append(p["asian"] / max(1.0 - p["african"], 1e-6))
        else:
            lo, hi = r[k][sex] if k == "gender" else r[k]
            u.append((p[k] - lo) / (hi - lo))
    return np.clip(np.array(u), 0.0, 1.0)


def stratified_sample(t: Table, per_stratum: int, seed: int, names: tuple[str, ...]) -> tuple[np.ndarray, np.ndarray]:
    """Row indices and weights. Strata: height terciles by BMI bands (the two 5% tails apart); each stratum gives `per_stratum` subjects,
    so the tails are over-sampled; a subject's weight is its stratum's population share over its sample share (they sum to one)."""
    ok = np.flatnonzero(t.complete(names))
    bmi, height = t.bmi[ok], t.height_cm[ok]
    b = np.digitize(bmi, np.percentile(bmi, STRATA_BMI))
    h = np.digitize(height, np.percentile(height, [100 / 3, 200 / 3]))
    rng = np.random.default_rng(seed)
    rows, weights = [], []
    for sb in range(len(STRATA_BMI) + 1):
        for sh in range(STRATA_HEIGHT):
            members = ok[(b == sb) & (h == sh)]
            if not len(members):
                continue
            pick = rng.choice(members, size=min(per_stratum, len(members)), replace=False)
            rows.extend(int(i) for i in pick)
            weights.extend([len(members) / len(ok) / len(pick)] * len(pick))
    return np.array(rows), np.array(weights)


def to_stature(vertices: np.ndarray, joints: dict[str, np.ndarray], stature_m: float) -> tuple[np.ndarray, dict[str, np.ndarray]]:
    """The mesh and joints scaled so the stature is exact, the floor kept (as anny_fit.tape.build_body does)."""
    floor = vertices[:, 2].min()
    scale = stature_m / (vertices[:, 2].max() - floor)

    def scaled(a: np.ndarray) -> np.ndarray:
        out = a * scale
        out[..., 2] -= floor * scale - floor
        return out

    return scaled(vertices), {k: scaled(p.copy()) for k, p in joints.items()}


class Fitter:
    """One sex in one parameter space: builds a body from unit parameters, tapes it, and fits unit parameters to tape values."""

    def __init__(self, model, sex: str, space: str, pose_deg: float = DOWN_DEG):
        from anny_fit.body import BodyBuilder
        from benchmark.synth.anny_body import arm_pose

        self.model, self.sex, self.space, self.pose_deg = model, sex, space, pose_deg
        self.builder = BodyBuilder(model)
        self.bodies = model.bodies
        self.arm_pose = arm_pose
        centre = self.builder.shape(sex, to_fitted(space, sex, np.full(len(FREE[sex]), 0.5)), 168.0 if sex == "women" else 178.0)
        self.pose = arm_pose(self.bodies, centre, pose_deg, 80)
        self.lo = np.zeros(len(FREE[sex]))
        self.hi = np.ones(len(FREE[sex]))

    def tape_body(self, shape: dict[str, float], stature_cm: float, pose) -> tuple[BodyTape, np.ndarray] | None:
        """The tape on the body of `shape` in `pose`, scaled to the stature; None when a landmark cannot be found."""
        body = self.bodies.build(shape, pose)
        v, j = to_stature(body.vertices, body.joints, stature_cm / 100.0)
        ring = self.bodies.waist_ring(v)
        return BodyTape(v, self.model.faces, j, self.bodies.arm_mask, ring), v

    def tape(self, shape: dict[str, float], stature_cm: float, pose) -> dict[str, float] | None:
        """Every template measure of the sex and the navel girth, as the estimator's tape reads them; None when a landmark cannot be found."""
        tape, v = self.tape_body(shape, stature_cm, pose)
        try:
            cm = dict(tape.measure(self.sex).cm)
            cm["waist_navel"] = landmarks.navel_girth(tape, v)
        except READ_ERRORS:
            return None
        return cm

    def measure(self, u: np.ndarray, stature_cm: float) -> dict[str, float] | None:
        shape = self.builder.shape(self.sex, to_fitted(self.space, self.sex, u), stature_cm)
        return self.tape(shape, stature_cm, self.pose)

    def final(self, u: np.ndarray, stature_cm: float) -> dict:
        """The fitted body re-measured with its arms posed on its own at 45 degrees and hanging down: every measure, and the extras
        (the sleeve outseam over the shoulder, the girth above the knee, the navel and natural waist heights above the floor, in cm)."""
        shape = self.builder.shape(self.sex, to_fitted(self.space, self.sex, u), stature_cm)
        out: dict = {"shape": shape}
        for label, deg in (("a45", ARM_DEG), ("down", DOWN_DEG)):
            pose = self.arm_pose(self.bodies, shape, deg, 80)
            tape, v = self.tape_body(shape, stature_cm, pose)
            try:
                cm = dict(tape.measure(self.sex).cm)
                cm["waist_navel"] = landmarks.navel_girth(tape, v)
            except READ_ERRORS:
                out[label] = None
                continue
            extra: dict[str, float] = {}
            for name, fn in (
                ("sleeve_outseam", lambda: landmarks.sleeve_outseam(tape)),  # noqa: B023
                ("knee_above", lambda: landmarks.knee_above_girth(tape)),  # noqa: B023
                ("navel_height", lambda: (landmarks.navel_z(v) - tape.floor) * 100),  # noqa: B023
                ("waist_height", lambda: (self.bodies.waist_ring(v)[0] - tape.floor) * 100),  # noqa: B023
            ):
                try:
                    extra[name] = float(fn())
                except READ_ERRORS:
                    extra[name] = float("nan")
            out[label] = {"cm": cm, "extra": extra}
        return out

    def fit(self, targets: dict[str, float], stature_cm: float, candidates: list[np.ndarray]) -> dict | None:
        """Fits from the candidate starts in batches of BATCH (nearest first) until a batch lowers the best cost by TOLERANCE of it or less
        (at least MIN_BATCHES batches, at most MAX_STARTS starts); a start whose body the tape cannot read is skipped. None when none could be read."""
        fits: list[dict] = []
        skipped = 0
        batches = 0
        converged = False
        pos = 0
        while pos < len(candidates) and len(fits) < MAX_STARTS and not converged:
            before = min((f["cost"] for f in fits), default=None)
            batch = candidates[pos : pos + BATCH]
            pos += BATCH
            for u0 in batch:
                f = self.fit_from(targets, stature_cm, u0)
                if f is None:
                    skipped += 1
                else:
                    fits.append(f)
            batches += 1
            now = min((f["cost"] for f in fits), default=None)
            if before is not None and now is not None and batches >= MIN_BATCHES and before - now <= TOLERANCE * before:
                converged = True
        if not fits:
            return None
        costs = sorted(f["cost"] for f in fits)
        best = min(fits, key=lambda f: f["cost"])
        return best | {
            "starts_cost": [f["cost"] for f in fits],
            "start": fits.index(best),
            "evals": sum(f["evals"] for f in fits),
            "converged": converged,
            "skipped_starts": skipped,
            "gap_to_second": (costs[1] - costs[0]) / costs[0] if len(costs) > 1 else None,
        }

    def fit_from(self, targets: dict[str, float], stature_cm: float, u0: np.ndarray, iterations: int = ITERATIONS) -> dict | None:
        """One damped Gauss-Newton fit from `u0` (bounded, Huber, a Broyden-updated Jacobian that is measured afresh after two refused steps);
        None when the tape cannot read the start body."""
        names = list(targets)
        sigma = np.array([SIGMA[kind_of(n)] for n in names])
        t = np.array([targets[n] for n in names])
        evals = 0
        unread = False

        def resid(u: np.ndarray) -> np.ndarray:
            nonlocal evals, unread
            evals += 1
            m = self.measure(u, stature_cm)
            if m is None:
                unread = True
                return np.full(len(names) + len(u), 20.0)
            return np.concatenate([(np.array([m[n] for n in names]) - t) / sigma, PRIOR * (u - 0.5)])

        def cost(r: np.ndarray) -> float:
            a = np.abs(r[: len(names)])
            return float(np.sum(np.where(a <= HUBER, a * a, HUBER * (2 * a - HUBER))) + np.sum(r[len(names) :] ** 2))

        def jacobian(u: np.ndarray, r: np.ndarray) -> np.ndarray:
            jac = np.zeros((len(r), len(u)))
            for i in range(len(u)):
                step = STEP if u[i] + STEP <= 1.0 else -STEP
                e = u.copy()
                e[i] += step
                jac[:, i] = (resid(e) - r) / step
            return jac

        u = np.clip(u0, 0.0, 1.0)
        r = resid(u)
        if unread:
            return None
        jac = jacobian(u, r)
        lam, best = 0.3, cost(r)
        stalls = rejects = 0
        fresh = True
        for _ in range(iterations):
            w = np.concatenate([np.minimum(1.0, HUBER / np.maximum(np.abs(r[: len(names)]), 1e-9)), np.ones(len(u))])
            a = np.vstack([w[:, None] * jac, np.sqrt(lam) * np.eye(len(u))])
            b = np.concatenate([-w * r, np.zeros(len(u))])
            delta = lsq_linear(a, b, bounds=(self.lo - u, self.hi - u), method="bvls").x
            if not np.any(delta):
                break
            trial = np.clip(u + delta, 0.0, 1.0)
            rt = resid(trial)
            d = trial - u
            jac = jac + np.outer(rt - r - jac @ d, d) / max(float(d @ d), 1e-12)  # Broyden update, on accepted and rejected steps alike
            c = cost(rt)
            if c < best:
                stalls = stalls + 1 if best - c < 1e-3 * best else 0
                u, r, best, lam, rejects, fresh = trial, rt, c, max(lam / 2, 1e-3), 0, False
            else:
                lam *= 4
                rejects += 1
                if rejects >= 2:
                    if fresh:
                        break
                    jac, fresh, rejects = jacobian(u, r), True, 0
            if stalls >= 2:
                break
        return {"u": u.tolist(), "cost": best, "evals": evals, "at_bounds": [FREE[self.sex][i] for i in range(len(u)) if u[i] <= 1e-6 or u[i] >= 1 - 1e-6]}


# -- the run -----------------------------------------------------------------

_W: dict = {}


def _init(threads: int = 1) -> None:
    import torch

    torch.set_num_threads(threads)
    from anny_fit.body import FitModel

    _W["model"] = FitModel()
    _W["fitters"] = {}


def _fitter(sex: str, space: str, pose_deg: float) -> Fitter:
    if (sex, space, pose_deg) not in _W["fitters"]:
        _W["fitters"][(sex, space, pose_deg)] = Fitter(_W["model"], sex, space, pose_deg)
    return _W["fitters"][(sex, space, pose_deg)]


def _task(job: dict) -> dict:
    start = time.time()
    out = {"row": job["row"], "sex": job["sex"], "run": job["run"], "fit": None, "final": None, "seconds": 0.0}
    if "previous_cost" in job:
        out["previous_cost"] = job["previous_cost"]
    try:
        f = _fitter(job["sex"], job["space"], job["pose_deg"])
        out["fit"] = f.fit(job["targets"], job["height_cm"], [np.array(u) for u in job["starts"]])
        if out["fit"] is not None:
            out["final"] = f.final(np.array(out["fit"]["u"]), job["height_cm"])
    except Exception as e:  # one subject's failure is recorded, never the end of the run
        out["error"] = f"{type(e).__name__}: {e}"
    out["seconds"] = time.time() - start
    return out


def init_from_bank(bank, sex: str, space: str, targets: dict[str, float], height_cm: float, k: int) -> list[np.ndarray]:
    """The unit parameters of the `k` bank subjects (synthetic training set) closest to the targets once scaled to the subject's height,
    nearest first (the navel girth is ranked on the bank's natural waist, which the bank has)."""
    names = list(targets)
    sigma = np.array([SIGMA[kind_of(n)] for n in names])
    t = np.array([targets[n] for n in names])
    scale = (height_cm / bank.height_cm)[:, None]
    m = np.column_stack([bank.cm["waist" if n == "waist_navel" else n] for n in names]) * scale
    best = np.argsort((((m - t) / sigma) ** 2).sum(axis=1))[:k]
    return [from_phenotype(space, sex, {key: float(v[j]) for key, v in bank.phenotype.items()}) for j in best]


RUNS = {
    # name: (space, which measures are fitted, the arms' abduction the fit is scored in: ANSUR is taped arms down)
    "all_matched": ("trained", "all", DOWN_DEG),
    "direct_only": ("trained", "direct", DOWN_DEG),
    "all_matched_wide": ("wide", "all", DOWN_DEG),
}


def run(tables: dict[str, Table], bank: dict, out: Path, per_stratum: int, seed: int, workers: int, runs: tuple[str, ...] = tuple(RUNS)) -> dict:
    """Fits every sampled subject under every run and writes <out>/fit_<run>_<sex>.jsonl; returns the sample description."""
    out.mkdir(parents=True, exist_ok=True)
    jobs, sample = [], {}
    for sex, t in tables.items():
        rows, weights = stratified_sample(t, per_stratum, seed, scored_names(sex))
        sample[sex] = {"rows": rows.tolist(), "weights": weights.tolist()}
        for run_name in runs:
            space, which, pose_deg = RUNS[run_name]
            names = fit_names(sex, which)
            for i in rows:
                targets = {n: float(t.cm[n][i]) for n in names}
                h = float(t.height_cm[i])
                jobs.append(
                    {
                        "row": int(i),
                        "sex": sex,
                        "run": run_name,
                        "space": space,
                        "pose_deg": pose_deg,
                        "targets": targets,
                        "height_cm": h,
                        "starts": [u.tolist() for u in init_from_bank(bank[sex], sex, space, targets, h, 2 * MAX_STARTS)],
                    }
                )
    jobs.sort(key=lambda j: (j["run"] != "all_matched", j["sex"], j["row"]))
    done = {name: {s: [] for s in tables} for name in runs}
    started = time.time()
    with mp.get_context("spawn").Pool(workers, _init, (1,)) as pool:
        for k, res in enumerate(pool.imap_unordered(_task, jobs, chunksize=1), 1):
            done[res["run"]][res["sex"]].append(res)
            with (out / f"fit_{res['run']}_{res['sex']}.partial.jsonl").open("a", encoding="utf-8") as f:
                f.write(json.dumps(res) + "\n")
            if k % 20 == 0:
                print(f"fit {k}/{len(jobs)} {time.time() - started:.0f} s", flush=True)
    for run_name in runs:
        for sex in tables:
            with (out / f"fit_{run_name}_{sex}.jsonl").open("w", encoding="utf-8") as f:
                for res in sorted(done[run_name][sex], key=lambda r: r["row"]):
                    f.write(json.dumps(res) + "\n")
            (out / f"fit_{run_name}_{sex}.partial.jsonl").unlink(missing_ok=True)
    return sample


def refit(tables: dict[str, Table], prev: Path, out: Path, workers: int, runs: tuple[str, ...]) -> dict:
    """Fits every subject of finished runs again under today's tape definitions, from each subject's own best body there (one start; the
    definitions moved, the person did not), and writes <out>/fit_<run>_<sex>.jsonl with the earlier cost kept as `previous_cost`. The sample
    is the earlier one (returned, to be written as fit_sample.json)."""
    sample = json.loads((prev / "fit_sample.json").read_text(encoding="utf-8"))
    out.mkdir(parents=True, exist_ok=True)
    jobs = []
    for run_name in runs:
        space, which, pose_deg = RUNS[run_name]
        for sex, t in tables.items():
            names = fit_names(sex, which)
            for line in (prev / f"fit_{run_name}_{sex}.jsonl").read_text(encoding="utf-8").splitlines():
                r = json.loads(line)
                if not r.get("fit"):
                    continue
                i = int(r["row"])
                jobs.append(
                    {
                        "row": i,
                        "sex": sex,
                        "run": run_name,
                        "space": space,
                        "pose_deg": pose_deg,
                        "targets": {n: float(t.cm[n][i]) for n in names},
                        "height_cm": float(t.height_cm[i]),
                        "starts": [r["fit"]["u"]],
                        "previous_cost": r["fit"]["cost"],
                    }
                )
    done = {name: {s: [] for s in tables} for name in runs}
    started = time.time()
    with mp.get_context("spawn").Pool(workers, _init, (1,)) as pool:
        for k, res in enumerate(pool.imap_unordered(_task, jobs, chunksize=1), 1):
            done[res["run"]][res["sex"]].append(res)
            if k % 20 == 0 or k == len(jobs):
                print(f"refit {k}/{len(jobs)} {time.time() - started:.0f} s", flush=True)
    for run_name in runs:
        for sex in tables:
            with (out / f"fit_{run_name}_{sex}.jsonl").open("w", encoding="utf-8") as f:
                for res in sorted(done[run_name][sex], key=lambda r: r["row"]):
                    f.write(json.dumps(res) + "\n")
    return sample
