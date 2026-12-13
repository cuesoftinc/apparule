"""Navel girth and landmark heights of the synthetic bodies, which their truth files do not carry.

Each body of a synthetic set is rebuilt from the phenotype its truth.json records (Anny's own rest pose, arms out; the trunk sections leave the arms
out, so the pose does not touch these values) and taped: the navel girth ANSUR's waist is taken at, and the heights above the floor of the navel, crotch,
neck base, knee and ankle. With the real bodies' landmark heights (cervicale, navel, crotch, knee epicondyle, malleolus) they make vertical drops
defined the same way on both sides. Needs torch and anny.
"""

import json
import multiprocessing as mp
from pathlib import Path

import numpy as np

from benchmark.body_truth import BodyTape, MeasureError
from dataset_validation import landmarks

_W: dict = {}


def _init() -> None:
    import torch

    torch.set_num_threads(1)
    from benchmark.synth.anny_body import AnnyBodies

    _W["bodies"] = AnnyBodies(phenotypes="all")


def _one(path: str) -> dict:
    bodies = _W["bodies"]
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    body = bodies.build(data["meta"]["phenotype"])
    tape = BodyTape(body.vertices, bodies.faces, body.joints, bodies.arm_mask, bodies.waist_ring(body.vertices))
    j, floor = tape.j, tape.floor
    out: dict = {"subject": Path(path).parent.name, "sex": data["sex"], "height_cm": tape.stature * 100}
    try:
        out |= {
            "waist_navel": landmarks.navel_girth(tape, body.vertices),
            "navel": (landmarks.navel_z(body.vertices) - floor) * 100,
            "crotch": (tape.crotch_z() - floor) * 100,
            "neck_base": (j["neck_base"][2] - floor) * 100,
            "knee": float(np.mean([j["knee_l"][2], j["knee_r"][2]]) - floor) * 100,
            "ankle": float(np.mean([j["ankle_l"][2], j["ankle_r"][2]]) - floor) * 100,
            "waist_ring": (bodies.waist_ring(body.vertices)[0] - floor) * 100,
        }
    except (MeasureError, ValueError):
        out["failed"] = True
    return out


def measure(folder: Path, workers: int) -> list[dict]:
    paths = sorted(str(p) for p in Path(folder).glob("subject_*/truth.json"))
    with mp.get_context("spawn").Pool(workers, _init) as pool:
        return pool.map(_one, paths, chunksize=20)


def load(path: Path, folder: Path) -> dict[str, dict[str, np.ndarray]]:
    """The measured file as arrays per sex, in the order SynTable lists the subjects of `folder` (sorted subject folders), with `ok` flags."""
    rows = {r["subject"]: r for r in json.loads(Path(path).read_text(encoding="utf-8"))}
    out: dict[str, dict[str, np.ndarray]] = {}
    for sex in ("women", "men"):
        names = sorted(p.parent.name for p in Path(folder).glob(f"subject_*_{sex}/truth.json"))
        got = [rows[n] for n in names]
        keys = ("waist_navel", "navel", "crotch", "neck_base", "knee", "ankle", "waist_ring", "height_cm")
        out[sex] = {k: np.array([r.get(k, np.nan) for r in got]) for k in keys}
    return out
