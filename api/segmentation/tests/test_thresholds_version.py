import dataclasses
import hashlib
import json

from app.config import QC, QCThresholds

# capture-qc.md §5: every constant of the QC block is pinned here with the version that goes with it. Changing a constant fails this
# test until QCThresholds.version is bumped and the pin below is updated with it, so a retuned threshold never shares a version with the
# old one (a session's pipeline_meta.qc.thresholds_version stays interpretable).
PINNED_VERSION = "qc-2026-12-05"
PINNED_FINGERPRINT = "167da73fa3d6d9c3"


def _fingerprint(thresholds: QCThresholds) -> str:
    constants = {k: v for k, v in dataclasses.asdict(thresholds).items() if k != "version"}
    return hashlib.sha256(json.dumps(constants, sort_keys=True).encode()).hexdigest()[:16]


def test_a_changed_threshold_must_bump_the_thresholds_version():
    assert (QC.version, _fingerprint(QC)) == (PINNED_VERSION, PINNED_FINGERPRINT), (
        "a QC threshold changed: bump QCThresholds.version (and docs/capture-qc.md §5), then update PINNED_VERSION and PINNED_FINGERPRINT"
    )


def test_the_fingerprint_moves_with_any_constant():
    assert _fingerprint(dataclasses.replace(QC, min_luma=QC.min_luma + 1)) != _fingerprint(QC)
