"""Subject folders: front.jpg, side.jpg and truth.json (documented in docs/capture-qc.md §3)."""

import json
from dataclasses import dataclass
from pathlib import Path

from benchmark.fields import ALL_NAMES, TEMPLATES

SOURCES = ("synthetic-anny", "tape")


class DatasetError(ValueError):
    pass


@dataclass(frozen=True)
class Subject:
    id: str
    path: Path
    height_cm: float
    sex: str
    source: str
    truth_cm: dict[str, float]

    def image(self, view: str) -> bytes:
        return (self.path / f"{view}.jpg").read_bytes()


def load_truth(path: Path) -> dict:
    """Validate one truth.json and return it. Raises DatasetError naming the file and the problem."""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as e:
        raise DatasetError(f"{path}: {e}") from e
    if not isinstance(data, dict):
        raise DatasetError(f"{path}: not an object")
    height = data.get("height_cm")
    if not isinstance(height, (int, float)) or isinstance(height, bool) or not 100 <= height <= 230:
        raise DatasetError(f"{path}: height_cm must be a number from 100 to 230")
    if data.get("sex") not in TEMPLATES:
        raise DatasetError(f"{path}: sex must be one of {sorted(TEMPLATES)}")
    if data.get("source") not in SOURCES:
        raise DatasetError(f"{path}: source must be one of {list(SOURCES)}")
    measures = data.get("measures")
    if not isinstance(measures, dict) or not measures:
        raise DatasetError(f"{path}: measures must be a non-empty object of name to cm")
    for name, value in measures.items():
        if name not in TEMPLATES[data["sex"]]:
            known = "a vault field" if name in ALL_NAMES else "unknown"
            raise DatasetError(f"{path}: {name} is {known} but not in the {data['sex']} template")
        if not isinstance(value, (int, float)) or isinstance(value, bool) or value <= 0:
            raise DatasetError(f"{path}: {name} must be a positive number in cm")
    return data


def load_subject(folder: Path) -> Subject:
    data = load_truth(folder / "truth.json")
    for view in ("front", "side"):
        if not (folder / f"{view}.jpg").is_file():
            raise DatasetError(f"{folder}: {view}.jpg is missing")
    return Subject(folder.name, folder, float(data["height_cm"]), data["sex"], data["source"], {k: float(v) for k, v in data["measures"].items()})


def load_dataset(root: Path) -> list[Subject]:
    """Every subject folder under `root`, in name order. An empty dataset is an error, never a clean run."""
    folders = sorted(p for p in Path(root).iterdir() if p.is_dir() and (p / "truth.json").exists())
    if not folders:
        raise DatasetError(f"{root}: no subject folders (each needs front.jpg, side.jpg and truth.json)")
    return [load_subject(f) for f in folders]
