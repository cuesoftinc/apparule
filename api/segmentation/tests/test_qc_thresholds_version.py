"""capture-qc.md §6: a threshold change bumps `thresholds_version`.

Every released version is pinned beside the fingerprint of the values it shipped
with. Editing a value without a new version fails here; a new version needs its
own line, which is the reviewer's cue that old sessions stay on the old one.
"""

import dataclasses
import hashlib
import json

from app.config import QC

RELEASED = {
    "qc-2026-12-05": "167da73fa3d6d9c3",
    "qc-2026-12-29": "895b61fac8dd4af9",
    "qc-2026-12-30": "60448a3e34bca3b1",
    "qc-2026-12-31": "76d48fdfec5f9ed3",
}


def _fingerprint() -> str:
    values = {f.name: getattr(QC, f.name) for f in dataclasses.fields(QC) if f.name != "version"}
    return hashlib.sha256(json.dumps(values, sort_keys=True).encode()).hexdigest()[:16]


def test_changed_thresholds_carry_a_new_version():
    assert QC.version in RELEASED, f"{QC.version} is new: add it to RELEASED with fingerprint {_fingerprint()}"
    assert RELEASED[QC.version] == _fingerprint(), f"QC thresholds changed under {QC.version}: bump QCThresholds.version and add the new version with fingerprint {_fingerprint()}"


def test_the_result_echoes_the_version_it_was_scored_under():
    from pathlib import Path

    pipeline = Path(__file__).resolve().parent.parent / "pipeline.py"
    assert '"thresholds_version": self._qc.version' in pipeline.read_text()
