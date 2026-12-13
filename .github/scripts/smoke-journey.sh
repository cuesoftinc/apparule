#!/usr/bin/env bash
# Usage: smoke-journey.sh <api base url>
# The post-deploy journey on the staging API with a test session: one capture (start it, check it awaits its photos with an upload
# ticket, delete it) and one feed read. Exit 1 on the first failed step. The session is a bearer token for a seeded account, read from
# SMOKE_SESSION_TOKEN and sent through curl's config so it never sits in an argument.
set -euo pipefail
base=${1:-}
[[ "$base" =~ ^https?://[^/]+$ ]] || { echo "usage: smoke-journey.sh <api base url, no path>" >&2; exit 2; }
[ -n "${SMOKE_SESSION_TOKEN:-}" ] || { echo "::error::SMOKE_SESSION_TOKEN is empty" >&2; exit 1; }
[[ "$SMOKE_SESSION_TOKEN" =~ ^[A-Za-z0-9._~+/=-]+$ ]] || { echo "::error::SMOKE_SESSION_TOKEN carries characters a bearer token never has" >&2; exit 1; }
dir=$(mktemp -d)
session=""
cleanup() {
  if [ -n "$session" ]; then
    call DELETE "/api/v1/sessions/${session}" >/dev/null 2>&1 || echo "::warning::the smoke capture $session was not deleted"
  fi
  rm -rf "$dir"
}
trap cleanup EXIT
fail() { echo "::error::smoke journey: $*" >&2; exit 1; }

# call <method> <path> [json body]: prints the status code, leaves the body in $dir/body.
call() {
  local method=$1 path=$2 body=${3:-}
  local args=(--silent --show-error --max-time 30 --output "$dir/body" --write-out '%{http_code}' --request "$method" --config -)
  if [ "$method" = POST ]; then args+=(--header "Idempotency-Key: $(uuidgen | tr '[:upper:]' '[:lower:]')"); fi
  if [ -n "$body" ]; then args+=(--header 'Content-Type: application/json' --data "$body"); fi
  printf 'header = "Authorization: Bearer %s"\n' "$SMOKE_SESSION_TOKEN" | curl "${args[@]}" "${base}${path}"
}

status=$(call GET "/api/v1/feed?limit=5") || fail "the feed read did not complete"
[ "$status" = 200 ] || fail "GET /api/v1/feed answered $status, not 200"
jq -e '.items | type == "array"' "$dir/body" >/dev/null || fail "GET /api/v1/feed carries no items array"
echo "feed: 200, $(jq '.items | length' "$dir/body") items"

status=$(call POST "/api/v1/me/sessions" '{"method":"capture","input_height_cm":170}') || fail "the capture start did not complete"
[ "$status" = 201 ] || fail "POST /api/v1/me/sessions answered $status, not 201"
session=$(jq -r '.id // empty' "$dir/body")
[ -n "$session" ] || fail "the started capture carries no id"
[ "$(jq -r '.status // empty' "$dir/body")" = awaiting_upload ] || fail "the started capture is '$(jq -r '.status // empty' "$dir/body")', not awaiting_upload"
jq -e '.upload.ticket | type == "string" and length > 0' "$dir/body" >/dev/null || fail "the started capture carries no upload ticket"
echo "capture: 201, session awaiting_upload with an upload ticket"

status=$(call DELETE "/api/v1/sessions/${session}") || fail "deleting the capture did not complete"
[ "$status" = 204 ] || fail "DELETE /api/v1/sessions/{id} answered $status, not 204"
session=""
echo "capture: deleted"
echo "smoke journey passed on $base"
