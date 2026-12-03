#!/usr/bin/env bash
# Export the four review bodies and render each front, side and back plus a face close-up.
#   tools/review.sh OUT_DIR [SAMPLES]
# Needs two virtualenvs: PY_BODY3D (anny, torch, numpy, scipy, pillow, opencv) and PY_BPY (bpy, Python 3.13).
set -euo pipefail
OUT=${1:?output directory}
SAMPLES=${2:-160}
PY_BODY3D=${PY_BODY3D:-$HOME/work/venvs/apparule-body3d/bin/python}
PY_BPY=${PY_BPY:-$HOME/work/venvs/apparule-bpy/bin/python}
HDRI=${HDRI:-$HOME/work/apparule-ml/assets/hdri/studio_small_09_4k.hdr}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
mkdir -p "$OUT"
declare -A HEIGHT=([amara]=172 [chidi]=186 [mei]=158 [tom]=178)
for name in amara chidi mei tom; do
  (cd "$ROOT" && "$PY_BODY3D" -m body3d export --preset "$name" --height-cm "${HEIGHT[$name]}" --out "$OUT/$name.glb" >/dev/null)
  (cd "$ROOT" && "$PY_BODY3D" -m body3d export --preset "$name" --height-cm "${HEIGHT[$name]}" --out "$OUT/${name}_rings.glb" --rings >/dev/null)
  "$PY_BPY" "$HERE/render_blender.py" "$OUT/$name.glb" "$OUT/$name" --hdri "$HDRI" --views front,side,back --samples "$SAMPLES" --size 1000x1400
  "$PY_BPY" "$HERE/render_blender.py" "$OUT/${name}_rings.glb" "$OUT/${name}_rings" --hdri "$HDRI" --views front --samples "$SAMPLES" --size 1000x1400
  "$PY_BPY" "$HERE/render_blender.py" "$OUT/$name.glb" "$OUT/${name}_face" --hdri "$HDRI" --views front --samples "$SAMPLES" --size 1000x1000 --zoom 7 --focus-height 0.93
done
