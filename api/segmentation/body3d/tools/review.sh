#!/usr/bin/env bash
# Export the four review bodies (with a Cycles-baked occlusion map) and render each front, side and back plus face close-ups.
#   tools/review.sh OUT_DIR [SAMPLES]   (VIEWS=front,side,... renders fewer views)
# Needs two virtualenvs: PY_BODY3D (anny, torch, numpy, scipy, pillow, opencv) and PY_BPY (bpy, Python 3.13).
set -euo pipefail
OUT=${1:?output directory}
SAMPLES=${2:-192}
VIEWS=${VIEWS:-front,side,back,face,face_eyes,face_three_quarter,face_side}
PY_BODY3D=${PY_BODY3D:-$HOME/work/venvs/apparule-body3d/bin/python}
PY_BPY=${PY_BPY:-$HOME/work/venvs/apparule-bpy/bin/python}
HDRI=${HDRI:-$HOME/work/apparule-ml/assets/hdri/studio_small_09_4k.hdr}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
mkdir -p "$OUT"
for entry in amara:172 chidi:186 mei:158 tom:178; do
  name=${entry%%:*}
  height=${entry##*:}
  (cd "$ROOT" && "$PY_BODY3D" -m body3d export --preset "$name" --height-cm "$height" --out "$OUT/$name.glb" --hair-npz "$OUT/${name}_hair.npz" >/dev/null)
  "$PY_BPY" "$HERE/bake_ao.py" "$OUT/$name.glb" "$OUT/${name}_ao.png"
  (cd "$ROOT" && "$PY_BODY3D" -m body3d export --preset "$name" --height-cm "$height" --ao "$OUT/${name}_ao.png" --out "$OUT/$name.glb" --hair-npz "$OUT/${name}_hair.npz" >/dev/null)
  "$PY_BPY" "$HERE/render_blender.py" "$OUT/$name.glb" "$OUT/$name" --hdri "$HDRI" --hair "$OUT/${name}_hair.npz" \
    --views "$VIEWS" --samples "$SAMPLES" --size 1000x1400 --face-size 1000x1000 --hdri-strength 0.35
done
