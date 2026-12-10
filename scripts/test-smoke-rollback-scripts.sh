#!/usr/bin/env bash
# Runs .github/scripts/smoke-journey.sh, previous-cloud-run-images.sh and rollback-cloud-run.sh against stub curl and gcloud.
# Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
smoke="$root/.github/scripts/smoke-journey.sh"
previous="$root/.github/scripts/previous-cloud-run-images.sh"
rollback="$root/.github/scripts/rollback-cloud-run.sh"
for f in "$smoke" "$previous" "$rollback" "$root/.github/scripts/deploy-with-retry.sh"; do [ -x "$f" ] || { echo "missing $f" >&2; exit 1; }; done
command -v jq >/dev/null && command -v uuidgen >/dev/null || { echo "jq and uuidgen are required" >&2; exit 1; }
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
D1=sha256:$(printf 'a%.0s' {1..64})
D2=sha256:$(printf 'b%.0s' {1..64})
AR=us-central1-docker.pkg.dev/sandbox-e306a/cuesoft
mkdir -p "$work/bin"
# curl: answers "<METHOD> <path>" from $STATE/routes lines "<METHOD> <path> <status> <json body>"; the token must arrive through --config -.
cat >"$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
method="" out="" url=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --request) method=$2; shift ;;
    --output) out=$2; shift ;;
    --config) cfg=$(cat); echo "$cfg" >>"$STATE/auth.seen" ;;
    --silent|--show-error) ;;
    --max-time|--write-out|--header|--data) shift ;;
    http*) url=$1 ;;
  esac
  shift
done
path=${url#*://*/}; path="/$path"
echo "$method $path" >>"$STATE/curl.calls"
line=$(awk -v k="$method $path" 'index($0, k " ") == 1 { print; exit }' "$STATE/routes")
[ -n "$line" ] || { echo 404 ; echo '{}' >"$out"; exit 0; }
rest=${line#"$method $path "}
status=${rest%% *}
printf '%s\n' "${rest#* }" >"$out"
printf '%s' "$status"
STUB
# gcloud: services describe prints "<revision>" or fails per $STATE/ready.<service>; revisions describe prints $STATE/revision.<name>.json;
# services update records its arguments and fails for a service listed in $STATE/update.fails.
cat >"$work/bin/gcloud" <<'STUB'
#!/usr/bin/env bash
case "$1 $2 $3" in
  "run services describe")
    svc=$4
    [ -f "$STATE/ready.$svc" ] || { echo "ERROR: (gcloud.run.services.describe) Cannot find service [$svc]" >&2; exit 1; }
    cat "$STATE/ready.$svc" ;;
  "run revisions describe") cat "$STATE/revision.$4.json" ;;
  "run services update")
    echo "$*" >>"$STATE/update.calls"
    grep -qx "$4" "$STATE/update.fails" 2>/dev/null && { echo "update failed" >&2; exit 1; }
    exit 0 ;;
  *) exit 2 ;;
esac
STUB
cat >"$work/bin/sleep" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
chmod +x "$work/bin/"*

passed=0
failed=0
fresh() { STATE=$(mktemp -d "$work/case.XXXX"); export STATE; : >"$STATE/routes"; }
check() { # name, want exit, got exit, text the output must hold
  if [ "$2" = "$3" ] && grep -qF -- "$4" "$STATE/out"; then passed=$((passed + 1)); echo "ok   $1"
  else failed=$((failed + 1)); echo "FAIL $1 (exit $3, want $2): $(tr '\n' ' ' <"$STATE/out")"; fi
}
run() { env PATH="$work/bin:$PATH" "$@" >"$STATE/out" 2>&1; echo $?; }
calls() { [ -f "$STATE/$1" ] && wc -l <"$STATE/$1" | tr -d ' ' || echo 0; }
good_routes() {
  cat >"$STATE/routes" <<ROUTES
GET /api/v1/feed?limit=5 200 {"items":[{"id":"p1"}],"next_cursor":""}
POST /api/v1/me/sessions 201 {"id":"s1","status":"awaiting_upload","upload":{"ticket":"v1.x.y"}}
DELETE /api/v1/sessions/s1 204 {}
ROUTES
}
BASE=https://api.example.run.app

