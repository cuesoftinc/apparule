"""Mendeley 'Body Measurements Datasets' (Kiru 2021, CC BY 4.0): whole inches, no weight, children and adults mixed.

The file's labels are widths for chest, waist and hips (the paper's table) and its adults' heights run far below any adult population,
so it is screened here and every screen is counted; it is not a ground truth for a tailor's tape.
"""

import csv
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from dataset_validation.ansur import DatasetError
from dataset_validation.measure_map import MAP, MENDELEY_COLUMNS

FILE = "Body Measurements _ original_CSV.csv"
CM_PER_IN = 2.54
ADULT_AGE = 18
HEIGHT_IN = (58.0, 80.0)  # 147 to 203 cm: the adults of any population this size


@dataclass
class Table:
    sex: str
    n: int
    height_cm: np.ndarray
    cm: dict[str, np.ndarray]  # template measure -> the Mendeley column carrying its label, in cm


@dataclass
class Screen:
    rows: int
    gender_known: int
    adults: int
    adult_height_plausible: int
    adult_median_height_cm: float
    adult_height_below_130_cm: int


def load(folder: Path) -> tuple[dict[str, Table], Screen]:
    """Adults with a stated gender and a plausible height, per sex, with the counts at each screen."""
    path = Path(folder) / FILE
    if not path.is_file():
        raise DatasetError(f"{path}: not found")
    with path.open(encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        rows = [{k.strip(): v.strip() for k, v in r.items()} for r in reader]
    need = {"Gender", "Age", "TotalHeight", *MENDELEY_COLUMNS}
    if not rows or need - set(rows[0]):
        raise DatasetError(f"{path}: columns missing: {sorted(need - set(rows[0] if rows else {}))}")

    def num(r: dict[str, str], k: str) -> float:
        try:
            return float(r[k])
        except ValueError:
            return float("nan")

    known = [r for r in rows if r["Gender"] in ("1", "2")]
    adults = [r for r in known if num(r, "Age") >= ADULT_AGE]
    heights = np.array([num(r, "TotalHeight") for r in adults])
    plausible = [r for r in adults if HEIGHT_IN[0] <= num(r, "TotalHeight") <= HEIGHT_IN[1]]
    screen = Screen(
        rows=len(rows),
        gender_known=len(known),
        adults=len(adults),
        adult_height_plausible=len(plausible),
        adult_median_height_cm=float(np.nanmedian(heights) * CM_PER_IN),
        adult_height_below_130_cm=int((heights * CM_PER_IN < 130).sum()),
    )
    out = {}
    for sex, code in (("men", "1"), ("women", "2")):
        sub = [r for r in plausible if r["Gender"] == code]
        by_column = {c: np.array([num(r, c) for r in sub]) * CM_PER_IN for c in MENDELEY_COLUMNS}
        cm = {n: by_column[m.mendeley] for n, m in MAP.items() if m.mendeley}
        out[sex] = Table(sex, len(sub), np.array([num(r, "TotalHeight") for r in sub]) * CM_PER_IN, cm)
    return out, screen
