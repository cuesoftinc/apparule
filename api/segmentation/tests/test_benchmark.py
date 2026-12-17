from pathlib import Path

import pytest

from app.config import QC
from benchmark import run as bench
from benchmark.dataset import load_dataset

# capture-qc.md §3 and the benchmark section: the harness scores the production estimator (CapturePipeline._measure) against known
# measurements, per method rev, at the exact stature and at a typed one, on the three small subjects kept in the repository.
FIXTURES = Path(__file__).parent / "fixtures" / "benchmark"


@pytest.fixture(scope="module")
def scored():
    subjects = load_dataset(FIXTURES)
    pipeline, analyzer = bench.build_pipeline(None)
    try:
        yield pipeline, subjects, [bench.run_subjects(pipeline, subjects, mode) for mode in ("exact", "typed")]
    finally:
        analyzer.close()


def test_the_height_correction_is_the_method_rev_the_pipeline_reports(scored):
    pipeline, _, _ = scored
    assert pipeline.method == "mediapipe_2d_v2"


def test_the_harness_scores_every_fixture_subject_against_its_taped_truth(scored):
    _, subjects, (exact, typed) = scored
    for run in (exact, typed):
        assert run.scored_subjects == len(subjects) and not run.qc_failures
        assert all(r.estimate_cm is not None and r.truth_cm > 0 for r in run.records)
        assert all(r.confidence is not None and 0 < r.confidence <= 1 for r in run.records)


def test_the_typed_height_run_moves_the_estimates_it_is_compared_with(scored):
    _, _, (exact, typed) = scored
    before = {(r.subject, r.name): r.estimate_cm for r in exact.records}
    after = {(r.subject, r.name): r.estimate_cm for r in typed.records}
    assert before.keys() == after.keys() and before != after


def test_the_report_names_the_method_and_the_thresholds_it_scored(scored):
    pipeline, subjects, runs = scored
    md = bench.report(runs, pipeline.method, QC.version, FIXTURES.name)
    assert f"`{pipeline.method}`, QC thresholds `{QC.version}`" in md and "exact against typed height" in md
