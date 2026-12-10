#!/usr/bin/env bash
# Breaks each rule of scripts/check-observability.sh on a scratch copy and requires the check to exit 3 for it,
# after requiring the untouched copy to pass. Exit 3 when a case fails, 1 when the harness cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

paths=(service.datadog.yaml web/package.json api/common/go.mod api/common/cmd/server/main.go api/common/cmd/liveprovider/main.go
  api/common/contract/observability/check-python-telemetry-parity.sh)
for s in common uploads realtime commerce media moderation segmentation tryon; do paths+=("api/$s/Dockerfile"); done
for s in commerce media moderation segmentation; do paths+=("api/$s/requirements.txt"); done
paths+=(api/tryon/requirements-worker.txt)
for s in uploads realtime; do paths+=("api/$s/package.json"); done

fresh() {
  rm -rf "$work/tree"
  for p in "${paths[@]}"; do
    [ -f "$root/$p" ] || { echo "harness: $p is missing" >&2; exit 1; }
    mkdir -p "$work/tree/$(dirname "$p")"
    cp -p "$root/$p" "$work/tree/$p"
  done
}

failed=0
cases=0
run() {
  "$root/scripts/check-observability.sh" "$work/tree" >"$work/out" 2>&1
  echo $?
}

fresh
cases=$((cases + 1))
code=$(run)
[ "$code" = 0 ] || { echo "FAIL baseline: check exited $code, want 0"; sed 's/^/  /' "$work/out"; failed=$((failed + 1)); }

expect_break() {
  local name=$1 file=$2 pattern=$3 replacement=$4
  fresh
  cases=$((cases + 1))
  sed -i.orig "s|$pattern|$replacement|" "$work/tree/$file" || { echo "harness: sed failed for $name" >&2; exit 1; }
  if cmp -s "$work/tree/$file" "$work/tree/$file.orig"; then echo "harness: $name changed nothing" >&2; exit 1; fi
  rm -f "$work/tree/$file.orig"
  code=$(run)
  if [ "$code" != 3 ]; then
    echo "FAIL $name: check exited $code, want 3"
    failed=$((failed + 1))
  fi
}

expect_break "entrypoint removed" api/uploads/Dockerfile '^ENTRYPOINT \["/app/datadog-init"\]' '#ENTRYPOINT'
expect_break "serverless-init not copied" api/common/Dockerfile '^COPY --from=gcr.io/datadoghq/serverless-init:1' '#COPY --from=gcr.io/datadoghq/serverless-init:1'
expect_break "ddtrace unpinned" api/commerce/requirements.txt '^ddtrace==[0-9.]*$' 'ddtrace>=4'
expect_break "ddtrace-run dropped" api/media/Dockerfile '^CMD \["ddtrace-run", ' 'CMD ['
expect_break "node library caret" api/realtime/package.json '"@cuesoftinc/observability-node": "' '"@cuesoftinc/observability-node": "^'
expect_break "node check script gone" api/uploads/package.json '"check:observability"' '"check-observability"'
expect_break "node check left out of lint" api/realtime/package.json ' && npm run check:observability"' '"'
expect_break "web library caret" web/package.json '"@cuesoftinc/observability-react": "' '"@cuesoftinc/observability-react": "^'
expect_break "server obs.Init gone" api/common/cmd/server/main.go 'obs\.Init(' 'obsInit('
expect_break "liveprovider tracer setup gone" api/common/cmd/liveprovider/main.go 'logging\.Setup(' 'logging.Start('
expect_break "module requirement gone" api/common/go.mod 'github.com/cuesoftinc/observability/go v' 'github.com/cuesoftinc/other v'
expect_break "catalog entry renamed" service.datadog.yaml '^  name: apparule-api-tryon$' '  name: apparule-api-tryon-x'

echo "test-check-observability: $cases cases, $failed failing"
[ "$cases" -gt 1 ] || { echo "test-check-observability: ran no mutation case" >&2; exit 1; }
[ "$failed" -eq 0 ] || exit 3
