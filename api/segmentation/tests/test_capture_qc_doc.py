"""docs/capture-qc.md states the QC constants the code runs with and none of the claims the measurements showed untrue."""

from pathlib import Path

from app.config import QC

DOC = Path(__file__).resolve().parents[3] / "docs" / "capture-qc.md"


def doc() -> str:
    assert DOC.is_file(), DOC
    return DOC.read_text(encoding="utf-8")


def test_the_person_found_row_and_the_version_match_the_config():
    text = doc()
    for phrase in (
        f"silhouette of ≥ {QC.min_person_area_fraction:.1%} of the frame",
        f"within {QC.person_edge_tolerance:.0%} of the longer side",
        f"nose ≥ {QC.min_figure_height_fraction:.0%} of the frame height from the farther ankle (pixel distance, any direction; "
        f"≥ {QC.min_body_height_fraction:.0%} when the figure is tilted past {QC.max_tilt_degrees:.0f}°)",
        f"The thresholds version is `{QC.version}`",
    ):
        assert phrase in text, phrase


def test_the_doc_makes_no_untested_refusal_claim_and_no_stale_non_body_bullet():
    text = doc()
    assert "would refuse it" not in text  # no sweep photo reached the estimator, so nothing showed it would
    assert "the existing checks (`no_body`" not in text  # blur is not judged without a person since D26
