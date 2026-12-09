"""Per-measure error statistics and the report tables."""

import csv
import io
from dataclasses import dataclass

import numpy as np

from benchmark.fields import ALL_NAMES, TARGET_CM, kind, target_cm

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
    median_abs_cm: float = 0.0  # the median absolute error: what a typical subject sees, with no outlier in it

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
    return Stat(
        name,
        int(errors.size),
        missing,
        float(np.abs(errors).mean()),
        float(errors.mean()),
        float(np.sqrt((errors**2).mean())),
        float(np.abs(errors).max()),
        target,
        float(np.median(np.abs(errors))),
    )


def per_measure(records: list[Record]) -> list[Stat]:
    out = []
    for name in ALL_NAMES:
        s = stat(name, [r for r in records if r.name == name], target_cm(name))
        if s:
            out.append(s)
    return out


@dataclass(frozen=True)
class Pooled:
    """A summary over measures that no broken row can dominate: medians, never means."""

    label: str
    measures: int  # measures scored
    median_mae_cm: float  # the median over measures of each measure's MAE
    median_bias_cm: float  # the median over measures of each measure's bias
    median_abs_cm: float  # the median absolute error over every scored subject and measure
    target_cm: float
    within: int  # measures whose MAE is within target

    @property
    def share_within(self) -> float:
        return self.within / self.measures


def pooled(records: list[Record]) -> list[Pooled]:
    """Circumferences and lengths: median per-measure MAE and bias, median absolute error and how many measures meet the target."""
    out = []
    for label, which in (("circumferences", "circumference"), ("lengths", "length")):
        mine = [r for r in records if kind(r.name) == which]
        stats = [s for s in per_measure(mine)]
        errors = np.array([abs(r.error_cm) for r in mine if r.error_cm is not None])
        if not stats:
            continue
        out.append(
            Pooled(
                label,
                len(stats),
                float(np.median([s.mae_cm for s in stats])),
                float(np.median([s.bias_cm for s in stats])),
                float(np.median(errors)),
                TARGET_CM[which],
                sum(s.within_target for s in stats),
            )
        )
    return out


TAIL_CM = 2.0  # the headline MAE hides subjects this far out, so the share beyond it is reported beside every headline
WORST = 5


@dataclass(frozen=True)
class Tail:
    """What a median or a mean hides: how often and how far the estimate is wrong, over every scored subject and measure."""

    label: str
    n: int  # subject-measure errors scored
    share_over: float  # share of those whose absolute error exceeds TAIL_CM
    p95_cm: float
    max_cm: float
    worst: tuple[tuple[str, str, float], ...]  # subject, measure, signed error: the largest absolute errors


