"""Every service image that installs mediapipe also installs the system libraries its native task library links (libEGL, libGLESv2).

mediapipe 1.x loads `mediapipe/tasks/c/libmediapipe.so` with ctypes, which needs libEGL.so.1 and libGLESv2.so.2 even for CPU inference; an image
without them raises OSError on the first segmenter, so the Measure portrait was never cut out of its backdrop in production.
"""

from __future__ import annotations

import re
from pathlib import Path

API = Path(__file__).resolve().parents[2]
NEEDED = ("libegl1", "libgles2")


def _services_with_mediapipe() -> list[Path]:
    out = []
    for dockerfile in sorted(API.glob("*/Dockerfile")):
        requirements = dockerfile.parent.glob("requirements*.txt")
        if any(re.search(r"^\s*mediapipe\b", r.read_text(encoding="utf-8"), re.M) for r in requirements):
            out.append(dockerfile)
    return out


def test_every_image_with_mediapipe_installs_egl_and_gles():
    images = _services_with_mediapipe()
    assert {d.parent.name for d in images} >= {"tryon", "segmentation"}
    for dockerfile in images:
        text = dockerfile.read_text(encoding="utf-8").replace("\\\n", " ")
        installs = " ".join(line for line in text.splitlines() if re.search(r"apt-get\b.*\binstall\b", line))
        missing = [lib for lib in NEEDED if not re.search(rf"\b{re.escape(lib)}\b", installs)]
        assert not missing, f"{dockerfile.relative_to(API.parent)} installs mediapipe but not {missing}"
