#!/usr/bin/env bash
# Runs scripts/check-observability-node.sh against a stub check bin. Exit 3 when a case fails, 1 when the harness cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
wrapper="$root/scripts/check-observability-node.sh"
[ -x "$wrapper" ] || { echo "missing $wrapper" >&2; exit 1; }

cases=0
failed=0
stub() { printf '#!/usr/bin/env bash\n%s\n' "$1" >"$work/bin"; chmod +x "$work/bin"; }
expect() {
  local name=$1 want=$2
  cases=$((cases + 1))
  OBSERVABILITY_CHECK_NODE="$work/bin" "$wrapper" "$work" >/dev/null 2>&1
  local got=$?
  [ "$got" = "$want" ] || { echo "FAIL $name: exit $got, want $want"; failed=$((failed + 1)); }
}

stub 'exit 0'; expect "clean run passes" 0
stub 'echo "apphosting.yaml: missing" >&2; exit 1'; expect "only the App Hosting rule passes" 0
stub 'echo "apphosting.yaml: missing" >&2; echo "src: no route registers /version; the probes and the version stamp read it" >&2; exit 1'; expect "another rule fails" 3
stub 'echo "package.json: dd-trace is not in dependencies" >&2; exit 1'; expect "a package rule fails" 3
stub 'exit 1'; expect "a failure naming no rule is a broken run" 1
stub 'exit 2'; expect "an unknown exit code is a broken run" 1
cases=$((cases + 1))
OBSERVABILITY_CHECK_NODE="$work/missing" "$wrapper" "$work" >/dev/null 2>&1
[ $? = 1 ] || { echo "FAIL missing bin"; failed=$((failed + 1)); }

echo "test-check-observability-node: $cases cases, $failed failing"
[ "$failed" -eq 0 ] || exit 3
