"""Trains anny_fit_v1 on synthetic Anny captures and writes the models folder (net.npz, meta.json) that anny_fit.estimate loads.

    python -m anny_fit.train --set NAME TRAIN.npz PHOTOS_DIR [--set ...] --out ~/work/apparule-ml/models/anny_fit_v1_r3 [--members 5] [--epochs 100]

Each TRAIN.npz is `python -m anny_fit.dataset` on a training set (benchmark.synth.generate --profile train, a seed range that no benchmark set
uses), PHOTOS_DIR the folder it came from. Every training capture is shown at its exact stature and at two typed heights (the stature off by up
to 2 cm, rounded to a cm or an inch), so the lengths do not lean on an exact stature. A tenth of the captures is held out: scored with typed
heights, it picks per measure whether the direct prediction, the arms-down tape of the fitted body or their mean is used, and it sets the two refusal
limits (the ensemble agreement a capture must reach, and the residual the posed body may leave); the envelope (anny_fit/envelope.py: the
trained arm angles and each view's distance from the training views) is fitted on the training part and its limits set on the held-out part.
The benchmark sets (v1, the held-out set and the arm sets) are never read here.
"""

import argparse
import json
import platform
import sys
import time
from pathlib import Path

import numpy as np

from anny_fit import METHOD
from anny_fit import evaluate as ev
from anny_fit.dataset import FITTED, SEXES, Arrays
from anny_fit.envelope import Envelope
from anny_fit.estimate import capture_agreement
from anny_fit.regress import train_mlp
from benchmark.body_truth import TRUTH_DEFINITIONS
from benchmark.fields import ALL_NAMES, TEMPLATES, target_cm

TRUTH_POSES = ("down", "front")  # arms hanging (anny_fit.body.DOWN_DEG), or the front photo's pose (sets taped before 7 Dec 2026)
AGREEMENT_PERCENTILE = 1.0  # the confidence floor is the held-out captures' 1st percentile of ensemble agreement
RESIDUAL_PERCENTILE = 99.0


def sets_meta(sets: list[tuple[str, str, str]]) -> dict[str, dict[str, str]]:
    """The training sets as meta.json records them: the file and the set's name, never a local path, so the file written here is the file published."""
    return {name: {"file": Path(npz).name, "photos": name} for name, npz, _ in sets}


def split(arrays: Arrays, val_fraction: float, seed: int) -> tuple[Arrays, Arrays]:
    order = np.random.default_rng(seed).permutation(len(arrays))
    n_val = max(1, int(round(val_fraction * len(arrays))))
    return arrays.take(np.sort(order[n_val:])), arrays.take(np.sort(order[:n_val]))


def augmented(arrays: Arrays, typed_draws: int, seed: int) -> tuple[np.ndarray, np.ndarray]:
    """Network inputs and targets: every capture at its exact stature with a typed weight, then at `typed_draws` typed heights, the weight typed on
    every second draw and left out on the others (a weight is optional, so one network answers both)."""
    rng = np.random.default_rng(seed)
    xs, ys = [ev.model_input(arrays, None, ev.typed_weights(arrays.masses, rng))], [ev.targets(arrays)]
    for k in range(typed_draws):
        weights = ev.typed_weights(arrays.masses, rng) if k % 2 == 1 else None
        xs.append(ev.model_input(arrays, ev.typed_heights(arrays.height_cm, rng), weights))
        ys.append(ev.targets(arrays))
    return np.concatenate(xs), np.concatenate(ys)


def choose_sources(direct: np.ndarray, mesh: np.ndarray, truth: np.ndarray) -> tuple[dict[str, str], dict[str, dict[str, float]]]:
    """Per measure, the route with the lowest mean absolute error on the held-out captures, where the tape could be read."""
    ok_rows = ~np.isnan(mesh).all(axis=1)
    sources, scores = {}, {}
    for j, name in enumerate(ALL_NAMES):
        ok = ok_rows & ~np.isnan(truth[:, j]) & ~np.isnan(mesh[:, j])
        if not ok.any():
            sources[name], scores[name] = "direct", {}
            continue
        candidates = {
            "direct": direct[ok, j],
            "mesh": mesh[ok, j],
            "mean": (direct[ok, j] + mesh[ok, j]) / 2,
        }
        scores[name] = {k: float(np.abs(v - truth[ok, j]).mean()) for k, v in candidates.items()}
        sources[name] = min(scores[name], key=scores[name].get)
    return sources, scores


def agreements(spread: np.ndarray, sexes: np.ndarray) -> np.ndarray:
    """Each capture's ensemble agreement over its sex's template (estimate.capture_agreement)."""
    return np.array([capture_agreement(dict(zip(ALL_NAMES, row, strict=True)), TEMPLATES[SEXES[int(s)]]) for row, s in zip(spread, sexes, strict=True)])


