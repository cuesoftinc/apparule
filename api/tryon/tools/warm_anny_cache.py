"""Build the Anny model cache (ANNY_CACHE_DIR) for the worker's body models once, at image build time, and keep only the files a run reads.

The models are the fit's own (gc_body) and the 3D body's (body3d: the body and the full mesh the eyes, brows and lashes are fitted on). Without the
cache every job execution rebuilds the model data from the source files, about 85 s a model.
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import body3d.body  # noqa: E402
from anny import Anny  # noqa: E402
from anny.paths import get_anny_cache_path  # noqa: E402

from tryon import gc_body  # noqa: E402
from tryon.anny_body import NEUTRAL_MODEL  # noqa: E402

KEEP = "build_compact_model_data_"


def cached() -> set[str]:
    return {p.name for p in get_anny_cache_path().rglob("*.safetensors")}


def main() -> None:
    gc_body._model()
    body3d.body._models()
    for p in get_anny_cache_path().rglob("*.safetensors"):
        if not p.name.startswith(KEEP):
            p.unlink()
    kept = cached()
    Anny(**NEUTRAL_MODEL)
    body3d.body._models()
    if not kept or cached() != kept:
        raise SystemExit(f"the pruned Anny cache is not enough for a run: kept {sorted(kept)}, after {sorted(cached())}")
    print(f"warm_anny_cache: {len(kept)} files kept")


if __name__ == "__main__":
    main()
