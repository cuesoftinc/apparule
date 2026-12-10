#!/usr/bin/env bash
# Fails when an Apparule service is not wired to Datadog the shared way. Reads files; boots nothing.
# Rules: every api Dockerfile runs under datadog-init (serverless-init); every Python service pins ddtrace exactly
# and starts under ddtrace-run; the Node services and web pin the shared library exactly; the Go entry points call obs.Init;
# service.datadog.yaml catalogs every deployed service. Exit 0 clean, 3 a violation, 1 the script broke or read nothing.
set -uo pipefail
cd "${1:-$(dirname "$0")/..}" || exit 1

checked=0
bad=0
fail() {
  bad=$((bad + 1))
  echo "$1: $2" >&2
}
ok() { checked=$((checked + 1)); }

services=(common uploads realtime commerce media moderation segmentation tryon)
python_services=(commerce media moderation segmentation tryon)
node_services=(uploads realtime)

for s in "${services[@]}"; do
  file="api/$s/Dockerfile"
  [ -f "$file" ] || { fail "$file" "missing"; continue; }
  ok
  grep -Eq '^COPY --from=gcr\.io/datadoghq/serverless-init:1(-alpine)? /datadog-init /app/datadog-init' "$file" || fail "$file" "does not copy serverless-init to /app/datadog-init"
  ok
  grep -Eq '^ENTRYPOINT \["/app/datadog-init"\]' "$file" || fail "$file" "ENTRYPOINT is not /app/datadog-init, so logs and traces have no agent"
done

for s in "${python_services[@]}"; do
  req="api/$s/requirements.txt"
  [ "$s" = tryon ] && req="api/tryon/requirements-worker.txt"
  ok
  grep -Eq '^ddtrace==[0-9]+\.[0-9]+\.[0-9]+$' "$req" || fail "$req" "ddtrace is not pinned exactly"
  ok
  grep -Eq '^CMD \["ddtrace-run"' "api/$s/Dockerfile" || fail "api/$s/Dockerfile" "CMD does not start under ddtrace-run"
done

for s in "${node_services[@]}"; do
  pkg="api/$s/package.json"
  ok
  grep -Eq '"@cuesoftinc/observability-node": "[0-9]+\.[0-9]+\.[0-9]+"' "$pkg" || fail "$pkg" "@cuesoftinc/observability-node is not pinned exactly"
  ok
  grep -Eq '"dd-trace": "' "$pkg" || fail "$pkg" "dd-trace is not a dependency"
  ok
  grep -Eq '"check:observability": "bash ../../scripts/check-observability-node.sh \."' "$pkg" || fail "$pkg" "no check:observability script"
  ok
  grep -Eq '"lint": "[^"]*npm run check:observability' "$pkg" || fail "$pkg" "lint does not run check:observability"
done

ok
grep -Eq '"@cuesoftinc/observability-react": "[0-9]+\.[0-9]+\.[0-9]+"' web/package.json || fail web/package.json "@cuesoftinc/observability-react is not pinned exactly"
ok
grep -Eq '"check:observability": "observability-check nextjs"' web/package.json || fail web/package.json "no check:observability script"

ok
grep -q 'obs\.Init(' api/common/cmd/server/main.go || fail api/common/cmd/server/main.go "does not call obs.Init"
ok
grep -Eq 'logging\.Setup\(logging\.ServiceLiveProvider\)' api/common/cmd/liveprovider/main.go || fail api/common/cmd/liveprovider/main.go "does not start the tracer through logging.Setup"

ok
grep -Eq 'github.com/cuesoftinc/observability/go v[0-9]+\.[0-9]+\.[0-9]+' api/common/go.mod || fail api/common/go.mod "does not require the observability module"

ok
[ -x api/common/contract/observability/check-python-telemetry-parity.sh ] || fail api/common/contract/observability "no executable Python telemetry parity check"

catalog=service.datadog.yaml
for name in apparule-website apparule-api-common apparule-api-uploads apparule-api-moderation apparule-api-segmentation apparule-api-commerce apparule-api-media apparule-api-realtime apparule-api-tryon apparule-api-live-provider apparule-mobile; do
  ok
  awk -v n="  name: $name" '$0 == n { found = 1 } END { exit !found }' "$catalog" || fail "$catalog" "no entity named $name"
done

echo "check-observability: checked $checked rules, $bad failing"
[ "$checked" -gt 0 ] || { echo "check-observability: read zero rules" >&2; exit 1; }
[ "$bad" -eq 0 ] || exit 3
