"""The benchmark harness: subject folders, error statistics and a run through the real estimator on the committed synthetic fixtures."""

import json
import shutil
from pathlib import Path

import pytest

from benchmark import run as harness
from benchmark import scoring
from benchmark.dataset import DatasetError, load_dataset, load_truth
from benchmark.fields import ALL_NAMES, MEN, TARGET_CM, WOMEN, kind, target_cm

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
    assert (len(WOMEN), len(MEN), len(ALL_NAMES)) == (18, 14, 24)
    assert set(WOMEN) & set(MEN) == {"shoulder", "waist", "hip", "thigh", "knee", "waist_to_knee", "trouser_length", "sleeve_length"}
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


def test_pooled_rows_are_medians_that_one_broken_measure_cannot_move():
    recs = [scoring.Record("a", "women", "waist", 70.0, 71.0), scoring.Record("a", "women", "hip", 90.0, 91.0), scoring.Record("a", "women", "thigh", 55.0, 56.0)]
    recs += [scoring.Record("a", "women", "biceps", 30.0, 30.0 + 120.0)]  # a broken measure
    recs += [scoring.Record("a", "women", "shoulder", 36.0, 35.0), scoring.Record("a", "women", "shin", 40.0, 41.0), scoring.Record("a", "women", "half_length", 50.0, 60.0)]
    circ, length = scoring.pooled(recs)
    assert (circ.label, circ.measures, circ.median_mae_cm, circ.target_cm) == ("circumferences", 4, 1.0, 2.0)  # the 120 cm miss is one measure of four
    assert circ.within == 3 and circ.median_abs_cm == 1.0
    assert (length.label, length.measures, length.median_mae_cm, length.target_cm) == ("lengths", 3, 1.0, 1.5)
    assert length.within == 2


def test_the_tail_counts_errors_beyond_two_cm_and_names_the_worst_cases():
    recs = [scoring.Record("a", "women", "waist", 70.0, 71.0), scoring.Record("b", "women", "waist", 70.0, 72.5), scoring.Record("c", "women", "waist", 70.0, 66.0)]
    recs += [scoring.Record("a", "women", "shoulder", 36.0, 36.5), scoring.Record("d", "women", "shoulder", 36.0, None)]
    circ, length, both = scoring.tails(recs)
    assert (circ.n, circ.share_over, circ.max_cm) == (3, 2 / 3, 4.0)
    assert circ.worst[0] == ("c", "waist", -4.0) and circ.worst[1] == ("b", "waist", 2.5)
    assert (length.n, length.share_over) == (1, 0.0) and both.n == 4 and both.share_over == 0.5
    assert "| circumferences | 3 | 66.7% |" in scoring.tail_table([circ])
    assert scoring.tail_csv({"exact": [circ]}).splitlines()[1].startswith("exact,circumferences,3,0.6667")
    assert scoring.tails([scoring.Record("c", "men", "waist", 90.0, None)]) == []


def test_the_pooled_targets_are_the_field_targets():
    assert {p.target_cm for p in scoring.pooled([scoring.Record("a", "women", "waist", 70.0, 71.0), scoring.Record("a", "women", "shoulder", 36.0, 35.0)])} == set(
        TARGET_CM.values()
    )


def test_the_csv_and_table_carry_every_column():
    recs = [scoring.Record("a", "women", "waist", 70.0, 74.0, 0.9)]
    stats = scoring.per_measure(recs)
    header = scoring.stats_csv(stats).splitlines()[0].split(",")
    assert header[:7] == ["measure", "kind", "n", "missing", "mae_cm", "median_abs_cm", "bias_cm"] and "mae_in" in header and "bias_in" in header
    assert scoring.records_csv(recs).splitlines()[1] == "a,women,waist,70.00,74.0,4.00,0.90"
    assert "| waist | circumference | 1 | 0 | 4.00 | 4.00 | +4.00 | 1.57 | +1.57 | 2.0 | no |" in scoring.stats_table(stats)
    assert scoring.pooled_csv({"exact": scoring.pooled(recs)}).splitlines()[1].startswith("exact,circumferences,1,4.000")


def test_a_typed_height_is_close_to_the_stature_whole_in_cm_or_inches_and_the_same_every_run():
    typed = [harness.typed_height(f"subject_{i:03d}", 170.0) for i in range(200)]
    assert all(168.0 - 1.3 <= t <= 172.0 + 1.3 for t in typed)  # up to 2 cm of error, then rounding to a cm or an inch
    assert any(abs(t - round(t)) < 1e-9 for t in typed) and any(abs(t / 2.54 - round(t / 2.54)) < 1e-9 and abs(t - round(t)) > 0.01 for t in typed)
    assert len({round(t, 1) for t in typed}) > 5
    assert typed == [harness.typed_height(f"subject_{i:03d}", 170.0) for i in range(200)]


@pytest.fixture(scope="module")
def estimator_runs():
    pipeline, analyzer = harness.build_pipeline()
    try:
        subjects = load_dataset(FIXTURES)
        yield [harness.run_subjects(pipeline, subjects, mode) for mode in ("exact", "typed")]
    finally:
        analyzer.close()


