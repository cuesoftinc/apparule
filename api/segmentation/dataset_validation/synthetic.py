"""The synthetic benchmark's subjects (truth.json per subject folder, benchmark/synth/generate.py) as arrays per sex."""

import json
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from benchmark.fields import ALL_NAMES, TEMPLATES
from dataset_validation.ansur import DatasetError


@dataclass
class SynTable:
    sex: str
    n: int
    height_cm: np.ndarray
    bmi: np.ndarray  # Anny's own estimate (mass at a fixed density)
    cm: dict[str, np.ndarray]
    phenotype: dict[str, np.ndarray]
    levels: dict[str, np.ndarray] | None = None  # the navel girth and landmark heights of the rebuilt bodies (levels.py), once attached

    @property
    def weight_kg(self) -> np.ndarray:
        return self.bmi * (self.height_cm / 100.0) ** 2


def load(folder: Path) -> dict[str, SynTable]:
    """Every subject folder with a truth.json, split by sex; raises DatasetError when the folder holds none."""
    rows: dict[str, list[dict]] = {"women": [], "men": []}
    for path in sorted(Path(folder).glob("subject_*/truth.json")):
        data = json.loads(path.read_text(encoding="utf-8"))
        rows[data["sex"]].append(data)
    if not any(rows.values()):
        raise DatasetError(f"{folder}: no subject_*/truth.json")
    out = {}
    for sex, items in rows.items():
        cm = {n: np.array([d["measures"][n] for d in items]) for n in ALL_NAMES if all(n in d["measures"] for d in items) and items}
        if items:
            for n in TEMPLATES[sex]:
                if n not in cm:
                    raise DatasetError(f"{folder}: a {sex} subject has no {n}")
        keys = list(items[0]["meta"]["phenotype"]) if items else []
        out[sex] = SynTable(
            sex,
            len(items),
            np.array([d["height_cm"] for d in items]),
            np.array([d["meta"]["bmi_anny"] for d in items]),
            cm,
            {k: np.array([d["meta"]["phenotype"].get(k, np.nan) for d in items]) for k in keys},
        )
    return out