fresh; good_routes
s=$(run SMOKE_SESSION_TOKEN=tok.en-1 "$smoke" "$BASE"); check "smoke: a feed read and a capture pass" 0 "$s" "smoke journey passed"
[ "$(calls curl.calls)" -eq 3 ] || { failed=$((failed + 1)); echo "FAIL smoke: expected 3 requests, got $(calls curl.calls)"; }
grep -q 'Bearer tok.en-1' "$STATE/auth.seen" && echo "ok   smoke: the token went through curl's config" && passed=$((passed + 1)) || { failed=$((failed + 1)); echo "FAIL smoke: no bearer config"; }
grep -q '^DELETE /api/v1/sessions/s1' "$STATE/curl.calls" && echo "ok   smoke: the capture is deleted" && passed=$((passed + 1)) || { failed=$((failed + 1)); echo "FAIL smoke: the capture was not deleted"; }

fresh; good_routes; sed -i.bak 's|^GET /api/v1/feed?limit=5 200 .*|GET /api/v1/feed?limit=5 500 {}|' "$STATE/routes"
s=$(run SMOKE_SESSION_TOKEN=tok "$smoke" "$BASE"); check "smoke: a failing feed read fails" 1 "$s" "answered 500"
fresh; good_routes; sed -i.bak 's|^GET /api/v1/feed?limit=5 200 .*|GET /api/v1/feed?limit=5 200 {"posts":[]}|' "$STATE/routes"
s=$(run SMOKE_SESSION_TOKEN=tok "$smoke" "$BASE"); check "smoke: a feed with no items array fails" 1 "$s" "no items array"
fresh; good_routes; sed -i.bak 's|^POST /api/v1/me/sessions 201 .*|POST /api/v1/me/sessions 403 {"error":"consent_required"}|' "$STATE/routes"
s=$(run SMOKE_SESSION_TOKEN=tok "$smoke" "$BASE"); check "smoke: a refused capture fails" 1 "$s" "answered 403"
fresh; good_routes; sed -i.bak 's|"ticket":"v1.x.y"|"ticket":""|' "$STATE/routes"
s=$(run SMOKE_SESSION_TOKEN=tok "$smoke" "$BASE"); check "smoke: a capture without an upload ticket fails" 1 "$s" "no upload ticket"
fresh; good_routes; sed -i.bak 's|"status":"awaiting_upload"|"status":"failed"|' "$STATE/routes"
s=$(run SMOKE_SESSION_TOKEN=tok "$smoke" "$BASE"); check "smoke: a capture not awaiting its photos fails" 1 "$s" "not awaiting_upload"
grep -q '^DELETE /api/v1/sessions/s1' "$STATE/curl.calls" && echo "ok   smoke: a failed journey still deletes its capture" && passed=$((passed + 1)) || { failed=$((failed + 1)); echo "FAIL smoke: a failed journey left its capture"; }
fresh; good_routes
s=$(run SMOKE_SESSION_TOKEN= "$smoke" "$BASE"); check "smoke: no session token fails" 1 "$s" "SMOKE_SESSION_TOKEN is empty"
s=$(run SMOKE_SESSION_TOKEN=tok "$smoke" "$BASE/path"); check "smoke: a base url with a path is refused" 2 "$s" "usage"

