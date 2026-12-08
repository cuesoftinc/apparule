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
grep -qxF -f <(printf 'header = "Authorization: Bearer %s"\n' "$want") "$STATE/curl.$n.stdin" || code=401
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

# upload <state dir> <play token the stub accepts> [NAME=value...]: runs android_release.sh upload, prints its output.
# The tokens reach the stubs through the environment, never through a command's arguments.
upload() {
  local state=$1 token=$2
  shift 2
  mkdir -p "$state"
  (
    cd "$app" || exit 1
    unset ACCESS_TOKEN
    export PATH="$work/bin:$PATH" STATE="$state" GCLOUD_TOKEN MINTED="$MINTED_TOKEN" PLAY_TOKEN="$token" FAKE_VERSION_CODE=9 BUILD_NUMBER=9
    # shellcheck disable=SC2163
    [ "$#" -eq 0 ] || export "$@"
    exec bash tool/store/android_release.sh upload
  ) >"$state/out" 2>&1
}

# no_secret <state dir> <label> <secret>...: no recorded argument and no line of output holds any of the secrets; grep reads
# each secret as a pattern file, so none reaches its arguments.
# leaks <state dir> <secret>...: sets leaked to the numbers of the secrets found, never the secrets.
leaks() {
  local state=$1 secret n=0
  shift
  leaked=""
  for secret in "$@"; do
    n=$((n + 1))
    if grep -rqF -f <(printf '%s\n' "$secret") "$state"/*.args "$state/out" 2>/dev/null; then leaked="$leaked #$n"; fi
  done
}
no_secret() {
  local state=$1 label=$2
  shift 2
  leaks "$state" "$@"
  if [ -z "$leaked" ]; then pass "$label: no token in any argument or output"; else fail "$label: secret$leaked of $# in arguments or output"; fi
}
mkdir -p "$work/leak" && printf -- '--header\nAuthorization: Bearer %s\n' "$PRESET_TOKEN" >"$work/leak/curl.1.args" && : >"$work/leak/out"
leaks "$work/leak" "$GCLOUD_TOKEN" "$PRESET_TOKEN"
if [ "$leaked" = " #2" ]; then pass "leak finder: sees a planted token"; else fail "leak finder: missed a planted token"; fi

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
if grep -qxF -f <(printf 'header = "Authorization: Bearer %s"\n' "$GCLOUD_TOKEN") "$s/curl.1.stdin" 2>/dev/null; then pass "minted token: the IAM call carried the gcloud token on stdin"; else fail "minted token: the IAM call lacked the gcloud token"; fi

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
  (
    unset PGPASSWORD
    export PATH="$work/bin:$PATH" STATE="$1" DATABASE_URL="$2" MIGRATIONS_DIR="$work/migrations" REF_DIR="$work/migrations"
    exec bash "$preflight"
  ) >"$1/out" 2>&1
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
# plant_mk <name>: a Makefile from stdin, each line starting "> " becomes a recipe line.
plant_mk() { awk '{ if (sub(/^> /, "")) printf "\t%s\n", $0; else print }' >"$work/plant/$1"; }
plant_mk bad-make-printf.mk <<'EOF'
x:
> printf 'header = "Authorization: Bearer %s"\n' "$(PLAY_TOKEN)" | curl --silent --config - https://example.invalid
EOF
plant_mk bad-make-database-url.mk <<'EOF'
x:
> cd api && DATABASE_URL='$(SEED_DATABASE_URL)' go run .
EOF
plant_mk bad-make-tainted.mk <<'EOF'
HDR = Authorization: Bearer $(shell gcloud auth print-access-token)
x:
> curl --silent -H '$(HDR)' https://example.invalid
EOF
plant_mk bad-make-shell.mk <<'EOF'
REPLY := $(shell curl --silent -H "Authorization: Bearer $(PLAY_TOKEN)" https://example.invalid)
EOF
plant_mk good-make.mk <<'EOF'
export PLAY_TOKEN
export SEED_DATABASE_URL ?= postgres://app@localhost/app
x: ## pass $(PLAY_TOKEN) in a comment only
> printf 'header = "Authorization: Bearer %s"\n' "$$PLAY_TOKEN" | curl --silent --config - https://example.invalid
> cd api && DATABASE_URL="$$SEED_DATABASE_URL" go run .
EOF
plant bad-env-wrapper.sh <<'EOF'
env PGPASSWORD="$DB_PASSWORD" psql -h db.example app
EOF
plant bad-env-unset.sh <<'EOF'
env -u HOME ACCESS_TOKEN="$ACCESS_TOKEN" ./upload.sh
EOF
plant bad-sudo.sh <<'EOF'
sudo ACCESS_TOKEN="$ACCESS_TOKEN" ./upload.sh
EOF
plant bad-doppler-token.sh <<'EOF'
doppler run --token "$DOPPLER_TOKEN" -- ./deploy.sh
EOF
plant bad-xargs.sh <<'EOF'
printf '%s\n' "$TOKEN" | xargs curl --silent --oauth2-bearer
EOF
plant bad-env-printf.sh <<'EOF'
env LC_ALL=C printf '%s\n' "$REGISTRY_TOKEN" | docker login -u me --password-stdin registry.example.invalid
EOF
plant bad-forward.sh <<'EOF'
inner() { curl --silent "$1"; }
outer() { inner "$@"; }
outer "$DATABASE_URL"
EOF
plant good-messages.sh <<'EOF'
logger "minted token: release reaches commit"
logger "refresh token: $attempt of 3"
grep -c "Authorization: Bearer" requests.log
EOF
plant good-wrappers.sh <<'EOF'
PGPASSWORD="$DB_PASSWORD" env PGOPTIONS='-c statement_timeout=5s' psql -h db.example app
env -u ACCESS_TOKEN ./upload.sh
doppler run -p apparule -c stg -- ./deploy.sh
timeout 30 curl --silent https://example.invalid
EOF
plant bad-header-variable.sh <<'EOF'
read -r tok <creds
hdr="Authorization: Bearer $tok"
curl --silent -H "$hdr" https://example.invalid
EOF
plant bad-jq-token.sh <<'EOF'
tok=$(jq -r .access_token creds.json)
curl --silent -d "grant=$tok" https://example.invalid
EOF
plant bad-positional.sh <<'EOF'
q() { psql "$1" -c 'select 1'; }
q "$DATABASE_URL"
EOF
plant bad-positional-shift.sh <<'EOF'
run() {
  local label=$1
  shift
  curl --silent --data-urlencode "pw=$1" "https://example.invalid/$label"
}
run upload "$ADMIN_PASSWORD"
EOF
plant bad-positional-print.sh <<'EOF'
say() { echo "$1"; }
say "$TOKEN"
EOF
plant good-positional.sh <<'EOF'
log() { printf '%s\n' "$1" >&2; }
log starting
cfg() { printf 'header = "Authorization: Bearer %s"\n' "$1"; }
wrap() { cfg "$1"; }
wrap "$TOKEN" | curl --silent --config - https://example.invalid
EOF
plant bad-process-substitution.sh <<'EOF'
diff <(curl --silent -H "Authorization: Bearer $TOKEN" https://example.invalid) old.json
EOF
plant good-process-substitution.sh <<'EOF'
grep -qxF -f <(printf '%s\n' "$TOKEN") recorded.args
curl --silent -H @<(printf 'Authorization: Bearer %s\n' "$TOKEN") https://example.invalid
EOF
plant bad-spawn.mjs <<'EOF'
import { execFileSync } from "node:child_process";
const token = process.env.PLAY_TOKEN;
execFileSync("curl", ["--silent", "-H", `Authorization: Bearer ${token}`, "https://example.invalid"]);
EOF
plant bad-spawn-env.mjs <<'EOF'
import { spawnSync } from "node:child_process";
spawnSync("psql", [process.env.DATABASE_URL, "-c", "select 1"]);
EOF
plant good-spawn.mjs <<'EOF'
import { execFileSync, spawnSync } from "node:child_process";
const token = process.env.PLAY_TOKEN;
execFileSync("curl", ["--silent", "--config", "-", "https://example.invalid"], { input: `header = "Authorization: Bearer ${token}"\n` });
spawnSync("psql", ["-h", "db.example", "app"], { env: { ...process.env, PGPASSWORD: process.env.DB_PASSWORD } });
EOF
plant bad-subprocess.py <<'EOF'
import os
import subprocess

token = os.environ["PLAY_TOKEN"]
cmd = [
    "curl",
    "-H",
    f"Authorization: Bearer {token}",
    "https://example.invalid",
]
subprocess.run(cmd, check=True)
EOF
plant bad-subprocess-env.py <<'EOF'
import os
import subprocess

subprocess.run(["psql", os.environ["DATABASE_URL"], "-c", "select 1"], check=True)
EOF
plant good-subprocess.py <<'EOF'
import os
import subprocess

token = os.environ["PLAY_TOKEN"]
subprocess.run(["curl", "--config", "-", "https://example.invalid"], input=f'header = "Authorization: Bearer {token}"\n', text=True, check=True)
subprocess.run(["psql", "-h", "db.example", "app"], env={**os.environ, "PGPASSWORD": os.environ["DB_PASSWORD"]}, check=True)
EOF
plant bad-process.dart <<'EOF'
import 'dart:io';

Future<void> main() async {
  final token = Platform.environment['PLAY_TOKEN'];
  await Process.run('curl', ['--silent', '-H', 'Authorization: Bearer $token', 'https://example.invalid']);
}
EOF
plant good-process.dart <<'EOF'
import 'dart:io';

Future<void> main() async {
  final password = Platform.environment['DB_PASSWORD'] ?? '';
  await Process.run('psql', ['-h', 'db.example', 'app'], environment: {'PGPASSWORD': password});
}
EOF
# Option rules alone: every value below sits in a variable whose name looks harmless, so only the option catches it.
plant bad-option-plain-variable.sh <<'EOF'
x=$(cat pwfile); mysql --password "$x" app
EOF
plant bad-user-plain-variable.sh <<'EOF'
read -r pw < secret.txt; curl --user "me:$pw" https://example.invalid
EOF
plant bad-user-short.sh <<'EOF'
read -r pw < secret.txt; curl -u "me:$pw" https://example.invalid
EOF
plant bad-user-equals.sh <<'EOF'
read -r pw < secret.txt; curl --user="me:$pw" https://example.invalid
EOF
plant bad-storepass.sh <<'EOF'
keytool -list -keystore ks.jks -storepass "$x"
EOF
plant bad-keypass.sh <<'EOF'
keytool -exportcert -keystore ks.jks -alias upload -keypass "$x"
EOF
plant bad-gradle-signing.sh <<'EOF'
./gradlew bundleRelease -Pandroid.injected.signing.store.password="$x"
EOF
plant bad-java-property.sh <<'EOF'
java -Djavax.net.ssl.keyStorePassword="$x" -jar app.jar
EOF
plant bad-db-password.sh <<'EOF'
tool --db-password "$x"
EOF
plant bad-admin-token.sh <<'EOF'
tool --admin-token="$x"
EOF
plant bad-openssl-passin.sh <<'EOF'
openssl pkcs12 -in upload.p12 -passin "pass:$x" -nokeys
EOF
plant bad-option-concat.py <<'EOF'
import subprocess

pw = open("pwfile").read()
subprocess.run(["mysql", "--password=" + pw, "app"], check=True)
EOF
plant bad-user-list.py <<'EOF'
import subprocess

pw = open("pwfile").read()
subprocess.run(["curl", "-u", f"me:{pw}", "https://example.invalid"], check=True)
EOF
plant good-option-references.sh <<'EOF'
docker run -u 1000:1000 image
openssl pkcs12 -in upload.p12 -passin env:P12_PASSWORD -nokeys
openssl enc -aes-256-cbc -pass env:P12_PASSWORD -in plain -out sealed
keytool -list -keystore ks.jks -storepass:env STORE_PW
docker build --secret id=npm,src=.npmrc .
tool --bypass cache
tool --password-file pw.txt --token-file token.txt
printf '%s\n' "$x" | docker login -u me --password-stdin registry.example.invalid
EOF
# A printf or echo named by its path is a program of its own, so its arguments show in the process listing.
plant bad-path-printf.sh <<'EOF'
/usr/bin/printf '%s' "$ACCESS_TOKEN" | curl --config - https://example.invalid
EOF
plant bad-path-echo.sh <<'EOF'
/bin/echo "header = \"Authorization: Bearer $ACCESS_TOKEN\"" | curl --config - https://example.invalid
EOF
# key=value rules alone: every value sits in a variable whose name looks harmless, so only the key catches it.
plant bad-kv-query.sh <<'EOF'
curl --silent "https://example.invalid/?access_token=$x"
EOF
plant bad-kv-data.sh <<'EOF'
curl --silent -d "client_secret=$x" https://example.invalid
EOF
plant bad-kv-urlencode.sh <<'EOF'
curl --silent --data-urlencode "refresh_token=$x" https://example.invalid
EOF
plant bad-kv-token.sh <<'EOF'
curl --silent "https://example.invalid/?a=1&token=$(cat tokfile)"
EOF
plant bad-kv-api-key.sh <<'EOF'
curl --silent "https://example.invalid/?api_key=$x"
EOF
plant bad-kv-helm.sh <<'EOF'
helm upgrade app chart --set image.tag=1,db.password="$x"
EOF
plant bad-kv-terraform.sh <<'EOF'
terraform apply -var "db_password=$x"
EOF
plant bad-kv-kubectl.sh <<'EOF'
kubectl create secret generic app --from-literal=password="$x"
EOF
plant bad-kv-literal.sh <<'EOF'
curl --silent "https://example.invalid/?access_token=ya29.a0AfH6SMBx0123456789"
EOF
plant bad-kv-url.mjs <<'EOF'
import { execFileSync } from "node:child_process";
const x = readFileSync("tokfile", "utf8");
execFileSync("curl", ["--silent", `https://example.invalid/?access_token=${x}`]);
EOF
plant bad-kv-data.py <<'EOF'
import subprocess

x = open("secretfile").read()
subprocess.run(["curl", "-d", f"client_secret={x}", "https://example.invalid"], check=True)
EOF
plant bad-kv-concat.py <<'EOF'
import subprocess

x = open("pwfile").read()
subprocess.run(["curl", "-d", "password=" + x, "https://example.invalid"], check=True)
EOF
plant good-kv.sh <<'EOF'
grep -c "access_token=" requests.log
curl --silent -d "grant_type=client_credentials" -d "scope=$scope" https://example.invalid
curl --silent "https://example.invalid/?pageToken=$next&page_token=$next"
curl --silent --data-urlencode "token_type=bearer" https://example.invalid
printf 'client_secret=%s\n' "$x" | curl --silent --data @- https://example.invalid
EOF
plant good-kv.py <<'EOF'
import subprocess

subprocess.run(["curl", "-d", "grant_type=client_credentials", f"https://example.invalid/?pageToken={nxt}"], check=True)
EOF
# A -u value of uid:gid names a user and group, never a password.
plant good-docker-user.sh <<'EOF'
docker run -u "$(id -u):$(id -g)" image
docker run -u "$UID:$GID" image
docker run --user "${UID}:${GID}" image
docker run -u 1000:1000 image
docker run --user="$(id -u)" image
EOF
plant bad-user-substitution.sh <<'EOF'
curl -u "me:$(cat pwfile)" https://example.invalid
EOF
# gcloud's --secret names the Secret Manager secret; the same option on another tool takes the secret itself.
plant good-gcloud-secret.sh <<'EOF'
gcloud secrets versions access latest --secret=play-service-account
gcloud secrets versions access latest --secret play-service-account --project "$PROJECT"
EOF
plant good-gcloud-secret.py <<'EOF'
import subprocess

subprocess.run(["gcloud", "secrets", "versions", "access", "latest", "--secret=play-service-account"], check=True)
EOF
plant bad-secret-option.sh <<'EOF'
vault-cli login --secret "$x"
EOF
plant bad-secret-option.py <<'EOF'
import subprocess

x = open("secretfile").read()
subprocess.run(["vault-cli", "login", "--secret=" + x], check=True)
EOF
for f in "$work/plant"/*; do
  name=$(basename "$f")
  (cd "$work/plant" && python3 "$checker" "$name") >"$work/check.out" 2>&1
  rc=$?
  case "$name" in bad*) want=3 ;; *) want=0 ;; esac
  if [ "$rc" = "$want" ]; then pass "check-secret-args $name exits $rc"; else fail "check-secret-args $name exits $rc, want $want: $(head -n 2 "$work/check.out")"; fi
done
# The wrapper's own option values are skipped, so the finding names env, not the variable -u unsets.
(cd "$work/plant" && python3 "$checker" bad-env-unset.sh) >"$work/check.out" 2>&1
if grep -qx 'bad-env-unset.sh:1: env argument expands .ACCESS_TOKEN' "$work/check.out"; then pass "check-secret-args reads env -u's value as an option value"; else fail "check-secret-args env -u: $(head -n 1 "$work/check.out")"; fi

# With no files named the checker reads what git knows of: tracked and untracked files, never ignored ones.
repo="$work/repo"
mkdir -p "$repo/scripts" "$repo/tools" "$repo/ignored"
cp "$checker" "$repo/scripts/" || exit 1
printf 'ignored/\n' >"$repo/.gitignore"
printf '#!/usr/bin/env bash\ncurl --silent https://example.invalid\n' >"$repo/tools/tracked.sh"
printf 'import { spawnSync } from "node:child_process";\nspawnSync("ls", ["-l"]);\n' >"$repo/tools/tracked.mjs"
# shellcheck disable=SC2016
printf '#!/usr/bin/env bash\ncurl --silent -H "Authorization: Bearer $TOKEN" https://example.invalid\n' | tee "$repo/tools/untracked.sh" >"$repo/ignored/bad.sh"
git -C "$repo" init -q && git -C "$repo" add .gitignore scripts tools/tracked.sh tools/tracked.mjs || exit 1
python3 "$repo/scripts/check-secret-args.py" >"$work/check.out" 2>&1
rc=$?
if [ "$rc" = 3 ] && grep -q '^tools/untracked.sh:2:' "$work/check.out"; then pass "check-secret-args reads an untracked script"; else fail "check-secret-args untracked: exits $rc: $(head -n 2 "$work/check.out")"; fi
if grep -q '^ignored/' "$work/check.out"; then fail "check-secret-args read an ignored script"; else pass "check-secret-args skips an ignored script"; fi
if grep -q ' in 2 shell files ' "$work/check.out"; then pass "check-secret-args counts the tracked and untracked shell files"; else fail "check-secret-args file count: $(tail -n 1 "$work/check.out")"; fi

# The repository's own scripts, this one included, pass no secret as an argument.
if python3 "$checker" >"$work/check.out" 2>&1; then pass "check-secret-args on the repository exits 0"; else fail "check-secret-args on the repository: $(tail -n 3 "$work/check.out")"; fi

echo "credential script cases: $((cases - failed)) passed, $failed failed"
[ "$cases" -gt 0 ] || exit 1
[ "$failed" -eq 0 ] || exit 3
