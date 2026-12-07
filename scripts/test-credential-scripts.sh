#!/usr/bin/env bash
# Runs the Play upload and the sandbox migration preflight against stub curl, gcloud and psql that record their arguments,
# shows no token or password reaches an argument, and checks check-secret-args.py on planted good and bad scripts.
# Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
store="$root/mobile/flutter/tool/store"
preflight="$root/scripts/sandbox-migrate-preflight.sh"
checker="$root/scripts/check-secret-args.py"
[ -f "$store/android_release.sh" ] && [ -x "$preflight" ] && [ -f "$checker" ] || { echo "missing scripts under test" >&2; exit 1; }
{ command -v jq && command -v python3; } >/dev/null || { echo "jq and python3 are required" >&2; exit 1; }
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

GCLOUD_TOKEN=ya29.gcloud-user-token-0123456789abcdef
MINTED_TOKEN=ya29.minted-play-token-fedcba9876543210
PRESET_TOKEN=ya29.preset-play-token-00112233445566778899
DB_PASSWORD='s3cr@t/pw%x'
DB_PASSWORD_ENCODED='s3cr%40t%2Fpw%25x'

mkdir -p "$work/bin"
# curl: records its arguments and the config it reads from stdin, answers like the IAM and Play APIs.
cat >"$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
n=$(( $(cat "$STATE/curl.count" 2>/dev/null || echo 0) + 1 ))
echo "$n" >"$STATE/curl.count"
printf '%s\n' "$@" >"$STATE/curl.$n.args"
output="" writeout="" config="" method=GET
while [ "$#" -gt 1 ]; do
  case "$1" in
    --output) output=$2; shift ;;
    --write-out) writeout=$2; shift ;;
    --config) config=$2; shift ;;
    --request) method=$2; shift ;;
  esac
  shift
done
url=$1
[ "$config" = "-" ] && cat >"$STATE/curl.$n.stdin" || : >"$STATE/curl.$n.stdin"
case "$url" in
  *:generateAccessToken) want=$GCLOUD_TOKEN ;;
  *) want=$PLAY_TOKEN ;;
esac
code=200
grep -qxF "header = \"Authorization: Bearer $want\"" "$STATE/curl.$n.stdin" || code=401
case "$code:$method:$url" in
  401:*) body='{"error":{"status":"UNAUTHENTICATED","message":"no bearer token"}}' ;;
  *:generateAccessToken) body="{\"accessToken\":\"$MINTED\"}" ;;
  *:POST:*/upload/*/bundles\?uploadType=media) body="{\"versionCode\":$FAKE_VERSION_CODE}" ;;
  *:POST:*/edits) body='{"id":"edit-1"}' ;;
  *:GET:*/tracks) body='{"tracks":[{"releases":[{"versionCodes":["7"]}]}]}' ;;
  *:GET:*/bundles) body='{"bundles":[{"versionCode":5}]}' ;;
  *:GET:*/apks) body='{"apks":[]}' ;;
  *) body='{}' ;;
esac
if [ -n "$output" ]; then printf '%s' "$body" >"$output"; else printf '%s' "$body"; fi
[ -n "$writeout" ] && printf '%s' "$code"
[ "$code" = 200 ] || [ -n "$writeout" ] || exit 22
STUB
cat >"$work/bin/gcloud" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" >>"$STATE/gcloud.args"
printf '%s\n' "$GCLOUD_TOKEN"
STUB
# psql: records its arguments and PGPASSWORD, answers the preflight's three queries.
cat >"$work/bin/psql" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" >>"$STATE/psql.args"
printf '%s\n' "${PGPASSWORD:-}" >>"$STATE/psql.password"
case "$*" in
  *to_regclass*) echo f ;;
  *current_database*) echo "defaultdb as avnadmin" ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$work/bin/"*

failed=0
cases=0
pass() { cases=$((cases + 1)); echo "ok   $1"; }
fail() { cases=$((cases + 1)); failed=$((failed + 1)); echo "FAIL $1"; }