fresh
echo rev-common-1 >"$STATE/ready.apparule-api-common"; echo rev-media-1 >"$STATE/ready.apparule-api-media"
printf '{"status":{"imageDigest":"%s/apparule-api-common@%s"},"spec":{"containers":[{"env":[{"name":"DD_VERSION","value":"sha-1111111"},{"name":"DD_GIT_COMMIT_SHA","value":"%s"}]}]}}\n' "$AR" "$D1" "$(printf 'c%.0s' {1..40})" >"$STATE/revision.rev-common-1.json"
printf '{"spec":{"containers":[{"image":"%s/apparule-api-media@%s"}]}}\n' "$AR" "$D2" >"$STATE/revision.rev-media-1.json"
s=$(run PATH="$work/bin:$PATH" "$previous" sandbox us-central1 apparule-api-common apparule-api-media apparule-api-tryon)
check "previous: a service that exists is read from its Ready revision" 0 "$s" "apparule-api-common $AR/apparule-api-common@$D1 sha-1111111 $(printf 'c%.0s' {1..40})"
check "previous: a revision without env gets dashes" 0 "$s" "apparule-api-media $AR/apparule-api-media@$D2 - -"
check "previous: a service the stack has not created is skipped" 0 "$s" "apparule-api-tryon is not declared"
fresh
s=$(run "$previous" sandbox us-central1 apparule-api-common); check "previous: nothing to roll back to fails" 1 "$s" "no service to roll back to"
fresh; echo rev-1 >"$STATE/ready.apparule-api-common"; echo '{"spec":{"containers":[{"image":"x/apparule-y:latest"}]}}' >"$STATE/revision.rev-1.json"
s=$(run "$previous" sandbox us-central1 apparule-api-common); check "previous: a revision running a tag, not a digest, fails" 1 "$s" "not an image digest"

fresh; echo rev-h >"$STATE/ready.apparule-api-live-provider"; echo rev-c >"$STATE/ready.apparule-api-common"
printf '{"status":{"imageDigest":"us-docker.pkg.dev/cloudrun/container/hello@%s"}}\n' "$D2" >"$STATE/revision.rev-h.json"
printf '{"status":{"imageDigest":"%s/apparule-api-common@%s"}}\n' "$AR" "$D1" >"$STATE/revision.rev-c.json"
s=$(run "$previous" sandbox us-central1 apparule-api-live-provider apparule-api-common)
check "previous: a service still on Google's hello image is left out" 0 "$s" "not an Apparule image in Artifact Registry"
grep -q '^apparule-api-live-provider ' "$STATE/out" && { failed=$((failed + 1)); echo "FAIL previous: the hello image was listed"; } || { passed=$((passed + 1)); echo "ok   previous: the hello image is not listed"; }

fresh
printf 'apparule-api-common %s/apparule-api-common@%s sha-1111111 %s\napparule-api-media %s/apparule-api-media@%s - -\n' "$AR" "$D1" "$(printf 'c%.0s' {1..40})" "$AR" "$D2" >"$STATE/previous.txt"
s=$(run "$rollback" "$STATE/previous.txt" us-central1); check "rollback: every service is put back" 0 "$s" "rolled back 2 services, 0 failed"
grep -q "apparule-api-common --region us-central1 --image $AR/apparule-api-common@$D1 --quiet --update-env-vars DD_VERSION=sha-1111111,DD_GIT_COMMIT_SHA=" "$STATE/update.calls" && echo "ok   rollback: the image and its DD_VERSION go back" && passed=$((passed + 1)) || { failed=$((failed + 1)); echo "FAIL rollback: common's update line: $(cat "$STATE/update.calls")"; }
grep -q "apparule-api-media .*--quiet$" "$STATE/update.calls" && echo "ok   rollback: a revision with no env sets none" && passed=$((passed + 1)) || { failed=$((failed + 1)); echo "FAIL rollback: media's update line"; }

fresh; printf 'apparule-api-common\n' >"$STATE/update.fails"
printf 'apparule-api-common %s/apparule-api-common@%s - -\napparule-api-media %s/apparule-api-media@%s - -\n' "$AR" "$D1" "$AR" "$D2" >"$STATE/previous.txt"
s=$(run "$rollback" "$STATE/previous.txt" us-central1); check "rollback: one failed service fails the rollback" 1 "$s" "rolled back 1 services, 1 failed"
[ "$(calls update.calls)" -eq 2 ] && echo "ok   rollback: the other service was still tried" && passed=$((passed + 1)) || { failed=$((failed + 1)); echo "FAIL rollback: the rest were not tried"; }
fresh; : >"$STATE/previous.txt"
s=$(run "$rollback" "$STATE/previous.txt" us-central1); check "rollback: an empty file is refused" 2 "$s" "usage"

echo "ran $((passed + failed)) smoke and rollback cases, $failed failed"
[ "$failed" -eq 0 ] || exit 3