def tails(records: list[Record], worst: int = WORST) -> list[Tail]:
    """The tail per kind (circumferences, lengths) and for all measures together."""
    out = []
    for label, which in (("circumferences", "circumference"), ("lengths", "length"), ("all measures", None)):
        scored = [r for r in records if r.error_cm is not None and (which is None or kind(r.name) == which)]
        if not scored:
            continue
        abs_err = np.array([abs(r.error_cm) for r in scored])
        order = sorted(scored, key=lambda r: -abs(r.error_cm))[:worst]
        out.append(
            Tail(
                label,
                len(scored),
                float((abs_err > TAIL_CM).mean()),
                float(np.percentile(abs_err, 95)),
                float(abs_err.max()),
                tuple((r.subject, r.name, float(r.error_cm)) for r in order),
            )
        )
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
    w.writerow(["measure", "kind", "n", "missing", "mae_cm", "median_abs_cm", "bias_cm", "rmse_cm", "max_abs_cm", "mae_in", "bias_in", "target_cm", "within_target"])
    for s in stats:
        w.writerow(
            [
                s.name,
                kind(s.name),
                s.n,
                s.missing,
                _f(s.mae_cm, 3),
                _f(s.median_abs_cm, 3),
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


def pooled_csv(by_mode: dict[str, list[Pooled]]) -> str:
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(["height", "summary", "measures", "median_measure_mae_cm", "median_bias_cm", "median_abs_cm", "target_cm", "within_target"])
    for mode, rows in by_mode.items():
        for p in rows:
            w.writerow([mode, p.label, p.measures, _f(p.median_mae_cm, 3), _f(p.median_bias_cm, 3), _f(p.median_abs_cm, 3), p.target_cm, p.within])
    return buf.getvalue()


def tail_csv(by_mode: dict[str, list[Tail]]) -> str:
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(["height", "summary", "errors", f"share_above_{TAIL_CM:g}_cm", "p95_abs_cm", "max_abs_cm", "worst"])
    for mode, rows in by_mode.items():
        for t in rows:
            w.writerow([mode, t.label, t.n, _f(t.share_over, 4), _f(t.p95_cm, 3), _f(t.max_cm, 3), "; ".join(f"{a}/{b}/{_f(c, 1)}" for a, b, c in t.worst)])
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
        "| Measure | Kind | n | Missing | MAE (cm) | Median abs error (cm) | Bias (cm) | MAE (in) | Bias (in) | Target (cm) | Within target |",
        "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |",
    ]
    for s in stats:
        mark = "yes" if s.within_target else "no"
        cells = [s.name, kind(s.name), s.n, s.missing, _f(s.mae_cm), _f(s.median_abs_cm), _signed(s.bias_cm), _f(s.mae_in), _signed(s.bias_in), f"{s.target_cm:.1f}", mark]
        lines.append("| " + " | ".join(str(c) for c in cells) + " |")
    return "\n".join(lines)


def pooled_table(rows: list[Pooled]) -> str:
    lines = [
        "| Summary | Measures | Median measure MAE (cm) | Median bias (cm) | Median abs error (cm) | Target (cm) | Measures within target |",
        "| --- | ---: | ---: | ---: | ---: | ---: | --- |",
    ]
    for p in rows:
        cells = [p.label, p.measures, _f(p.median_mae_cm), _signed(p.median_bias_cm), _f(p.median_abs_cm), f"{p.target_cm:.1f}", f"{p.within} of {p.measures}"]
        lines.append("| " + " | ".join(str(c) for c in cells) + " |")
    return "\n".join(lines)


def tail_table(rows: list[Tail]) -> str:
    lines = [
        f"| Summary | Errors scored | Share above {TAIL_CM:.1f} cm | 95th percentile abs error (cm) | Max abs error (cm) | Worst cases (subject, measure, error cm) |",
        "| --- | ---: | ---: | ---: | ---: | --- |",
    ]
    for t in rows:
        worst = "; ".join(f"{sub} {name} {_signed(err, 1)}" for sub, name, err in t.worst)
        lines.append("| " + " | ".join(str(c) for c in (t.label, t.n, f"{t.share_over:.1%}", _f(t.p95_cm), _f(t.max_cm), worst)) + " |")
    return "\n".join(lines)


def compare_table(first: list[Stat], second: list[Stat], first_label: str, second_label: str) -> str:
    """Two runs of the same measures side by side: MAE, median abs error and bias of each."""
    other = {s.name: s for s in second}
    lines = [
        "| Measure | Kind | n | "
        + " | ".join(f"{col} {label}" for label in (first_label, second_label) for col in ("MAE", "Median", "Bias"))
        + f" | Target | Within {first_label} | Within {second_label} |",
        "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- |",
    ]
    for a in first:
        b = other.get(a.name)
        if b is None:
            continue
        cells = [a.name, kind(a.name), a.n]
        cells += [_f(a.mae_cm), _f(a.median_abs_cm), _signed(a.bias_cm), _f(b.mae_cm), _f(b.median_abs_cm), _signed(b.bias_cm)]
        cells += [f"{a.target_cm:.1f}", "yes" if a.within_target else "no", "yes" if b.within_target else "no"]
        lines.append("| " + " | ".join(str(c) for c in cells) + " |")
    return "\n".join(lines)
