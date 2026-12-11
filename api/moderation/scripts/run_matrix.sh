#!/bin/bash
# Runs measure_gate_time.py for every clip, RUNS times each, in a fresh container on the deploy's limits (Helm values: 2 CPU, 2 Gi,
# MODEL_THREADS=2). A take with a busy host is repeated (up to 2 more times). Clips are WORK/clips/NAME.mp4, results go to WORK/out.
#   WORK=~/work/gate-timing IMAGE=apparule-moderation-model CLIPS="N0_20s D1.9_20s" scripts/run_matrix.sh
# A name with + sends those clips in one request: CLIPS="D2_20s+N0_3s".
# `make gate-time-clips` writes the clips and `make measure-gate-time` calls this script (see the Makefile).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$PWD}
IMAGE=${IMAGE:?IMAGE is the moderation image built with the model}
CLIPS=${CLIPS:?CLIPS is a list of clip names, e.g. "N0_20s D1.9_20s"}
LABEL=${LABEL:-$IMAGE}
RUNS=${RUNS:-3}
PIN=${PIN:-1,5}
CPUS=${CPUS:-2}
THREADS=${THREADS:-2}
MEM=${MEM:-2g}
OUT=${OUT:-results.jsonl}
mkdir -p "$WORK/out" && chmod 777 "$WORK/out"

quiet() { # wait until the whole host has been under 8% busy over 3 s, at most 180 s
  for _ in $(seq 1 60); do
    read -r _ a1 b1 c1 d1 e1 f1 g1 h1 _ < /proc/stat; sleep 3; read -r _ a2 b2 c2 d2 e2 f2 g2 h2 _ < /proc/stat
    t=$(( a2+b2+c2+d2+e2+f2+g2+h2 - a1-b1-c1-d1-e1-f1-g1-h1 )); i=$(( d2+e2-d1-e1 ))
    [ "$t" -gt 0 ] && [ $(( 100*(t-i)/t )) -lt 8 ] && return 0
  done
}

for clip in $CLIPS; do
  files=""; for part in ${clip//+/ }; do files="$files --clip /clips/$part.mp4"; done
  logged="${clip//+/.mp4+}.mp4"
  for attempt in 1 2 3; do
    quiet
    echo "== $(date +%T) $LABEL $clip attempt $attempt load before: $(cut -d' ' -f1-3 /proc/loadavg)"
    docker run --rm --name "gt-${clip//+/_}-$$" --cpus="$CPUS" --cpuset-cpus="$PIN" --memory="$MEM" --memory-swap="$MEM" --network none \
      -e PORT=8084 -e CLASSIFIER=classifier.siglip:create -e TEST_MODE=false -e MODEL_THREADS="$THREADS" \
      -v "$HERE:/bench:ro" -v "$WORK/clips:/clips:ro" -v "$WORK/out:/out" \
      "$IMAGE" python /bench/measure_gate_time.py run $files --runs "$RUNS" --label "$LABEL" \
      --attempt "$attempt" --pinned "$PIN" --out "/out/$OUT" 2>&1 | grep -E "^(RESULT|warm-up)|Traceback|Error" | cut -c1-400
    bad=$(python3 - "$WORK/out/$OUT" "$LABEL" "$logged" "$attempt" <<'P'
import json, sys
path, label, clip, attempt = sys.argv[1:]
rows = [json.loads(l) for l in open(path) if l.strip()]
rows = [r for r in rows if r["label"] == label and r["clip"] == clip and r["attempt"] == int(attempt)]
print(0 if rows and all((r["other_busy_pct"] or 0) <= 25 and r["load1_after"] <= 12 for r in rows) else 1)
P
)
    [ "$bad" = 0 ] && break
    echo "-- host busy during $LABEL $clip attempt $attempt, repeating"
  done
done
echo "== matrix done $(date +%T)"
