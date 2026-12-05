"""C. The definition check: an Anny body fitted to a real subject's own tape values, then taped again by the estimator's code.

For each subject: the stature is solved exactly (as the estimator's BodyBuilder does), the other shape parameters are fitted to the
subject's matched tape values by a damped Gauss-Newton on the tape itself (anny_fit.tape.tape_measure on the front-photo pose, arms 45
degrees out), and the final body is taped with arms posed on its own. The error between that mesh measurement and the subject's tape
value is the definition gap plus what the Anny shape space cannot do; it caps the accuracy of any photo estimator that reports the mesh.
Needs torch and anny (benchmark/requirements-benchmark.txt).
"""

import json
import multiprocessing as mp
import time
from pathlib import Path

import numpy as np
from scipy.optimize import lsq_linear

from benchmark.fields import kind, target_cm
from benchmark.synth.generate import TRAIN
from dataset_validation.ansur import Table
from dataset_validation.measure_map import DIRECT, MAP, measures

SIGMA = {"circumference": 2.0, "length": 1.5}  # cm: the targets of C21 weigh a circumference and a length alike
ARM_DEG = 45.0  # the capture guide's front pose
STEP = 0.04  # finite-difference step of the first Jacobian, in the unit parameter space
PRIOR = 0.15  # pull of each unit parameter towards the middle of its range, in sigmas per unit; resolves directions no measure sees
HUBER = 2.5  # residuals beyond this many sigmas count linearly
ITERATIONS = 10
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

    def __init__(self, model, sex: str, space: str):
        from anny_fit.body import BodyBuilder
        from benchmark.synth.anny_body import arm_pose

        self.model, self.sex, self.space = model, sex, space
        self.builder = BodyBuilder(model)
        self.bodies = model.bodies
        self.arm_pose = arm_pose
        centre = self.builder.shape(sex, to_fitted(space, sex, np.full(len(FREE[sex]), 0.5)), 168.0 if sex == "women" else 178.0)
        self.pose = arm_pose(self.bodies, centre, ARM_DEG, 80)
        self.lo = np.zeros(len(FREE[sex]))
        self.hi = np.ones(len(FREE[sex]))

    def tape(self, shape: dict[str, float], stature_cm: float, pose) -> dict[str, float] | None:
        from anny_fit.tape import FittedBody, tape_measure

        body = self.bodies.build(shape, pose)
        v, j = to_stature(body.vertices, body.joints, stature_cm / 100.0)
        cm = tape_measure(self.model, FittedBody(v, v, j, 1.0), self.sex)
        return cm or None

    def measure(self, u: np.ndarray, stature_cm: float) -> dict[str, float] | None:
        shape = self.builder.shape(self.sex, to_fitted(self.space, self.sex, u), stature_cm)
        return self.tape(shape, stature_cm, self.pose)

    def final(self, u: np.ndarray, stature_cm: float) -> tuple[dict[str, float] | None, dict[str, float]]:
        """The fitted body re-measured with its arms posed on its own at 45 degrees; the shape parameters."""
        shape = self.builder.shape(self.sex, to_fitted(self.space, self.sex, u), stature_cm)
        return self.tape(shape, stature_cm, self.arm_pose(self.bodies, shape, ARM_DEG, 80)), shape

    def fit(self, targets: dict[str, float], stature_cm: float, starts: list[np.ndarray], iterations: int = ITERATIONS) -> dict:
        """The best of the fits from each start (lowest cost); `starts_cost` lists every start's cost."""
        fits = [self.fit_from(targets, stature_cm, u0, iterations) for u0 in starts]
        best = min(fits, key=lambda f: f["cost"])
        return best | {"starts_cost": [f["cost"] for f in fits], "start": fits.index(best), "evals": sum(f["evals"] for f in fits)}

    def fit_from(self, targets: dict[str, float], stature_cm: float, u0: np.ndarray, iterations: int) -> dict:
        names = list(targets)
        sigma = np.array([SIGMA[kind(n)] for n in names])
        t = np.array([targets[n] for n in names])
        big = np.full(len(names) + len(u0), 20.0)
        evals = 0

        def resid(u: np.ndarray) -> np.ndarray:
            nonlocal evals
            evals += 1
            m = self.measure(u, stature_cm)
            if m is None:
                return big
            return np.concatenate([(np.array([m[n] for n in names]) - t) / sigma, PRIOR * (u - 0.5)])

        def cost(r: np.ndarray) -> float:
            a = np.abs(r[: len(names)])
            return float(np.sum(np.where(a <= HUBER, a * a, HUBER * (2 * a - HUBER))) + np.sum(r[len(names) :] ** 2))

        u = np.clip(u0, 0.0, 1.0)
        r = resid(u)
        jac = np.zeros((len(r), len(u)))
        for i in range(len(u)):
            step = STEP if u[i] + STEP <= 1.0 else -STEP
            e = u.copy()
            e[i] += step
            jac[:, i] = (resid(e) - r) / step
        lam, best = 0.3, cost(r)
        stalls = 0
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
                u, r, best, lam = trial, rt, c, max(lam / 2, 1e-3)
            else:
                lam *= 4
                stalls += 1
            if stalls >= 3:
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


