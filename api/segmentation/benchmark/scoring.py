"""Per-measure error statistics and the report tables."""

import csv
import io
from dataclasses import dataclass

import numpy as np

from benchmark.fields import ALL_NAMES, kind, target_cm

CM_PER_IN = 2.54


@dataclass(frozen=True)
class Record:
    subject: str
    sex: str
    name: str
    truth_cm: float
    estimate_cm: float | None  # None when the estimator returned nothing for the measure
    confidence: float | None = None

    @property
    def error_cm(self) -> float | None:
        return None if self.estimate_cm is None else self.estimate_cm - self.truth_cm


@dataclass(frozen=True)
class Stat:
    name: str
    n: int
    missing: int
    mae_cm: float
    bias_cm: float
    rmse_cm: float
    max_abs_cm: float
    target_cm: float

    @property
    def mae_in(self) -> float:
        return self.mae_cm / CM_PER_IN

    @property
    def bias_in(self) -> float:
        return self.bias_cm / CM_PER_IN

    @property
    def within_target(self) -> bool:
        return self.mae_cm <= self.target_cm


def stat(name: str, records: list[Record], target: float) -> Stat | None:
    """Error statistics over `records` (estimate minus truth); None when nothing was scored."""
    errors = np.array([r.error_cm for r in records if r.error_cm is not None], dtype=float)
    missing = sum(1 for r in records if r.error_cm is None)
    if errors.size == 0:
        return None
    return Stat(name, int(errors.size), missing, float(np.abs(errors).mean()), float(errors.mean()), float(np.sqrt((errors**2).mean())), float(np.abs(errors).max()), target)


def per_measure(records: list[Record]) -> list[Stat]:
    out = []
    for name in ALL_NAMES:
        s = stat(name, [r for r in records if r.name == name], target_cm(name))
        if s:
            out.append(s)
    return out


def pooled(records: list[Record]) -> list[Stat]:
    """Circumferences, lengths and everything, each averaged over every scored subject and measure."""
    out = []
    for label, pick, target in (
        ("all circumferences", lambda r: kind(r.name) == "circumference", 2.0),
        ("all lengths", lambda r: kind(r.name) == "length", 1.5),
    ):
        s = stat(label, [r for r in records if pick(r)], target)
        if s:
            out.append(s)
    return out


def by_sex(records: list[Record]) -> dict[str, list[Stat]]:
    return {sex: per_measure([r for r in records if r.sex == sex]) for sex in ("women", "men") if any(r.sex == sex for r in records)}


def _f(x: float, digits: int = 2) -> str:
    return f"{x:.{digits}f}"


def _signed(x: float, digits: int = 2) -> str:
    return f"{x:+.{digits}f}"


def stats_csv(stats: list[Stat]) -> str:
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(["measure", "kind", "n", "missing", "mae_cm", "bias_cm", "rmse_cm", "max_abs_cm", "mae_in", "bias_in", "target_cm", "within_target"])
    for s in stats:
        k = kind(s.name) if s.name in ALL_NAMES else s.name
        w.writerow(
            [
                s.name,
                k,
                s.n,
                s.missing,
                _f(s.mae_cm, 3),
                _f(s.bias_cm, 3),
                _f(s.rmse_cm, 3),
                _f(s.max_abs_cm, 3),
                _f(s.mae_in, 3),
                _f(s.bias_in, 3),
                s.target_cm,
                str(s.within_target).lower(),
            ]
        )
    return buf.getvalue()


def records_csv(records: list[Record]) -> str:
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(["subject", "sex", "measure", "truth_cm", "estimate_cm", "error_cm", "confidence"])
    for r in records:
        w.writerow(
            [
                r.subject,
                r.sex,
                r.name,
                _f(r.truth_cm),
                "" if r.estimate_cm is None else _f(r.estimate_cm, 1),
                "" if r.error_cm is None else _f(r.error_cm),
                "" if r.confidence is None else _f(r.confidence),
            ]
        )
    return buf.getvalue()


def stats_table(stats: list[Stat]) -> str:
    lines = [
        "| Measure | Kind | n | Missing | MAE (cm) | Bias (cm) | MAE (in) | Bias (in) | Target (cm) | Within target |",
        "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |",
    ]
    for s in stats:
        k = kind(s.name) if s.name in ALL_NAMES else "pooled"
        mark = "yes" if s.within_target else "no"
        lines.append(f"| {s.name} | {k} | {s.n} | {s.missing} | {_f(s.mae_cm)} | {_signed(s.bias_cm)} | {_f(s.mae_in)} | {_signed(s.bias_in)} | {s.target_cm:.1f} | {mark} |")
    return "\n".join(lines)