def test_the_committed_fixtures_run_through_the_real_estimator(estimator_runs):
    exact, typed = estimator_runs
    assert [s.id for s in exact.subjects] == ["subject_001_women", "subject_002_men", "subject_003_women"]
    assert exact.qc_failures == [] and typed.qc_failures == []
    assert len(exact.records) == len(WOMEN) + len(MEN) + len(WOMEN)
    assert all(r.estimate_cm is not None and r.confidence is not None for r in exact.records)
    assert {r.name for r in exact.records if r.sex == "men"} == set(MEN)
    assert "hip" in {r.name for r in exact.records if r.sex == "women"}


def test_the_estimator_stays_inside_a_regression_bound_on_the_fixtures(estimator_runs):
    """Not a target: bounds with room above today's score on the synthetic fixtures (exact heights: circumferences median abs error 2.86 cm and
    3 of 10 within target, lengths 5.54 cm and 2 of 14), so a broken estimator or a harness that stopped scoring correctly fails CI. The
    mask-scaled estimator (R36: stature scale read off the mask, fitted girth models) cut the circumference error from 7.39 cm and raised
    the length error from 1.95 cm, because a length read between joint landmarks stops short of the sole once the scale is true."""
    exact, typed = estimator_runs
    for run, circumference_bound, length_bound in ((exact, 3.8, 7.0), (typed, 3.8, 7.5)):
        pooled = {p.label: p for p in scoring.pooled(run.records)}
        assert pooled["circumferences"].median_abs_cm <= circumference_bound, (run.mode, pooled["circumferences"])
        assert pooled["lengths"].median_abs_cm <= length_bound, (run.mode, pooled["lengths"])
    pooled = {p.label: p for p in scoring.pooled(exact.records)}
    assert pooled["circumferences"].within >= 2
    assert pooled["lengths"].within >= 2


def test_the_exact_run_is_given_the_stature_and_the_typed_run_a_typed_height(estimator_runs):
    exact, typed = estimator_runs
    assert all(exact.heights[s.id] == s.height_cm for s in exact.subjects)
    assert all(typed.heights[s.id] == harness.typed_height(s.id, s.height_cm) for s in typed.subjects)
    assert any(typed.heights[s.id] != s.height_cm for s in typed.subjects)


def test_the_report_is_labelled_synthetic_and_lists_every_measure_at_both_heights(estimator_runs):
    md = harness.report(estimator_runs, "mediapipe_2d_v2", "qc-test", "benchmark")
    assert md.startswith("# SYNTHETIC baseline")
    assert "Exact height: subjects scored 3 of 3 (coverage 100.0%); QC failures 0" in md and "Typed height: subjects scored 3 of 3" in md
    assert "## Per measure, exact against typed height" in md and "## Summary (medians" in md
    for name in ALL_NAMES:
        assert f"| {name} |" in md


def test_a_refused_subject_is_listed_with_the_estimators_reason_and_the_coverage_drops(tmp_path):
    write_subject(tmp_path, "a")
    write_subject(tmp_path, "b")
    subjects = load_dataset(tmp_path)

    class Refuses:
        method = "anny_fit_v1"
        last_refusal = "arms_out_of_range"

        def _measure(self, images, msg):
            return {"status": "failed_qc", "poses": {"front": "failed", "side": "failed"}, "qc": {"code": "not_measurable", "pose": "front"}}

    run = harness.run_subjects(Refuses(), subjects)
    assert run.qc_failures == [("a", "front", "not_measurable"), ("b", "front", "not_measurable")]
    assert run.refusals == {"a": "arms_out_of_range", "b": "arms_out_of_range"}
    md = harness.report([run], "anny_fit_v1", "qc-test", "benchmark")
    assert "subjects scored 0 of 2 (coverage 0.0%)" in md
    assert "Refused by the estimator: a (arms_out_of_range), b (arms_out_of_range)" in md


def test_main_writes_the_tables_and_every_csv(tmp_path, capsys):
    assert harness.main([str(FIXTURES), "--out", str(tmp_path), "--limit", "2"]) == 0
    assert "SYNTHETIC" in (tmp_path / "results.md").read_text(encoding="utf-8")
    for name in ("subjects.csv", "subjects_typed.csv"):
        assert len((tmp_path / name).read_text(encoding="utf-8").splitlines()) == 1 + len(WOMEN) + len(MEN)
    assert (tmp_path / "results.csv").read_text(encoding="utf-8").splitlines()[1].startswith("shoulder")
    assert (tmp_path / "results_typed.csv").exists()
    assert len((tmp_path / "pooled.csv").read_text(encoding="utf-8").splitlines()) == 1 + 2 * 2
    assert len((tmp_path / "tail.csv").read_text(encoding="utf-8").splitlines()) == 1 + 3 * 2
    assert "## Tail (what the medians hide)" in (tmp_path / "results.md").read_text(encoding="utf-8")


def test_a_dataset_where_nothing_scores_exits_non_zero(tmp_path):
    for name in ("subject_001_women",):
        shutil.copytree(FIXTURES / name, tmp_path / name)
        (tmp_path / name / "front.jpg").write_bytes(b"not an image")
    assert harness.main([str(tmp_path)]) == 2
