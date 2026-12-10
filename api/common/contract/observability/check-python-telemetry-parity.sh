#!/usr/bin/env bash
# Fails when a Python service's telemetry module or its contract test differs from the canonical copy in this folder.
# Exit 0 clean, 3 a difference, 1 the script broke or compared nothing.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
api="$(cd "$here/../../.." && pwd)"
checked=0
bad=0
check() {
  local canonical=$1 copy=$2
  [ -f "$copy" ] || { echo "$copy: missing" >&2; bad=$((bad + 1)); checked=$((checked + 1)); return; }
  checked=$((checked + 1))
  cmp -s "$canonical" "$copy" || { echo "$copy: differs from ${canonical#"$api"/}" >&2; bad=$((bad + 1)); }
}
for svc in commerce media moderation segmentation; do
  check "$here/telemetry.py" "$api/$svc/telemetry/__init__.py"
  check "$here/test_telemetry.py" "$api/$svc/tests/test_telemetry.py"
done
check "$here/telemetry.py" "$api/tryon/worker/logs.py"
check "$here/test_telemetry.py" "$api/tryon/tests/test_telemetry.py"

echo "check-python-telemetry-parity: compared $checked files, $bad differ"
[ "$checked" -gt 0 ] || { echo "check-python-telemetry-parity: compared nothing" >&2; exit 1; }
[ "$bad" -eq 0 ] || exit 3
