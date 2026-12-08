"""The image starts whatever HOME is: every cache it reads at start is pinned under /app (Cloud Run's first generation sets HOME=/home)."""

import re
from pathlib import Path

DOCKERFILE = (Path(__file__).resolve().parents[1] / "Dockerfile").read_text()


def _env() -> dict[str, str]:
    pairs: dict[str, str] = {}
    for line in DOCKERFILE.splitlines():
        if line.startswith("ENV "):
            pairs.update(dict(re.findall(r"(\w+)=(\S+)", line)))
    return pairs


def test_the_warp_matplotlib_and_anny_caches_are_pinned_under_app():
    env = _env()
    for name in ("WARP_CACHE_PATH", "MPLCONFIGDIR", "ANNY_CACHE_DIR"):
        assert env.get(name, "").startswith("/app/"), name


def test_the_caches_are_pinned_before_the_build_fills_them_and_nothing_reads_home():
    pinned = DOCKERFILE.index("WARP_CACHE_PATH=")
    assert pinned < DOCKERFILE.index("AnnyFit().warm()")
    assert pinned < DOCKERFILE.index("import matplotlib.font_manager")
    assert DOCKERFILE.index("USER appuser") < pinned  # appuser owns what the warm-up writes
    assert "/home/" not in DOCKERFILE and "~/" not in DOCKERFILE
