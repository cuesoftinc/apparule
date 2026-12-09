#!/bin/bash
# usage: seed_garments.sh <workdir> ; box meshes and Warp drapes for seed/designs/*.json (pattern + box on this machine, drape on the GPU host)
# env: GARMENTCODE_DIR, TRYON_G3D_ROOT (=<workdir>), DRAPE_HOST (ssh name), PY (python with GarmentCode and torch), RES (box cm, 1.0)
set -euo pipefail
W=${1:?workdir}; PY=${PY:-python}; RES=${RES:-1.0}; HOST=${DRAPE_HOST:?DRAPE_HOST}
export TRYON_G3D_ROOT=$W DYLD_FALLBACK_LIBRARY_PATH=${DYLD_FALLBACK_LIBRARY_PATH:-/opt/homebrew/lib}
D=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$W"/{box,logs,sim}
for f in "$D"/seed/designs/*.json; do
  id=$(basename "$f" .json); w=$($PY -c "import json;print(json.load(open('$f'))['wearer'])"); b=f_avg; [ "$w" = male ] && b=m_avg
  timeout 900 $PY "$D/tools/garment_box.py" "${id}__$b" "$b" "$f" --res "$RES" > "$W/logs/gen_${id}.log" 2>&1 || { echo "$id: box failed"; continue; }
  echo "$id: box ok ($b)"
done
rsync -a "$W/box/" "$HOST:$(basename "$W")/box/"
echo "now on $HOST: STEPS=1000 runq over the boxes, then fetch sim/*.npz and run tools/seed_finish.py"