def _fitter(sex: str, space: str) -> Fitter:
    if (sex, space) not in _W["fitters"]:
        _W["fitters"][(sex, space)] = Fitter(_W["model"], sex, space)
    return _W["fitters"][(sex, space)]


def _task(job: dict) -> dict:
    start = time.time()
    f = _fitter(job["sex"], job["space"])
    res = f.fit(job["targets"], job["height_cm"], [np.array(u) for u in job["starts"]])
    cm, shape = f.final(np.array(res["u"]), job["height_cm"])
    fixed = f.measure(np.array(res["u"]), job["height_cm"])
    return {
        "row": job["row"],
        "sex": job["sex"],
        "run": job["run"],
        "fit": res,
        "cm": cm,
        "cm_fixed_pose": fixed,
        "shape": shape,
        "seconds": time.time() - start,
    }


def init_from_bank(bank, sex: str, space: str, targets: dict[str, float], height_cm: float, k: int) -> list[np.ndarray]:
    """The unit parameters of the `k` bank subjects (synthetic training set) closest to the targets once scaled to the subject's height."""
    names = list(targets)
    sigma = np.array([SIGMA[kind(n)] for n in names])
    t = np.array([targets[n] for n in names])
    scale = (height_cm / bank.height_cm)[:, None]
    m = np.column_stack([bank.cm[n] for n in names]) * scale
    best = np.argsort((((m - t) / sigma) ** 2).sum(axis=1))[:k]
    return [from_phenotype(space, sex, {key: float(v[j]) for key, v in bank.phenotype.items()}) for j in best]


RUNS = {
    # name: (space, which measures are fitted and then scored, starts: the closest bank subjects each fit starts from, the best kept)
    "all_matched": ("trained", "all", 3),
    "direct_only": ("trained", "direct", 1),  # five measures against seven to nine parameters: a flat objective, one start
    "all_matched_wide": ("wide", "all", 3),
}


