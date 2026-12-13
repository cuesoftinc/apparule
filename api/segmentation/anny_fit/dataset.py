"""A folder of subject folders (benchmark/dataset.py format) turned into the arrays the learned fit trains and is scored on.

    python -m anny_fit.dataset DATA_DIR OUT.npz [--workers 4]

Each subject's two photos go through the same decode and pose detection as the service, and `features.raw_features` reads
the detections. The truth (the taped measures and the Anny phenotype that made the body) is read from truth.json, so a set
needs the `meta.phenotype` block the synthetic generator writes. Generated data and the arrays live outside the repository.
"""

import argparse
import json
import sys
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from anny_fit.features import raw_features
from benchmark.fields import ALL_NAMES

PARAMS = ("gender", "age", "muscle", "weight", "height", "proportions", "cupsize", "firmness", "african", "asian", "caucasian")
# What the learned fit predicts besides the measures: the height is solved from the stature, the third race share is what is left.
FITTED = ("gender", "age", "muscle", "weight", "proportions", "cupsize", "firmness", "african", "asian")
PARAM_DEFAULTS = {"cupsize": 0.5, "firmness": 0.5, "african": 1 / 3, "asian": 1 / 3, "caucasian": 1 / 3}
SEXES = ("women", "men")


@dataclass
class Arrays:
    ids: list[str]
    sex: np.ndarray  # 0 women, 1 men
    height_cm: np.ndarray  # the mesh's stature
    raw: np.ndarray  # (n, raw feature dim), dimensionless
    measures: np.ndarray  # (n, len(ALL_NAMES)) in cm, NaN where the sex's template has no such measure
    params: np.ndarray  # (n, len(PARAMS))
    arm_deg: np.ndarray  # (n, 2) front, side abduction
    weight_kg: np.ndarray | None = None  # (n,) the body's mass, NaN or None where a set did not record it

    def save(self, path: Path) -> None:
        np.savez_compressed(
            path,
            ids=np.array(self.ids),
            sex=self.sex,
            height_cm=self.height_cm,
            raw=self.raw,
            measures=self.measures,
            params=self.params,
            arm_deg=self.arm_deg,
            weight_kg=self.masses,
        )

    @property
    def masses(self) -> np.ndarray:
        return np.full(len(self), np.nan) if self.weight_kg is None else self.weight_kg

    @classmethod
    def load(cls, path: Path) -> "Arrays":
        z = np.load(path, allow_pickle=False)
        return cls([str(i) for i in z["ids"]], z["sex"], z["height_cm"], z["raw"], z["measures"], z["params"], z["arm_deg"], z["weight_kg"] if "weight_kg" in z else None)

    def tagged(self, tag: str) -> "Arrays":
        """The same arrays with every id prefixed `tag/`, so sets drawn with the same folder names can be joined."""
        return Arrays([f"{tag}/{i}" for i in self.ids], self.sex, self.height_cm, self.raw, self.measures, self.params, self.arm_deg, self.weight_kg)

    @classmethod
    def join(cls, parts: list["Arrays"]) -> "Arrays":
        return cls(
            [i for p in parts for i in p.ids],
            *(np.concatenate([getattr(p, f) for p in parts]) for f in ("sex", "height_cm", "raw", "measures", "params", "arm_deg")),
            np.concatenate([p.masses for p in parts]),
        )

    def __len__(self) -> int:
        return len(self.ids)

    def take(self, idx: np.ndarray) -> "Arrays":
        return Arrays(
            [self.ids[i] for i in idx],
            self.sex[idx],
            self.height_cm[idx],
            self.raw[idx],
            self.measures[idx],
            self.params[idx],
            self.arm_deg[idx],
            None if self.weight_kg is None else self.weight_kg[idx],
        )


def read_truth(folder: Path) -> dict:
    data = json.loads((folder / "truth.json").read_text(encoding="utf-8"))
    meta = data.get("meta", {})
    phenotype = meta.get("phenotype", {})
    params = [float(phenotype.get(k, PARAM_DEFAULTS.get(k, np.nan))) for k in PARAMS]
    measures = [float(data["measures"].get(n, np.nan)) for n in ALL_NAMES]
    arm = meta.get("arm_abduction_deg", {})
    return dict(
        sex=SEXES.index(data["sex"]),
        height_cm=float(data["height_cm"]),
        measures=measures,
        params=params,
        arm_deg=[float(arm.get("front", np.nan)), float(arm.get("side", np.nan))],
    )


def saved_detections(folder: Path):
    """The two Detections a synthetic silhouette set saved (benchmark/synth/realistic.py): the masks and the landmarks beside them."""
    import cv2

    from pose.detector import Detection, Landmark

    z = np.load(folder / "landmarks.npz")
    out = []
    for view in ("front", "side"):
        mask = cv2.imread(str(folder / f"{view}.png"), 0) > 0
        out.append(Detection(mask.shape[1], mask.shape[0], 1, [Landmark(*map(float, p)) for p in z[view]], mask))
    return out


def detect_subject(analyzer, folder: Path):
    """The two Detections of a subject's photos, decoded as the service decodes them; None when either has no person."""
    import cv2

    if (folder / "landmarks.npz").is_file():
        return saved_detections(folder)
    out = []
    for view in ("front", "side"):
        image = cv2.imdecode(np.frombuffer((folder / f"{view}.jpg").read_bytes(), np.uint8), cv2.IMREAD_COLOR)
        det = analyzer.analyze(image)
        if det.people == 0 or det.mask is None or not det.mask.any():
            return None
        out.append(det)
    return out


_ANALYZER = None


def _init() -> None:
    global _ANALYZER
    from pose.detector import PoseAnalyzer

    here = Path(__file__).resolve().parent.parent
    _ANALYZER = PoseAnalyzer(str(here / "pose_landmarker.task"), str(here / "selfie_segmenter.tflite"))


def _one(folder: Path):
    dets = detect_subject(_ANALYZER, folder)
    if dets is None:
        return folder.name, None
    return folder.name, (raw_features(*dets), read_truth(folder))


def extract(data: Path, workers: int = 1) -> tuple[Arrays, list[str]]:
    folders = sorted(p for p in Path(data).iterdir() if p.is_dir() and (p / "truth.json").exists())
    if not folders:
        raise SystemExit(f"{data}: no subject folders")
    if workers > 1:
        import multiprocessing as mp

        with mp.get_context("spawn").Pool(workers, _init) as pool:
            results = pool.map(_one, folders, chunksize=8)
    else:
        _init()
        results = [_one(f) for f in folders]
    ok = [(name, r) for name, r in results if r is not None]
    failed = [name for name, r in results if r is None]
    arrays = Arrays(
        [n for n, _ in ok],
        np.array([r[1]["sex"] for _, r in ok]),
        np.array([r[1]["height_cm"] for _, r in ok]),
        np.stack([r[0] for _, r in ok]),
        np.array([r[1]["measures"] for _, r in ok]),
        np.array([r[1]["params"] for _, r in ok]),
        np.array([r[1]["arm_deg"] for _, r in ok]),
    )
    return arrays, failed


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("data", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--workers", type=int, default=1)
    args = ap.parse_args(argv)
    arrays, failed = extract(args.data, args.workers)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    arrays.save(args.out)
    print(f"{len(arrays)} subjects, {len(failed)} without a person in a photo ({', '.join(failed[:5])}), features {arrays.raw.shape[1]}", file=sys.stderr)
    return 0 if len(arrays) else 2


if __name__ == "__main__":
    raise SystemExit(main())
