#!/usr/bin/env bash
# Runs observability-check-node on a Cloud Run Node service and drops its App Hosting rules (the apphosting.yaml lines):
# the service is built from a Dockerfile, so no apphosting.yaml exists and none is added.
# Usage: check-observability-node.sh [service dir]. Env OBSERVABILITY_CHECK_NODE names the bin (default node_modules/.bin).
# Exit 0 clean, 3 a remaining rule fails, 1 the bin could not run.
set -uo pipefail
dir="${1:-.}"
bin="${OBSERVABILITY_CHECK_NODE:-$dir/node_modules/.bin/observability-check-node}"
[ -x "$bin" ] || { echo "check-observability-node: $bin is not installed" >&2; exit 1; }

out=$("$bin" "$dir" 2>&1 >/dev/null)
code=$?
[ "$code" -le 1 ] || { echo "check-observability-node: the check exited $code" >&2; exit 1; }

kept=0
dropped=0
while IFS= read -r line; do
  [ -n "$line" ] || continue
  case "$line" in
    apphosting.yaml:*) dropped=$((dropped + 1)) ;;
    *) kept=$((kept + 1)); echo "$line" >&2 ;;
  esac
done <<<"$out"

# Exit 1 from the bin with nothing printed would be a broken run, not a pass.
if [ "$code" -eq 1 ] && [ "$kept" -eq 0 ] && [ "$dropped" -eq 0 ]; then
  echo "check-observability-node: the check failed without naming a rule" >&2
  exit 1
fi
echo "check-observability-node: $kept failing, $dropped App Hosting rules skipped"
[ "$kept" -eq 0 ] || exit 3