def run(tables: dict[str, Table], bank: dict, out: Path, per_stratum: int, seed: int, workers: int, runs: tuple[str, ...] = tuple(RUNS)) -> dict:
    """Fits every sampled subject under every run and writes <out>/fit_<run>_<sex>.jsonl; returns the sample description."""
    out.mkdir(parents=True, exist_ok=True)
    jobs, sample = [], {}
    for sex, t in tables.items():
        names = measures(sex)
        rows, weights = stratified_sample(t, per_stratum, seed, names)
        sample[sex] = {"rows": rows.tolist(), "weights": weights.tolist()}
        for run_name in runs:
            space, which, starts = RUNS[run_name]
            fit_names = measures(sex, DIRECT) if which == "direct" else names
            for i in rows:
                targets = {n: float(t.cm[n][i]) for n in fit_names}
                h = float(t.height_cm[i])
                jobs.append(
                    {
                        "row": int(i),
                        "sex": sex,
                        "run": run_name,
                        "space": space,
                        "targets": targets,
                        "height_cm": h,
                        "starts": [u.tolist() for u in init_from_bank(bank[sex], sex, space, targets, h, starts)],
                    }
                )
    done = {name: {s: [] for s in tables} for name in runs}
    started = time.time()
    with mp.get_context("spawn").Pool(workers, _init, (1,)) as pool:
        for k, res in enumerate(pool.imap_unordered(_task, jobs, chunksize=2), 1):
            done[res["run"]][res["sex"]].append(res)
            if k % 50 == 0:
                print(f"fit {k}/{len(jobs)} {time.time() - started:.0f} s", flush=True)
    for run_name in runs:
        for sex in tables:
            with (out / f"fit_{run_name}_{sex}.jsonl").open("w", encoding="utf-8") as f:
                for res in sorted(done[run_name][sex], key=lambda r: r["row"]):
                    f.write(json.dumps(res) + "\n")
    return sample


def summarise(tables: dict[str, Table], sample: dict, out: Path, runs: tuple[str, ...] = tuple(RUNS)) -> dict:
    """Per run, sex and matched measure: the error of the fitted mesh's measure against the subject's tape value."""
    result: dict = {"sample": {s: {"n": len(v["rows"])} for s, v in sample.items()}, "runs": {}}
    for run_name in runs:
        _, which, _ = RUNS[run_name]
        result["runs"][run_name] = {}
        for sex, t in tables.items():
            fitted = set(measures(sex, DIRECT) if which == "direct" else measures(sex))
            rows = {r["row"]: r for r in map(json.loads, (out / f"fit_{run_name}_{sex}.jsonl").read_text(encoding="utf-8").splitlines())}
            idx = np.array(sample[sex]["rows"])
            w = np.array(sample[sex]["weights"])
            ok = np.array([rows[int(i)]["cm"] is not None for i in idx])
            per: dict = {}
            for n in measures(sex):
                err = np.array([(rows[int(i)]["cm"][n] - t.cm[n][i]) if rows[int(i)]["cm"] is not None else np.nan for i in idx])
                good = np.isfinite(err)
                a = np.abs(err[good])
                ww = w[good] / w[good].sum()
                black = (t.race[idx] == 2)[good]
                per[n] = {
                    "black": {"n": int(black.sum()), "mae": float(a[black].mean()), "bias": float(err[good][black].mean())},
                    "others": {"n": int((~black).sum()), "mae": float(a[~black].mean()), "bias": float(err[good][~black].mean())},
                    "tier": MAP[n].tier,
                    "fitted": n in fitted,
                    "n": int(good.sum()),
                    "mae": float(a.mean()),
                    "p90": float(np.percentile(a, 90)),
                    "bias": float(err[good].mean()),
                    "sd": float(err[good].std()),
                    "mae_weighted": float((a * ww).sum()),
                    "within_target": float((a <= target_cm(n)).mean()),
                    "tape_sd": float(t.cm[n][idx].std()),
                }
            pose = [
                np.abs(np.array([r["cm"][n] for n in measures(sex)]) - np.array([r["cm_fixed_pose"][n] for n in measures(sex)])).max()
                for r in rows.values()
                if r["cm"] and r["cm_fixed_pose"]
            ]
            result["runs"][run_name][sex] = {
                "n": int(len(idx)),
                "tape_failed": int((~ok).sum()),
                "fit_at_bounds": float(np.mean([bool(set(r["fit"]["at_bounds"]) - RACE_AXES) for r in rows.values()])),
                "bound_share": {k: float(np.mean([k in r["fit"]["at_bounds"] for r in rows.values()])) for k in FREE[sex] if k not in RACE_AXES},
                "fixed_pose_vs_own_pose_max_cm": {"median": float(np.median(pose)), "max": float(np.max(pose))} if pose else None,
                "seconds_per_fit": float(np.mean([r["seconds"] for r in rows.values()])),
                "measures": per,
            }
    return result
