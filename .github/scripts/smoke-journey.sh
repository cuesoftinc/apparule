#!/usr/bin/env bash
# Usage: smoke-journey.sh <api base url>
# The post-deploy journey on the staging API: it signs in itself as the store review account (docs/flows/auth.md "Store review sign-in":
# a code request for REVIEW_SIGNIN_EMAIL, then verify with the fixed REVIEW_SIGNIN_CODE), so no static session token is kept anywhere.
# Then one feed read and one capture (start it, check it awaits its photos with an upload ticket, delete it). Exit 1 on the first
# failed step. The email and code come from the environment (locally `doppler run -p apparule -c stg --`, in release.yml from the
# service's own settings); they and the session reach curl through its config or a mode-600 file, never an argument, and are never printed.
set -euo pipefail
base=${1:-}
[[ "$base" =~ ^https?://[^/]+$ ]] || { echo "usage: smoke-journey.sh <api base url, no path>" >&2; exit 2; }
[ -n "${REVIEW_SIGNIN_EMAIL:-}" ] && [ -n "${REVIEW_SIGNIN_CODE:-}" ] || { echo "::error::REVIEW_SIGNIN_EMAIL and REVIEW_SIGNIN_CODE must both be set" >&2; exit 1; }
dir=$(mktemp -d)
chmod 700 "$dir"
session=""
token=""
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
  printf 'header = "Authorization: Bearer %s"\n' "$token" | curl "${args[@]}" "${base}${path}"
}

# Sign in: the binding is 32 random bytes as 43 base64url characters; the review address's code request is answered 202 and sends nothing.
binding=$(openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n')
jq -nc --arg b "$binding" '{email: env.REVIEW_SIGNIN_EMAIL, binding: $b, proof: {platform: "web"}}' > "$dir/code.json"
jq -nc --arg b "$binding" '{email: env.REVIEW_SIGNIN_EMAIL, code: env.REVIEW_SIGNIN_CODE, binding: $b}' > "$dir/verify.json"
status=$(curl --silent --show-error --max-time 30 --output "$dir/body" --write-out '%{http_code}' --request POST \
  --header 'Content-Type: application/json' --data "@$dir/code.json" "$base/api/v1/auth/email/code") || fail "the review code request did not complete"
[ "$status" = 202 ] || fail "POST /api/v1/auth/email/code answered $status, not 202"
status=$(curl --silent --show-error --max-time 30 --output "$dir/body" --write-out '%{http_code}' --request POST \
  --header 'Content-Type: application/json' --data "@$dir/verify.json" "$base/api/v1/auth/email/verify") || fail "the review sign-in did not complete"
[ "$status" = 200 ] || fail "POST /api/v1/auth/email/verify answered $status, not 200"
token=$(jq -r '.access_token // empty' "$dir/body")
[[ "$token" =~ ^[A-Za-z0-9._~+/=-]+$ ]] || fail "the sign-in carries no usable access token"
echo "sign-in: review account, session obtained"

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