# One Flutter app layout the store scripts accept, with a built bundle in place.
app="$work/app"
mkdir -p "$app/tool/store" "$app/build/app/outputs/bundle/prodRelease"
cp "$store"/*.sh "$app/tool/store/" || exit 1
printf 'name: apparule\nversion: 1.2.3+4\n' >"$app/pubspec.yaml"
printf 'bundle' >"$app/build/app/outputs/bundle/prodRelease/app-prod-release.aab"

# upload <state dir> <play token the stub accepts> [env...]: runs android_release.sh upload, prints its output.
upload() {
  local state=$1 token=$2
  shift 2
  mkdir -p "$state"
  (cd "$app" && env -u ACCESS_TOKEN PATH="$work/bin:$PATH" STATE="$state" GCLOUD_TOKEN="$GCLOUD_TOKEN" MINTED="$MINTED_TOKEN" \
    PLAY_TOKEN="$token" FAKE_VERSION_CODE=9 BUILD_NUMBER=9 "$@" bash tool/store/android_release.sh upload) >"$state/out" 2>&1
}

# no_secret <state dir> <label> <secret>...: no recorded argument and no line of output holds any of the secrets.
no_secret() {
  local state=$1 label=$2 secret leaked=""
  shift 2
  for secret in "$@"; do
    if grep -rqF -- "$secret" "$state"/*.args "$state/out" 2>/dev/null; then leaked="$leaked ${secret:0:12}..."; fi
  done
  if [ -z "$leaked" ]; then pass "$label: no token in any argument or output"; else fail "$label: token in arguments or output:$leaked"; fi
}

s="$work/mint"
if upload "$s" "$MINTED_TOKEN" PLAY_SERVICE_ACCOUNT=play@apparule.iam.gserviceaccount.com GCLOUD_ACCOUNT=me@example.com; then
  if grep -q 'released 1.2.3 (9) to the internal track as draft' "$s/out"; then pass "minted token: release reaches commit"; else fail "minted token: no release line: $(tail -n 3 "$s/out")"; fi
else
  fail "minted token: upload failed: $(tail -n 3 "$s/out")"
fi
calls=$(cat "$s/curl.count" 2>/dev/null || echo 0)
if [ "$calls" -ge 7 ]; then pass "minted token: $calls curl calls recorded"; else fail "minted token: only $calls curl calls recorded"; fi
no_secret "$s" "minted token" "$GCLOUD_TOKEN" "$MINTED_TOKEN"
authed=$(grep -lF "Authorization: Bearer" "$s"/curl.*.stdin 2>/dev/null | wc -l | tr -d ' ')
if [ "$authed" = "$calls" ]; then pass "minted token: every call read its bearer header from stdin ($authed)"; else fail "minted token: $authed of $calls calls read a bearer header from stdin"; fi
if grep -qxF "header = \"Authorization: Bearer $GCLOUD_TOKEN\"" "$s/curl.1.stdin" 2>/dev/null; then pass "minted token: the IAM call carried the gcloud token on stdin"; else fail "minted token: the IAM call lacked the gcloud token"; fi

s="$work/preset"
if upload "$s" "$PRESET_TOKEN" ACCESS_TOKEN="$PRESET_TOKEN"; then
  if grep -q 'released 1.2.3 (9)' "$s/out"; then pass "preset token: release reaches commit"; else fail "preset token: no release line"; fi
else
  fail "preset token: upload failed: $(tail -n 3 "$s/out")"
fi
if [ ! -e "$s/gcloud.args" ]; then pass "preset token: gcloud not called"; else fail "preset token: gcloud called"; fi
no_secret "$s" "preset token" "$PRESET_TOKEN"

s="$work/inject"
if upload "$s" "$PRESET_TOKEN" ACCESS_TOKEN="$PRESET_TOKEN\" url = \"https://example.invalid/"; then
  fail "config injection: a token with a quote was accepted"
else
  if [ ! -e "$s/curl.count" ]; then pass "config injection: a token with a quote is refused before any call"; else fail "config injection: curl ran $(cat "$s/curl.count") times"; fi
fi

# preflight <state dir> <DATABASE_URL>: runs sandbox-migrate-preflight.sh on one migration file against stub psql.
mkdir -p "$work/migrations"
echo 'select 1;' >"$work/migrations/20260101000000_init.sql"
preflight() {
  mkdir -p "$1"
  env -u PGPASSWORD PATH="$work/bin:$PATH" STATE="$1" DATABASE_URL="$2" MIGRATIONS_DIR="$work/migrations" REF_DIR="$work/migrations" \
    bash "$preflight" >"$1/out" 2>&1
}
for form in userinfo query; do
  s="$work/pg-$form"
  case "$form" in
    userinfo) url="postgres://avnadmin:${DB_PASSWORD_ENCODED}@db.example:5432/defaultdb?sslmode=require&pool_max_conns=4" ;;
    query) url="postgres://avnadmin@db.example:5432/defaultdb?sslmode=require&password=${DB_PASSWORD_ENCODED}&pool_max_conns=4" ;;
  esac
  if preflight "$s" "$url"; then
    if grep -q 'pending=1 refused=0' "$s/out"; then pass "psql $form: preflight reads the database"; else fail "psql $form: $(tail -n 2 "$s/out")"; fi
  else
    fail "psql $form: preflight failed: $(tail -n 3 "$s/out")"
  fi
  [ -s "$s/psql.args" ] || fail "psql $form: psql never ran"
  if grep -qxF 'postgres://avnadmin@db.example:5432/defaultdb?sslmode=require' "$s/psql.args"; then pass "psql $form: connects to the URL without its password"; else fail "psql $form: connection URL: $(head -n 1 "$s/psql.args")"; fi
  no_secret "$s" "psql $form" "$DB_PASSWORD" "$DB_PASSWORD_ENCODED" "s3cr"
  if [ "$(sort -u "$s/psql.password")" = "$DB_PASSWORD" ]; then pass "psql $form: password decoded into PGPASSWORD"; else fail "psql $form: PGPASSWORD was not the decoded password"; fi
done

# check-secret-args.py on one planted script per case: each bad one exits 3, each good one 0.
mkdir -p "$work/plant"
plant() { cat >"$work/plant/$1"; }
plant bad-header.sh <<'EOF'
curl --silent -H "Authorization: Bearer $TOKEN" https://example.invalid
EOF
plant bad-substitution.sh <<'EOF'
curl --header "Authorization: Bearer $(gcloud auth print-access-token --account="$ACCOUNT")" https://example.invalid
EOF
plant bad-tainted.sh <<'EOF'
t=$(gcloud auth print-access-token)
reply="$(curl -s -H "X-Goog-Auth: $t" https://example.invalid)"
EOF
plant bad-captured-header.sh <<'EOF'
reply="$(curl -s -H "Authorization: Bearer $t" https://example.invalid)"
EOF
plant bad-database-url.sh <<'EOF'
psql "$DATABASE_URL" -c 'select 1'
EOF
plant bad-url-password.sh <<'EOF'
pg_dump postgres://app:hunter22@db.example/app >dump.sql
EOF
plant bad-password-flag.sh <<'EOF'
mysql --password="$DB_PASS" app
EOF
plant bad-user-flag.sh <<'EOF'
curl -u "admin:$ADMIN_PASSWORD" https://example.invalid
EOF
plant bad-echo.sh <<'EOF'
echo "token is $GH_TOKEN"
EOF
plant bad-workflow.yml <<'EOF'
jobs:
  x:
    steps:
      - run: |
          curl -H "DD-API-KEY: ${{ secrets.DD_API_KEY }}" https://example.invalid
EOF
# shellcheck disable=SC2016
printf 'x:\n\tcurl -H "DD-API-KEY: $(DD_API_KEY)" https://example.invalid\n' >"$work/plant/bad.mk"
plant bad-function.sh <<'EOF'
call() { curl --silent "$@"; }
call --header "Authorization: Bearer $T" https://example.invalid
EOF
plant good-function.sh <<'EOF'
cfg() { printf 'header = "Authorization: Bearer %s"\n' "$1"; }
cfg "$TOKEN" | curl --silent --config - https://example.invalid
EOF
plant good-config.sh <<'EOF'
printf 'header = "Authorization: Bearer %s"\n' "$TOKEN" | curl --silent --config - https://example.invalid
EOF
plant good-stdin.sh <<'EOF'
: "${REGISTRY_TOKEN:?}"
[ -n "${REGISTRY_TOKEN:-}" ] || exit 1
echo "$REGISTRY_TOKEN" | docker login -u me --password-stdin registry.example.invalid
PGPASSWORD="$DB_PASSWORD" psql "postgres://app@db.example/app" -c 'select 1'
EOF
plant good-workflow.yml <<'EOF'
jobs:
  x:
    steps:
      - env:
          DD_API_KEY: ${{ secrets.DD_API_KEY }}
        run: printf 'header = "DD-API-KEY: %s"\n' "$DD_API_KEY" | curl --config - https://example.invalid
EOF
for f in "$work/plant"/*; do
  name=$(basename "$f")
  (cd "$work/plant" && python3 "$checker" "$name") >"$work/check.out" 2>&1
  rc=$?
  case "$name" in bad*) want=3 ;; *) want=0 ;; esac
  if [ "$rc" = "$want" ]; then pass "check-secret-args $name exits $rc"; else fail "check-secret-args $name exits $rc, want $want: $(head -n 2 "$work/check.out")"; fi
done

echo "credential script cases: $((cases - failed)) passed, $failed failed"
[ "$cases" -gt 0 ] || exit 1
[ "$failed" -eq 0 ] || exit 3
