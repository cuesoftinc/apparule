"""The benchmark harness: subject folders, error statistics and a run through the real estimator on the committed synthetic fixtures."""

import json
import shutil
from pathlib import Path

import pytest

from benchmark import run as harness
from benchmark import scoring
from benchmark.dataset import DatasetError, load_dataset, load_truth
from benchmark.fields import ALL_NAMES, MEN, WOMEN, kind, target_cm

FIXTURES = Path(__file__).parent / "fixtures" / "benchmark"


def write_subject(root: Path, name: str = "s1", **truth) -> Path:
    folder = root / name
    folder.mkdir(parents=True)
    (folder / "front.jpg").write_bytes(b"x")
    (folder / "side.jpg").write_bytes(b"x")
    data = {"height_cm": 170.0, "sex": "women", "source": "tape", "measures": {"bust": 90.0, "waist": 70.0}} | truth
    (folder / "truth.json").write_text(json.dumps(data), encoding="utf-8")
    return folder


def test_the_templates_are_the_vault_lists():
    assert (len(WOMEN), len(MEN), len(ALL_NAMES)) == (17, 14, 24)
    assert set(WOMEN) & set(MEN) == {"shoulder", "waist", "thigh", "knee", "waist_to_knee", "trouser_length", "sleeve_length"}
    assert {n for n in ALL_NAMES if kind(n) == "circumference"} == {"bust", "chest", "under_bust", "waist", "hip", "neck", "thigh", "knee", "biceps", "sleeve_width"}
    assert (target_cm("waist"), target_cm("shoulder")) == (2.0, 1.5)


def test_a_subject_folder_loads(tmp_path):
    write_subject(tmp_path, "a")
    (s,) = load_dataset(tmp_path)
    assert (s.id, s.height_cm, s.sex, s.source, s.truth_cm) == ("a", 170.0, "women", "tape", {"bust": 90.0, "waist": 70.0})


@pytest.mark.parametrize(
    "bad, message",
    [
        ({"height_cm": 20}, "height_cm"),
        ({"height_cm": True}, "height_cm"),
        ({"sex": "other"}, "sex"),
        ({"source": "guess"}, "source"),
        ({"measures": {}}, "measures"),
        ({"measures": {"chest": 90.0}}, "chest is a vault field but not in the women template"),
        ({"measures": {"inseam": 80.0}}, "inseam is unknown"),
        ({"measures": {"bust": -1}}, "positive"),
    ],
)
def test_a_bad_truth_file_is_refused_with_the_reason(tmp_path, bad, message):
    folder = write_subject(tmp_path, **bad)
    with pytest.raises(DatasetError, match=message):
        load_truth(folder / "truth.json")


def test_a_missing_photo_or_an_empty_dataset_is_an_error_never_a_clean_run(tmp_path):
    with pytest.raises(DatasetError, match="no subject folders"):
        load_dataset(tmp_path)
    folder = write_subject(tmp_path)
    (folder / "side.jpg").unlink()
    with pytest.raises(DatasetError, match="side.jpg is missing"):
        load_dataset(tmp_path)


def test_error_statistics_by_hand():
    recs = [scoring.Record("a", "women", "waist", 70.0, 71.0), scoring.Record("b", "women", "waist", 80.0, 77.0), scoring.Record("c", "men", "waist", 90.0, None)]
    s = scoring.stat("waist", recs, 2.0)
    assert (s.n, s.missing) == (2, 1)
    assert s.mae_cm == pytest.approx(2.0) and s.bias_cm == pytest.approx(-1.0)
    assert s.rmse_cm == pytest.approx((5.0) ** 0.5) and s.max_abs_cm == pytest.approx(3.0)
    assert s.mae_in == pytest.approx(2.0 / 2.54) and s.bias_in == pytest.approx(-1.0 / 2.54)
    assert s.within_target
    assert scoring.stat("waist", [scoring.Record("c", "men", "waist", 90.0, None)], 2.0) is None


def test_pooled_rows_split_circumferences_from_lengths():
    recs = [scoring.Record("a", "women", "waist", 70.0, 74.0), scoring.Record("a", "women", "shoulder", 36.0, 35.0)]
    circ, length = scoring.pooled(recs)
    assert (circ.name, circ.mae_cm, circ.target_cm) == ("all circumferences", 4.0, 2.0)
    assert (length.name, length.bias_cm, length.target_cm) == ("all lengths", -1.0, 1.5)


def test_the_csv_and_table_carry_every_column():
    recs = [scoring.Record("a", "women", "waist", 70.0, 74.0, 0.9)]
    stats = scoring.per_measure(recs)
    header = scoring.stats_csv(stats).splitlines()[0].split(",")
    assert header[:6] == ["measure", "kind", "n", "missing", "mae_cm", "bias_cm"] and "mae_in" in header and "bias_in" in header
    assert scoring.records_csv(recs).splitlines()[1] == "a,women,waist,70.00,74.0,4.00,0.90"
    assert "| waist | circumference | 1 | 0 | 4.00 | +4.00 | 1.57 | +1.57 | 2.0 | no |" in scoring.stats_table(stats)


@pytest.fixture(scope="module")
def estimator_run():
    pipeline, analyzer = harness.build_pipeline()
    try:
        yield harness.run_subjects(pipeline, load_dataset(FIXTURES))
    finally:
        analyzer.close()


def test_the_committed_fixtures_run_through_the_real_estimator(estimator_run):
    run = estimator_run
    assert [s.id for s in run.subjects] == ["subject_001_women", "subject_002_men", "subject_003_women"]
    assert run.qc_failures == []
    assert len(run.records) == len(WOMEN) + len(MEN) + len(WOMEN)
    assert all(r.estimate_cm is not None and r.confidence is not None for r in run.records)
    assert {r.name for r in run.records if r.sex == "men"} == set(MEN)


def test_the_report_is_labelled_synthetic_and_lists_every_measure(estimator_run):
    md = harness.report(estimator_run, "mediapipe_2d_v2", "qc-test", "benchmark")
    assert md.startswith("# SYNTHETIC baseline")
    assert "QC failures: 0" in md
    for name in ALL_NAMES:
        assert f"| {name} |" in md


def test_main_writes_the_table_and_both_csvs(tmp_path, capsys):
    assert harness.main([str(FIXTURES), "--out", str(tmp_path), "--limit", "2"]) == 0
    assert "SYNTHETIC" in (tmp_path / "results.md").read_text(encoding="utf-8")
    rows = (tmp_path / "subjects.csv").read_text(encoding="utf-8").splitlines()
    assert len(rows) == 1 + len(WOMEN) + len(MEN)
    assert (tmp_path / "results.csv").read_text(encoding="utf-8").splitlines()[1].startswith("all circumferences")


def test_a_dataset_where_nothing_scores_exits_non_zero(tmp_path):
    for name in ("subject_001_women",):
        shutil.copytree(FIXTURES / name, tmp_path / name)
        (tmp_path / name / "front.jpg").write_bytes(b"not an image")
    assert harness.main([str(tmp_path)]) == 2