def mismatched(arrays: Arrays, seed: int) -> Arrays:
    """The same captures with the side view of another capture of the same sex: two photos that cannot be one person, the case the
    ensemble agreement has to catch when a photo is not of the same body."""
    from dataclasses import replace

    from anny_fit.features import VIEW_DIM

    rng = np.random.default_rng(seed)
    raw = arrays.raw.copy()
    for i in range(len(arrays)):
        others = np.flatnonzero((arrays.sex == arrays.sex[i]) & (np.arange(len(arrays)) != i))
        raw[i, VIEW_DIM:] = arrays.raw[rng.choice(others), VIEW_DIM:]
    return replace(arrays, raw=raw)


def rechoose(model_dir: Path, val: Arrays, seed: int, workers: int) -> int:
    """A trained model's routes chosen again, as training now chooses them: on every held-out capture (the same split and typed heights),
    the direct prediction against the arms-down tape of the fitted body and their mean. Rewrites `source` and the route scores in meta.json."""
    from anny_fit.regress import MLPEnsemble

    path = model_dir / "meta.json"
    meta = json.loads(path.read_text(encoding="utf-8"))
    net = MLPEnsemble.load(model_dir / "net.npz")
    heights = ev.typed_heights(val.height_cm, np.random.default_rng(seed + 1))
    pred = ev.predict(net, val, heights)
    hanging = ev.hanging_measures(val.sex, pred.params, heights, workers=workers)
    sources, scores = choose_sources(pred.direct, hanging, val.measures)
    changed = {n: (meta["source"].get(n), sources[n]) for n in sources if meta["source"].get(n) != sources[n]}
    meta["source"] = sources
    for n, sc in scores.items():
        if n in meta["heldout_mae_cm"]:
            meta["heldout_mae_cm"][n] |= {k: round(v, 3) for k, v in sc.items() if k != "direct"}
    meta["train"]["tape_route_scored"] = len(val)
    path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    print(f"routes chosen on {len(val)} held-out captures; changed: {changed}", file=sys.stderr)
    return 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--set", nargs=3, action="append", metavar=("NAME", "TRAIN_NPZ", "PHOTOS_DIR"), required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--members", type=int, default=5)
    ap.add_argument("--epochs", type=int, default=100)
    ap.add_argument("--typed-draws", type=int, default=4, help="typed-height copies of every training capture, besides the exact one")
    ap.add_argument("--hidden", type=int, nargs="+", default=[384, 384])
    ap.add_argument("--val-fraction", type=float, default=0.1)
    ap.add_argument("--mesh-val", type=int, default=200, help="held-out captures whose fitted body is refined and taped, to choose the routes")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--truth-pose", choices=TRUTH_POSES, default="down", help="the pose the sets' truth was taped in (benchmark/synth/retape.py re-tapes old sets arms down)")
    ap.add_argument("--rechoose", action="store_true", help="keep the model in --out and choose its routes again on every held-out capture's arms-down tape")
    args = ap.parse_args(argv)

    photos = {name: Path(folder) for name, _, folder in args.set}
    arrays = Arrays.join([Arrays.load(Path(npz)).tagged(name) for name, npz, _ in args.set])
    train, val = split(arrays, args.val_fraction, args.seed)
    if args.rechoose:
        return rechoose(args.out, val, args.seed, args.workers)
    x, y = augmented(train, args.typed_draws, args.seed)
    print(f"{len(train)} training captures ({len(x)} rows with typed heights) and {len(val)} held-out captures, {arrays.raw.shape[1]} raw features", file=sys.stderr)

    val_heights = ev.typed_heights(val.height_cm, np.random.default_rng(args.seed + 1))
    started = time.perf_counter()
    net = train_mlp(
        x,
        y,
        hidden=tuple(args.hidden),
        members=args.members,
        epochs=args.epochs,
        seed=args.seed,
        log=lambda m: print(m, file=sys.stderr, flush=True),
        val=(ev.model_input(val, val_heights), ev.targets(val)),  # without a weight, the stricter reading
    )
    train_seconds = time.perf_counter() - started
    print(f"trained in {train_seconds:.0f} s", file=sys.stderr)

    val_weights = ev.typed_weights(val.masses, np.random.default_rng(args.seed + 3))
    pred_exact, pred = ev.predict(net, val), ev.predict(net, val, val_heights)
    direct_exact = ev.mae_table(pred_exact.direct, val.measures)
    direct_typed = ev.mae_table(pred.direct, val.measures)
    direct_weight = ev.mae_table(ev.predict(net, val, val_heights, val_weights).direct, val.measures)

    # the routes: the arms-down tape needs no photo, so every held-out capture scores them; the refinement, which only sets the residual
    # ceiling, runs on the first `mesh_val`
    hanging = ev.hanging_measures(val.sex, pred.params, val_heights, workers=args.workers)
    sources, scores = choose_sources(pred.direct, hanging, val.measures)
    unreadable = int(np.isnan(hanging).all(axis=1).sum())
    print(f"routes chosen on {len(val)} held-out captures; {unreadable} bodies could not be taped", file=sys.stderr)
    have = [k for k, i in enumerate(val.ids) if (photos[i.split("/", 1)[0]] / i.split("/", 1)[1]).is_dir()][: args.mesh_val]
    n_mesh = len(have)
    mesh_started = time.perf_counter()
    folders = [photos[val.ids[k].split("/", 1)[0]] / val.ids[k].split("/", 1)[1] for k in have]
    _, residual = ev.mesh_measures(folders, val.sex[have], pred.params[have], val_heights[have], workers=args.workers)
    mesh_seconds = (time.perf_counter() - mesh_started) / n_mesh
    print(f"refine {mesh_seconds:.1f} s per capture (pool of {args.workers}) on {n_mesh} held-out captures, for the residual ceiling", file=sys.stderr)

    agree = agreements(pred.spread, val.sex)
    floor = float(np.percentile(agree, AGREEMENT_PERCENTILE))
    ceiling = float(np.nanpercentile(residual, RESIDUAL_PERCENTILE))
    print(f"ensemble agreement on held-out captures: min {agree.min():.3f}, floor (1st percentile) {floor:.3f}; residual ceiling {ceiling:.4f}", file=sys.stderr)

    agree_mismatched = agreements(ev.predict(net, mismatched(val, args.seed + 2), val_heights).spread, val.sex)
    caught = float((agree_mismatched < floor).mean())
    print(f"held-out captures refused by the floor: {float((agree < floor).mean()):.3f}; with another capture's side view: {caught:.3f}", file=sys.stderr)

    envelope = Envelope.fit(train.raw, val.raw, arm_raw=arrays.raw)
    outside = sum(envelope.check(row) is not None for row in val.raw)
    shown = f"arm angles {envelope.limits['arm_deg']}, views {envelope.limits['front']} {envelope.limits['side']}"
    print(f"envelope: {shown}; refuses {outside} of {len(val)} held-out captures", file=sys.stderr)

    args.out.mkdir(parents=True, exist_ok=True)
    net.save(args.out / "net.npz")
    envelope.save(args.out / "envelope.npz")
    meta = {
        "method": METHOD,
        "label": "SYNTHETIC: trained on Anny captures only",
        "weight_input": True,
        "truth_pose": args.truth_pose,
        "truth_definitions": TRUTH_DEFINITIONS,
        "outputs": [*ALL_NAMES, *FITTED],
        "source": sources,
        "envelope": {**envelope.limits, "heldout_refused": outside},
        "confidence_floor": round(floor, 4),
        "residual_ceiling": round(ceiling, 5),
        "refusal_limits": {
            "agreement_percentile": AGREEMENT_PERCENTILE,
            "residual_percentile": RESIDUAL_PERCENTILE,
            "heldout_agreement_min": round(float(agree.min()), 4),
            "heldout_agreement_median": round(float(np.median(agree)), 4),
            "heldout_refused_by_floor": round(float((agree < floor).mean()), 4),
            "mismatched_pairs_refused_by_floor": round(caught, 4),
        },
        "heldout_mae_cm": {
            n: {
                "direct_exact": round(direct_exact[n][0], 3),
                "direct_typed": round(direct_typed[n][0], 3),
                "direct_typed_weight": round(direct_weight[n][0], 3),
                **{k: round(v, 3) for k, v in scores.get(n, {}).items() if k != "direct"},
            }
            for n in direct_typed
        },
        "train": {
            "sets": sets_meta(args.set),
            "captures": len(train),
            "rows": len(x),
            "typed_draws": args.typed_draws,
            "heldout": len(val),
            "tape_route_scored": len(val),
            "residual_scored": n_mesh,
            "members": args.members,
            "epochs": args.epochs,
            "hidden": args.hidden,
            "seconds": round(train_seconds, 1),
            "refine_tape_seconds_per_capture": round(mesh_seconds, 2),
            "python": platform.python_version(),
        },
    }
    (args.out / "meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    for n in ALL_NAMES:
        if n in direct_typed:
            print(
                f"  {n:24s} direct typed {direct_typed[n][0]:5.2f}  chosen {sources[n]:6s} {scores.get(n, {}).get(sources[n], float('nan')):5.2f}  target {target_cm(n)}",
                file=sys.stderr,
            )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
