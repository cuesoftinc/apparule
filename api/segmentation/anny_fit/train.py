"""Trains anny_fit_v1 on synthetic Anny captures and writes the models folder (net.npz, meta.json) that anny_fit.fit loads.

    python -m anny_fit.train TRAIN.npz --out ~/work/apparule-ml/models/anny_fit_v1 [--members 5] [--epochs 120] [--workers 4]

TRAIN.npz is `python -m anny_fit.dataset` on a training set (benchmark.synth.generate --profile train, a seed range that no benchmark set
uses). A tenth of it is held out: it picks, per measure, whether the direct prediction, the tape on the fitted body or their mean is
used, and it is where the model is scored while it is built. The benchmark sets (v1 and the held-out set) are never read here.
"""

import argparse
import json
import platform
import sys
import time
from pathlib import Path

import numpy as np

from anny_fit import evaluate as ev
from anny_fit.dataset import Arrays
from anny_fit.fit import FITTED, METHOD
from anny_fit.regress import train_mlp
from benchmark.fields import ALL_NAMES, target_cm


def split(arrays: Arrays, val_fraction: float, seed: int) -> tuple[Arrays, Arrays]:
    order = np.random.default_rng(seed).permutation(len(arrays))
    n_val = max(1, int(round(val_fraction * len(arrays))))
    return arrays.take(np.sort(order[n_val:])), arrays.take(np.sort(order[:n_val]))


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


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("train", type=Path)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--members", type=int, default=5)
    ap.add_argument("--epochs", type=int, default=120)
    ap.add_argument("--hidden", type=int, nargs="+", default=[384, 384])
    ap.add_argument("--val-fraction", type=float, default=0.1)
    ap.add_argument("--mesh-val", type=int, default=150, help="held-out captures whose fitted body is taped, to choose the routes")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--seed", type=int, default=0)
    args = ap.parse_args(argv)

    arrays = Arrays.load(args.train)
    train, val = split(arrays, args.val_fraction, args.seed)
    print(f"{len(train)} training and {len(val)} held-out captures, {arrays.raw.shape[1]} raw features", file=sys.stderr)

    started = time.perf_counter()
    net = train_mlp(
        ev.model_input(train),
        ev.targets(train),
        hidden=tuple(args.hidden),
        members=args.members,
        epochs=args.epochs,
        seed=args.seed,
        log=lambda m: print(m, file=sys.stderr, flush=True),
        val=(ev.model_input(val), ev.targets(val)),
    )
    train_seconds = time.perf_counter() - started
    print(f"trained in {train_seconds:.0f} s", file=sys.stderr)

    pred = ev.predict(net, val)
    direct_table = ev.mae_table(pred.direct, val.measures)

    sub = val.take(np.arange(min(args.mesh_val, len(val))))
    mesh_started = time.perf_counter()
    mesh = ev.mesh_measures(sub, pred.params[: len(sub)], workers=args.workers)
    mesh_seconds = (time.perf_counter() - mesh_started) / len(sub)
    sources, scores = choose_sources(pred.direct[: len(sub)], mesh, sub.measures)
    print(f"tape route {mesh_seconds:.1f} s per capture (pool of {args.workers}); {int(np.isnan(mesh).all(axis=1).sum())} bodies could not be taped", file=sys.stderr)

    args.out.mkdir(parents=True, exist_ok=True)
    net.save(args.out / "net.npz")
    meta = {
        "method": METHOD,
        "label": "SYNTHETIC: trained on Anny captures only",
        "outputs": [*ALL_NAMES, *FITTED],
        "source": sources,
        "heldout_mae_cm": {n: {"direct": round(direct_table[n][0], 3), **{k: round(v, 3) for k, v in scores.get(n, {}).items() if k != "direct"}} for n in direct_table},
        "train": {
            "file": args.train.name,
            "captures": len(train),
            "heldout": len(val),
            "tape_route_scored": len(sub),
            "members": args.members,
            "epochs": args.epochs,
            "hidden": args.hidden,
            "seconds": round(train_seconds, 1),
            "tape_seconds_per_capture": round(mesh_seconds, 2),
            "python": platform.python_version(),
        },
    }
    (args.out / "meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    for n in ALL_NAMES:
        if n in direct_table:
            print(
                f"  {n:24s} direct {direct_table[n][0]:5.2f}  chosen {sources[n]:6s} {scores.get(n, {}).get(sources[n], float('nan')):5.2f}  target {target_cm(n)}", file=sys.stderr
            )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
