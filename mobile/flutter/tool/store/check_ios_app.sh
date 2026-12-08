#!/usr/bin/env bash
# check_ios_app.sh <Runner.app>: fails when the app links XCTest or carries a dev-dependency plugin (patrol, integration_test).
set -euo pipefail
app=${1:?path to Runner.app}
bin="$app/Runner"
[ -f "$bin" ] || { echo "no app binary at $bin" >&2; exit 1; }
links=$(otool -L "$bin")
if grep -q XCTest <<<"$links"; then echo "the app links XCTest" >&2; exit 1; fi
embedded=""
if [ -d "$app/Frameworks" ]; then
  embedded=$(find "$app/Frameworks" -maxdepth 1 \( -iname '*XCTest*' -o -iname '*patrol*' -o -iname 'integration_test*' \))
fi
if [ -n "$embedded" ]; then echo "the app embeds a test framework: $embedded" >&2; exit 1; fi
found=$(strings -a "$bin" | grep -E '^(IntegrationTestPlugin|PatrolPlugin|FLTIntegrationTestRunner)$' | sort -u | tr '\n' ' ' || true)
if [ -n "$found" ]; then echo "the app carries dev plugins: $found" >&2; exit 1; fi
echo "the app carries no test plugin or XCTest link"
