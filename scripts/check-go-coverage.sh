#!/usr/bin/env bash
# Fails (exit 3) when the statement coverage of a Go coverage profile is under the floor in a file.
# Usage: check-go-coverage.sh <profile> <floor-file>; the floor file holds one number (percent), `#` lines are comments.
# Prints the total it read; a profile with no statement fails (exit 1).
set -uo pipefail
profile=${1:-}
floor_file=${2:-}
[ -f "$profile" ] && [ -f "$floor_file" ] || { echo "usage: $0 <coverage profile> <floor file>" >&2; exit 1; }
floor=$(grep -vE '^[[:space:]]*(#|$)' "$floor_file" | head -n 1 | tr -d '[:space:]')
[[ "$floor" =~ ^[0-9]+(\.[0-9]+)?$ ]] || { echo "$floor_file holds no number" >&2; exit 1; }
[ "$(grep -vc '^mode:' "$profile")" -gt 0 ] || { echo "no statement in $profile" >&2; exit 1; }
total=$(go tool cover -func="$profile" | awk '/^total:/ { gsub("%", "", $3); print $3 }')
[[ "$total" =~ ^[0-9]+(\.[0-9]+)?$ ]] || { echo "no statement in $profile" >&2; exit 1; }
echo "go coverage: $total% of statements (floor $floor%)"
if awk -v t="$total" -v f="$floor" 'BEGIN { exit !(t + 0 < f + 0) }'; then
  echo "go coverage: $total% is under the floor $floor% in $floor_file" >&2
  exit 3
fi
