"""dataset_validation: the measure map, the ANSUR loader's arithmetic, the prior baseline, the sampler and the report's block substitution."""

import csv

import numpy as np
import pytest

from benchmark.fields import ALL_NAMES, TEMPLATES
from dataset_validation import ansur, measure_map, prior
from dataset_validation.fit import stratified_sample
from dataset_validation.report import substitute


def test_every_template_measure_is_in_exactly_one_tier():
    assert set(measure_map.MAP) == set(ALL_NAMES)
    for sex, names in TEMPLATES.items():
        direct, proxy, none = measure_map.measures(sex, "direct"), measure_map.measures(sex, "proxy"), measure_map.unmatched(sex)
        assert len(direct) + len(proxy) + len(none) == len(names)
        assert set(direct) | set(proxy) | set(none) == set(names)


def test_unmatched_measures_have_no_columns_and_matched_ones_have_some():
    for name, m in measure_map.MAP.items():
        assert bool(m.columns) == (m.tier != measure_map.UNMATCHED), name


def fake_ansur(folder, rows=40):
    cols = list(measure_map.ansur_columns()) + ["stature", "weightkg", "Age", "DODRace", "Gender"]
    for sex, name in ansur.FILES.items():
        rng = np.random.default_rng(1 if sex == "men" else 2)
        with (folder / name).open("w", encoding="latin-1", newline="") as f:
            w = csv.writer(f)
            w.writerow(cols)
            for _ in range(rows):
                row = {c: 1000 + int(rng.integers(0, 50)) for c in cols}
                row["stature"], row["weightkg"], row["Age"], row["DODRace"], row["Gender"] = 1700, 700, 30, 2, sex
                row["cervicaleheight"], row["chestheight"] = 1450, 1250
                w.writerow([row[c] for c in cols])


def test_ansur_loader_derives_lengths_from_heights_in_centimetres(tmp_path):
    fake_ansur(tmp_path)
    t = ansur.load(tmp_path)
    assert t["women"].n == t["men"].n == 40
    assert np.allclose(t["men"].cm["shoulder_to_bust_point"], 20.0)  # (1450 - 1250) mm
    assert np.allclose(t["men"].height_cm, 170.0) and np.allclose(t["men"].weight_kg, 70.0)


def test_ansur_loader_refuses_a_missing_file_and_a_wrong_unit(tmp_path):
    with pytest.raises(ansur.DatasetError):
        ansur.load(tmp_path)
    fake_ansur(tmp_path)
    for name in ansur.FILES.values():
        text = (tmp_path / name).read_text(encoding="latin-1").replace(",1700,", ",170,")
        (tmp_path / name).write_text(text, encoding="latin-1")
    with pytest.raises(ansur.DatasetError):
        ansur.load(tmp_path)


def test_prior_recovers_a_known_linear_relation_on_held_out_rows():
    rng = np.random.default_rng(0)
    h = rng.normal(170, 8, 600)
    w = rng.normal(70, 10, 600)
    y = 0.5 * h + 0.8 * w - 20
    err = prior.cross_validate("height_weight", h, w, y) - y
    assert np.abs(err).max() < 1e-6
    assert np.abs(prior.cross_validate("sex_mean", h, w, y) - y).mean() > 3.0


def test_prior_is_scored_on_rows_it_did_not_fit():
    rng = np.random.default_rng(5)
    h, w = rng.normal(170, 8, 30), rng.normal(70, 10, 30)
    y = 0.5 * h + 0.8 * w + rng.normal(0, 5, 30)
    x = prior.design("height_weight_quadratic", h, w)
    fitted, *_ = np.linalg.lstsq(x, y, rcond=None)
    in_sample = np.abs(x @ fitted - y).mean()
    held_out = np.abs(prior.cross_validate("height_weight_quadratic", h, w, y) - y).mean()
    assert held_out > 1.15 * in_sample


def test_stratified_sample_weights_sum_to_one_and_over_sample_the_tails():
    rng = np.random.default_rng(3)
    n = 3000
    h = rng.normal(170, 8, n)
    w = rng.normal(70, 12, n)
    t = ansur.Table("men", n, h, w, np.full(n, 30.0), np.full(n, 1.0), {"waist": rng.normal(90, 8, n)})
    rows, weights = stratified_sample(t, 10, 1, ("waist",))
    assert len(rows) == len(set(rows)) and 150 <= len(rows) <= 180  # a thin stratum gives all it has
    assert weights.sum() == pytest.approx(1.0)
    bmi = t.bmi[rows]
    assert (bmi > np.percentile(t.bmi, 95)).mean() > 0.10  # the top 5% of the population holds about 17% of the sample


def test_report_substitution_fails_closed():
    doc = "text\n<!-- table:a -->\nold\n<!-- /table:a -->\n"
    assert "new" in substitute(doc, {"a": "new"})
    with pytest.raises(ValueError):  # a block with no table
        substitute(doc.replace("table:a", "table:z") + "<!-- table:a -->\n<!-- /table:a -->\n", {"a": "x"})
    with pytest.raises(ValueError):  # a table no block asks for
        substitute(doc, {"a": "x", "extra": "y"})
    with pytest.raises(ValueError):
        substitute("no blocks", {"a": "x"})
