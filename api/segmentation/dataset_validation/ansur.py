"""ANSUR II public CSVs (US Army 2012, mm and kg*10, latin-1) as arrays per sex, with every template measure derived in cm."""

import csv
import hashlib
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from dataset_validation.measure_map import EXTRA, MAP, UNMATCHED, ansur_columns

FILES = {"women": "ANSUR_II_FEMALE_Public.csv", "men": "ANSUR_II_MALE_Public.csv"}
SEGMENT_COLUMNS = ("acromionradialelength", "radialestylionlength", "sleeveoutseam")
LB_KG = 0.45359237
CM_PER_IN = 2.54
DOD_RACE = {1: "white", 2: "black", 3: "hispanic", 4: "asian", 5: "native american", 6: "pacific islander", 8: "other"}


class DatasetError(ValueError):
    pass


@dataclass
class Table:
    sex: str
    n: int
    height_cm: np.ndarray
    weight_kg: np.ndarray
    age: np.ndarray
    race: np.ndarray  # DODRace code per subject
    cm: dict[str, np.ndarray]  # every matched template measure and the extra mesh measures, nan where a source column is blank
    weight_self_kg: np.ndarray  # the weight the person reported (Weightlbs), what a customer would type
    segments: dict[str, np.ndarray]  # acromion to radiale, radiale to stylion and the sleeve outseam, cm
    height_self_cm: np.ndarray | None = None  # the height the person reported (Heightin, whole inches), what a customer would type

    @property
    def bmi(self) -> np.ndarray:
        return self.weight_kg / (self.height_cm / 100.0) ** 2

    def complete(self, names: tuple[str, ...]) -> np.ndarray:
        """Rows with height, weight and every named measure present."""
        ok = np.isfinite(self.height_cm) & np.isfinite(self.weight_kg)
        for n in names:
            ok &= np.isfinite(self.cm[n])
        return ok


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _number(text: str) -> float:
    try:
        return float(text)
    except ValueError:
        return float("nan")


def read_csv(path: Path) -> dict[str, np.ndarray]:
    """The columns the map needs plus stature, weight, age and race, as float arrays (blank cells are nan)."""
    wanted = set(ansur_columns()) | {"stature", "weightkg", "Weightlbs", "Heightin", "Age", "DODRace", *SEGMENT_COLUMNS}
    with path.open(encoding="latin-1", newline="") as f:
        reader = csv.DictReader(f)
        missing = wanted - set(reader.fieldnames or ())
        if missing:
            raise DatasetError(f"{path}: columns missing: {sorted(missing)}")
        cols: dict[str, list[float]] = {c: [] for c in wanted}
        for row in reader:
            for c in wanted:
                cols[c].append(_number(row[c]))
    if not cols["stature"]:
        raise DatasetError(f"{path}: no rows")
    return {c: np.array(v) for c, v in cols.items()}


def load(folder: Path) -> dict[str, Table]:
    """Both sexes; raises DatasetError on a missing file, a missing column or an implausible unit."""
    out = {}
    for sex, name in FILES.items():
        path = Path(folder) / name
        if not path.is_file():
            raise DatasetError(f"{path}: not found")
        raw = read_csv(path)
        height = raw["stature"] / 10.0
        if not 140 <= np.nanmedian(height) <= 190:
            raise DatasetError(f"{path}: median stature {np.nanmedian(height):.0f} is not millimetres of an adult")
        cm: dict[str, np.ndarray] = {}
        for measure, m in {**MAP, **EXTRA}.items():
            if m.tier == UNMATCHED:
                continue
            total = np.zeros(len(height))
            for col, coef in m.columns:
                total = total + coef * raw[col]
            cm[measure] = total / 10.0
        segments = {c: raw[c] / 10.0 for c in SEGMENT_COLUMNS}
        out[sex] = Table(sex, len(height), height, raw["weightkg"] / 10.0, raw["Age"], raw["DODRace"], cm, raw["Weightlbs"] * LB_KG, segments, raw["Heightin"] * CM_PER_IN)
    return out
