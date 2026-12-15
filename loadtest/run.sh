#!/usr/bin/env bash
# The staging load test end to end (make loadtest): test accounts, k6, samples, teardown, rescan. Procedure: docs/deploy-runbook.md §10.4.
#   LOADTEST_SQL=<command reading SQL on stdin and running it on the staging database> \
#   [VUS=10] [DURATION=3m] [JOURNEYS=feed,capture,pay] doppler run -p apparule -c stg -- loadtest/run.sh
# Staging only: Doppler apparule/stg supplies the hosts, JWT_SECRET and the review settings. The accounts are deleted and rescanned on every exit.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${LOADTEST_SQL:?set LOADTEST_SQL to a command that reads SQL on stdin and runs it on the staging database}"
: "${JWT_SECRET:?run under doppler run -p apparule -c stg}"
export LOADTEST_SQL
VUS=${VUS:-10}; DURATION=${DURATION:-3m}; JOURNEYS=${JOURNEYS:-feed,capture,pay}
API=${LOADTEST_API:-${API_URL:?API_URL is not set}}; UPLOADS=${LOADTEST_UPLOADS:-${UPLOADS_URL:?UPLOADS_URL is not set}}
UPLOADS=${UPLOADS%/api/v1/uploads}
out=${LOADTEST_OUT:-loadtest/results/$(date -u +%Y%m%dT%H%M%SZ)}
mkdir -p "$out"; chmod 700 "$out"
cleanup() { kill "${sampler:-0}" 2>/dev/null || true; rm -f "$out/tokens.json" "$out/designer.json"; node loadtest/accounts.mjs down | tee "$out/teardown.txt"; }
trap cleanup EXIT

# /pay calls the payment provider. It runs only against a provider in test mode, read from the key's prefix without printing the key.
pay=0
case "${PAYSTACK_SECRET_KEY:-}" in sk_test_*) pay=1 ;; esac
[ "$pay" = 1 ] || echo "loadtest: PAYSTACK_SECRET_KEY on staging is not a Paystack test key: the pay leg stops at the quote and never calls /pay"

node loadtest/accounts.mjs up "$VUS" "$out"
sample() { while :; do echo "$(date -u +%H:%M:%S) $(printf "SELECT count(*), count(*) FILTER (WHERE state = 'active') FROM pg_stat_activity WHERE datname = current_database();" | $LOADTEST_SQL | tr -d ' ' | sed -n 2p)"; sleep 10; done; }
sample > "$out/db-connections.txt" 2>/dev/null & sampler=$!
start=$(date -u +%Y-%m-%dT%H:%M:%SZ)
k6 run --summary-export "$out/summary.json" \
  -e API="$API" -e UPLOADS="$UPLOADS" -e TOKENS_FILE="$out/tokens.json" -e DESIGNER_TOKEN="$(jq -r .token "$out/designer.json")" -e POST_ID="$(jq -r .post_id "$out/designer.json")" \
  -e VUS="$VUS" -e DURATION="$DURATION" -e JOURNEYS="$JOURNEYS" -e PAY_CHECKOUT="$pay" loadtest/capture-feed-pay.js | tee "$out/k6.txt" || true
end=$(date -u +%Y-%m-%dT%H:%M:%SZ)
sleep 70
{ echo "window $start $end"; loadtest/instances.sh "$start" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"; } | tee "$out/instances.txt"
echo "results in $out"
