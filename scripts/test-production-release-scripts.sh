#!/usr/bin/env bash
# Runs the production release scripts against a scratch git repository and stub gh, docker, gcloud, curl and npx.
# Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
scripts="$root/.github/scripts"
gate="$scripts/assert-production-release.sh"
images="$scripts/production-release-images.sh"
confirm="$scripts/confirm-staging-digests.sh"
record="$scripts/record-staging-digests.sh"
verify="$scripts/verify-cloud-run-release.sh"
export READY_WAIT_SECONDS=0
served="$scripts/cloud-run-image-digests.sh"
target="$scripts/assert-production-target.sh"
web="$scripts/app-hosting-release.sh"
for script in "$gate" "$images" "$confirm" "$record" "$verify" "$served" "$target" "$web"; do
  [ -x "$script" ] || { echo "missing $script" >&2; exit 1; }
done
for tool in jq git; do command -v "$tool" >/dev/null || { echo "$tool is required" >&2; exit 1; }; done
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

D=sha256:$(printf 'e%.0s' {1..64})
OTHER=sha256:$(printf 'f%.0s' {1..64})
INDEX=sha256:$(printf 'a%.0s' {1..64})
ATTESTATION=sha256:$(printf 'b%.0s' {1..64})
AR=us-central1-docker.pkg.dev/apparule-website/cuesoft
SERVICES_ALL="common moderation uploads segmentation commerce media realtime live-provider tryon"

mkdir -p "$work/bin"
# gh: run list prints $STATE/runs ("<run id> <sha>" lines, newest first) as push runs and $STATE/manual (JSON) as manual runs; run download copies $STATE/artifact-<id>/.
cat >"$work/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STATE/gh.calls"
case "$1 $2" in
  "run list")
    if [[ "$*" == *"--event push"* ]]; then
      jq -Rn '[inputs | select(length > 0) | split(" ")] | to_entries | map({databaseId: (.value[0] | tonumber), headSha: .value[1], createdAt: ("2026-01-01T00:00:\(99 - .key)Z")})' "$STATE/runs"
    else cat "$STATE/manual" 2>/dev/null || echo '[]'; fi
    ;;
  "run download")
    run=$3
    dir=""
    while [ "$#" -gt 0 ]; do [ "$1" = --dir ] && dir=$2; shift; done
    [ -d "$STATE/artifact-$run" ] || { echo "no artifact matches staging-digests" >&2; exit 1; }
    cp "$STATE/artifact-$run/"* "$dir/"
    ;;
  *) exit 2 ;;
esac
STUB
# docker: "<ref> <digest>" lines in $STATE/registry; inspect --raw prints the manifest of "<ref> <json>" lines in $STATE/raw.
cat >"$work/bin/docker" <<'STUB'
#!/usr/bin/env bash
ref=$4
if [ "${5:-}" = --raw ]; then
  manifest=$(awk -v r="$ref" '$1 == r { sub(/^[^ ]+ /, ""); m = $0 } END { print m }' "$STATE/raw")
  [ -n "$manifest" ] || { echo "$ref: not found" >&2; exit 1; }
  printf '%s\n' "$manifest"
  exit 0
fi
digest=$(awk -v r="$ref" '$1 == r { d = $2 } END { print d }' "$STATE/registry")
[ -n "$digest" ] || { echo "$ref: not found" >&2; exit 1; }
printf '{"digest":"%s"}\n' "$digest"
STUB
# gcloud: services describe <name> reads $STATE/svc-<name>.json, revisions describe <rev> reads $STATE/rev-<rev>.json.
cat >"$work/bin/gcloud" <<'STUB'
#!/usr/bin/env bash
case "$1 $2 $3" in
  "auth print-access-token "*) echo stub-access-token ;;
  "run services describe")
    if [[ "$*" == *"value(status.latestReadyRevisionName)"* ]]; then jq -r '.status.latestReadyRevisionName // empty' "$STATE/svc-$4.json"
    else cat "$STATE/svc-$4.json"; fi
    ;;
  "run revisions describe") cat "$STATE/rev-$4.json" ;;
  *) exit 2 ;;
esac
STUB
# curl: answers the App Hosting and Resource Manager calls from $STATE files; the site answers 200 unless $STATE/site-down.
cat >"$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
url=${*: -1}
for arg in "$@"; do [ "$arg" = --config ] && cat >"$STATE/curl.config"; done
echo "$url" >>"$STATE/curl.calls"
case "$url" in
  */serviceAccounts/*:testIamPermissions) cat "$STATE/actas.json" ;;
  *:testIamPermissions) cat "$STATE/perms.json" ;;
  */locations/-/backends) cat "$STATE/backends.json" ;;
  */rollouts\?*) cat "$STATE/rollouts.json" ;;
  */builds/*) cat "$STATE/build-${url##*/}.json" 2>/dev/null || { echo '{"error":404}'; exit 22; } ;;
  */traffic) cat "$STATE/traffic.json" ;;
  https://apparule-website--apparule-website.us-central1.hosted.app/) [ -e "$STATE/site-down" ] && exit 22; printf 200 ;;
  *) echo "unexpected $url" >&2; exit 2 ;;
esac
STUB
# npx: records its arguments and exits $STATE/npx.status (0 when absent).
cat >"$work/bin/npx" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STATE/npx.calls"
echo "rollout output"
exit "$(cat "$STATE/npx.status" 2>/dev/null || echo 0)"
STUB
chmod +x "$work/bin/"*

# origin holds main A-B-C-D, tag v1.2.3 on C (a changelog-only commit after B), and a side branch commit S.
git_q() { git -c user.email=ci@example.invalid -c user.name=ci -c init.defaultBranch=main "$@" >/dev/null 2>&1; }
repo="$work/repo"
git_q init "$repo" || exit 1
commit() { echo "$2" >"$repo/$1" && git_q -C "$repo" add -A && git_q -C "$repo" commit -m "$3" && git -C "$repo" rev-parse HEAD; }
mkdir -p "$repo/api"
A=$(commit api/x 1 a)
B=$(commit api/x 2 b)
C=$(commit CHANGELOG.md release c)
git_q -C "$repo" tag v1.2.3 "$C"
D2=$(commit api/x 3 d)
git_q -C "$repo" checkout -b side "$B"
S=$(commit api/x side s)
git_q -C "$repo" tag v9.9.9 "$S"
git_q -C "$repo" checkout main
git_q clone --bare "$repo" "$work/origin.git"
git_q -C "$repo" remote add origin "$work/origin.git"
git_q -C "$repo" fetch origin

passed=0
failed=0
check() {
  local name=$1 want_status=$2 got_status=$3 want_text=$4
  if [ "$got_status" -eq "$want_status" ] && grep -qF -- "$want_text" "$STATE/out"; then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name: exit $got_status (want $want_status), output:"; sed 's/^/     /' "$STATE/out"
  fi
}
# Writes the staging-digests artifact of run <id> for commit <sha>, every service at digest D.
artifact() {
  mkdir -p "$STATE/artifact-$1"
  { echo "commit=$2"; for svc in $SERVICES_ALL; do echo "$svc=$D"; done; } >"$STATE/artifact-$1/staging-digests.txt"
}
fresh() {
  STATE=$(mktemp -d "$work/case.XXXX"); export STATE
  : >"$STATE/registry"
  : >"$STATE/raw"
  for svc in $SERVICES_ALL; do
    echo "docker.io/cuesoft/apparule-api-$svc:${B::12} $D" >>"$STATE/registry"
  done
  echo "101 $B" >"$STATE/runs"
  artifact 101 "$B"
}
run_gate() {
  local tag=$1 sha=$2 ref=${3:-refs/tags/$1} event=${4:-release}
  (cd "$repo" && env GITHUB_EVENT_NAME="$event" GITHUB_REF="$ref" GITHUB_SHA="$sha" "$gate" "$tag") >"$STATE/out" 2>&1
}
run_images() {
  (cd "$repo" && env PATH="$work/bin:$PATH" GITHUB_SHA="$2" REPO=cuesoftinc/apparule GH_TOKEN=x "$images" "$1") >"$STATE/out" 2>&1
}

fresh; run_gate v1.2.3 "$C"; s=$?
check "gate: a vX.Y.Z tag on main that is the run's commit passes" 0 $s "release v1.2.3 is $C, a commit of main"
fresh; run_gate v9.9.9 "$S"; s=$?
check "gate: a tag off main refuses" 1 $s "is not a commit of main"
fresh; run_gate v1.2 "$C"; s=$?
check "gate: a tag that is not vX.Y.Z refuses" 1 $s "is not vX.Y.Z"
fresh; run_gate v1.2.3 "$C" refs/heads/main; s=$?
check "gate: a run on a branch refuses" 1 $s "is not refs/tags/v1.2.3"
fresh; run_gate v1.2.3 "$B"; s=$?
check "gate: a run whose sha is not the tag's refuses" 1 $s "the run is on"
fresh; run_gate v1.2.3 "$C" refs/tags/v1.2.3 workflow_dispatch; s=$?
check "gate: a dispatch refuses" 1 $s "only on a published release"

fresh; run_images v1.2.3 "$C"; s=$?
check "images: a tag after the tested run promotes the digests that run recorded" 0 $s "tested=$B"
if ! { [ "$(grep -c "=$D\$" "$STATE/out")" -eq 9 ] && grep -qx 'run=101' "$STATE/out"; }; then
  failed=$((failed + 1)); echo "FAIL images: not nine recorded digests and the run id"
fi

fresh; printf '%s\n%s\n' "102 $D2" "101 $B" >"$STATE/runs"; run_images v1.2.3 "$C"; s=$?
check "images: a newer staging run after the tag is skipped" 0 $s "tested=$B"

fresh; echo "100 $A" >"$STATE/runs"; artifact 100 "$A"; run_images v1.2.3 "$C"; s=$?
check "images: api/ changed after the newest tested run refuses" 1 $s "api/ changed after the staging release"

fresh; : >"$STATE/runs"; run_images v1.2.3 "$C"; s=$?
check "images: no successful staging run refuses" 1 $s "no successful staging release"

fresh; printf '%s\n%s\n' "102 $B" "101 $B" >"$STATE/runs"; run_images v1.2.3 "$C"; s=$?
check "images: the newest tested run without recorded digests refuses, no older run stands in" 1 $s "staging run 102 (${B::12}) recorded no digests"

fresh; artifact 101 "$A"; run_images v1.2.3 "$C"; s=$?
check "images: digests recorded for another commit refuse" 1 $s "recorded digests for '$A'"

fresh; grep -v '^commerce=' "$STATE/artifact-101/staging-digests.txt" >"$STATE/r" && mv "$STATE/r" "$STATE/artifact-101/staging-digests.txt"
run_images v1.2.3 "$C"; s=$?
check "images: a service staging recorded no digest for refuses" 1 $s "recorded no single digest for commerce"

fresh; echo "uploads=$OTHER" >>"$STATE/artifact-101/staging-digests.txt"; run_images v1.2.3 "$C"; s=$?
check "images: two recorded digests for one service refuse" 1 $s "recorded no single digest for uploads"

pairs() { for svc in $SERVICES_ALL; do printf '%s ' "$svc=${1:-$D}"; done; }
run_confirm() { env PATH="$work/bin:$PATH" "$confirm" "$B" "$@" >"$STATE/out" 2>&1; }
# shellcheck disable=SC2046 # one argument per service
{ fresh; run_confirm $(pairs); s=$?; }
check "confirm: tags that still hold the digests staging ran pass" 0 $s "confirmed 9 tags"

# shellcheck disable=SC2046 # one argument per service
{ fresh; run_confirm $(pairs) "live-provider=$D"; s=$?; }
check "confirm: live-provider is checked against the common image it runs" 0 $s "live-provider: docker.io/cuesoft/apparule-api-common"
# shellcheck disable=SC2046 # one argument per service
{ fresh; echo "docker.io/cuesoft/apparule-api-uploads:${B::12} $OTHER" >>"$STATE/registry"; run_confirm $(pairs); s=$?; }
check "confirm: a tag moved after the staging run refuses" 1 $s "now resolves to $OTHER, not $D"
# shellcheck disable=SC2046 # one argument per service
{ fresh; grep -v apparule-api-commerce "$STATE/registry" >"$STATE/r" && mv "$STATE/r" "$STATE/registry"; run_confirm $(pairs); s=$?; }
check "confirm: a tag that no longer resolves refuses" 1 $s "apparule-api-commerce:${B::12} no longer resolves"

# A service and its newest revision; overrides as jq assignments.
service() {
  local name=$1 svc_jq=${2:-.} rev_jq=${3:-.}
  jq -n --arg r "$name-00002-abc" \
    '{metadata:{annotations:{}}, status:{latestReadyRevisionName:$r, latestCreatedRevisionName:$r, traffic:[{revisionName:$r, percent:100, latestRevision:true}]}}' |
    jq "$svc_jq" >"$STATE/svc-$name.json"
  jq -n --arg img "$AR/$name@$D" --arg sha "$B" \
    '{metadata:{annotations:{"autoscaling.knative.dev/minScale":"0"}}, spec:{containers:[{image:$img, env:[{name:"DD_VERSION", value:"v1.2.3"}, {name:"DD_GIT_COMMIT_SHA", value:$sha}]}]}, status:{imageDigest:$img}}' |
    jq "$rev_jq" >"$STATE/rev-$name-00002-abc.json"
}
run_verify() { env PATH="$work/bin:$PATH" "$verify" apparule-website us-central1 v1.2.3 "$@" >"$STATE/out" 2>&1; }
# The registry serves <ref> as an image index whose linux/amd64 image is <amd64 digest> and whose attestation is <other digest>.
index() {
  echo "$1 $(jq -nc --arg a "$2" --arg t "$3" \
    '{mediaType:"application/vnd.oci.image.index.v1+json", manifests:[{digest:$a, platform:{architecture:"amd64", os:"linux"}}, {digest:$t, platform:{architecture:"unknown", os:"unknown"}}]}')" >>"$STATE/raw"
}
manifest() { echo "$1 $(jq -nc '{mediaType:"application/vnd.oci.image.manifest.v1+json", layers:[]}')" >>"$STATE/raw"; }

fresh; service apparule-api-common; service apparule-api-uploads
run_verify apparule-api-common "$AR/apparule-api-common@$D" apparule-api-uploads "$AR/apparule-api-uploads@$D"; s=$?
check "verify: Ready, all traffic, the digest and the version pass" 0 $s "verified 2 services at v1.2.3"

fresh; service apparule-api-common '.status.latestCreatedRevisionName = "apparule-api-common-00003-new"'
run_verify apparule-api-common "$AR/apparule-api-common@$D"; s=$?
check "verify: a newest revision that is not Ready fails" 1 $s "is not Ready"

fresh; service apparule-api-common '.status.traffic = [{revisionName:"apparule-api-common-00001-old", percent:100}]'
run_verify apparule-api-common "$AR/apparule-api-common@$D"; s=$?
check "verify: traffic pinned to an older revision fails" 1 $s "takes 0% of traffic"

fresh; service apparule-api-common; manifest "$AR/apparule-api-common@$OTHER"
run_verify apparule-api-common "$AR/apparule-api-common@$OTHER"; s=$?
check "verify: a revision on another digest fails" 1 $s "not $OTHER or its linux/amd64 image"

fresh; service apparule-api-common; index "$AR/apparule-api-common@$INDEX" "$D" "$ATTESTATION"
run_verify apparule-api-common "$AR/apparule-api-common@$INDEX"; s=$?
check "verify: a revision on the index's linux/amd64 image passes" 0 $s "verified 1 services at v1.2.3"

fresh; service apparule-api-common; index "$AR/apparule-api-common@$INDEX" "$OTHER" "$D"
run_verify apparule-api-common "$AR/apparule-api-common@$INDEX"; s=$?
check "verify: a revision on an image the index does not run on linux/amd64 fails" 1 $s "not $INDEX or its linux/amd64 image"

fresh; service apparule-api-common
run_verify apparule-api-common "$AR/apparule-api-common@$INDEX"; s=$?
check "verify: another digest the registry does not serve fails" 1 $s "cannot be read"

fresh; service apparule-api-common
echo "$AR/apparule-api-common@$INDEX $(jq -nc --arg d "$D" '{manifests:[{digest:$d, platform:{architecture:"arm64", os:"linux"}}]}')" >>"$STATE/raw"
run_verify apparule-api-common "$AR/apparule-api-common@$INDEX"; s=$?
check "verify: an index without a linux/amd64 image fails" 1 $s "has no linux/amd64 image for Cloud Run"

fresh; service apparule-api-common . '.spec.containers[0].env = [{name:"DD_VERSION", value:"sha-1234567"}]'
run_verify apparule-api-common "$AR/apparule-api-common@$D"; s=$?
check "verify: a revision with another DD_VERSION fails" 1 $s "has DD_VERSION 'sha-1234567'"

fresh; service apparule-api-moderation . '.metadata.annotations["autoscaling.knative.dev/minScale"] = "1"'
run_verify apparule-api-moderation "$AR/apparule-api-moderation@$D"; s=$?
check "verify: a warm minimum instance fails (C50)" 1 $s "not 0"

fresh; service apparule-api-common '.metadata.annotations["run.googleapis.com/minScale"] = "1"'
run_verify apparule-api-common "$AR/apparule-api-common@$D"; s=$?
check "verify: a service-level minimum instance fails (C50)" 1 $s "not 0"

fresh; service apparule-api-live-provider . '.metadata.annotations["autoscaling.knative.dev/minScale"] = "1"'
run_verify apparule-api-live-provider "$AR/apparule-api-live-provider@$D"; s=$?
check "verify: a warm service not named in WARM_SERVICES fails" 1 $s "not 0"
WARM_SERVICES="apparule-api-live-provider" run_verify apparule-api-live-provider "$AR/apparule-api-live-provider@$D"; s=$?
check "verify: a service named in WARM_SERVICES may keep its instance" 0 $s "warm by design"

# Every service is required: media, realtime, live-provider and tryon are refused when the record lacks them, never left out.
for svc in media realtime live-provider tryon; do
  fresh; grep -v "^${svc}=" "$STATE/artifact-101/staging-digests.txt" >"$STATE/r" && mv "$STATE/r" "$STATE/artifact-101/staging-digests.txt"
  run_images v1.2.3 "$C"; s=$?
  check "images: a record without $svc refuses, it is not left out" 1 $s "recorded no single digest for $svc"
done
fresh; printf 'unstaged=media tryon\n' >>"$STATE/artifact-101/staging-digests.txt"; run_images v1.2.3 "$C"; s=$?
check "images: a service staging never ran is promoted with a warning" 0 $s "media: staging has no such service; promoting the image built at ${B::12}"
[ "$(grep -c "^media=$D\$" "$STATE/out")" -eq 1 ] || { failed=$((failed + 1)); echo "FAIL images: the unstaged media digest is not printed"; }
grep -q "realtime: staging has no such service" "$STATE/out" && { failed=$((failed + 1)); echo "FAIL images: a staged service is called unstaged"; }
fresh; echo "media=$OTHER" >>"$STATE/artifact-101/staging-digests.txt"; echo "media=$D" >>"$STATE/artifact-101/staging-digests.txt"; run_images v1.2.3 "$C"; s=$?
check "images: two recorded digests for an optional service refuse" 1 $s "recorded no single digest for media"
fresh; printf '%s\n' '[{"databaseId":102,"headSha":"'"$B"'","createdAt":"2026-01-02T00:00:00Z"}]' >"$STATE/manual"; : >"$STATE/runs"
mkdir -p "$STATE/artifact-102"; cp "$STATE/artifact-101/staging-digests.txt" "$STATE/artifact-102/"
run_images v1.2.3 "$C"; s=$?
check "images: a manual staging run on main counts as the tested run" 0 $s "run=102"

fresh; run_verify apparule-api-common; s=$?
check "verify: a service without an image is a usage error" 2 $s "usage"

run_record() { env PATH="$work/bin:$PATH" "$record" sandbox-e306a us-central1 "$B" "$@" >"$STATE/out" 2>&1; }
fresh; service apparule-api-common; service apparule-api-uploads
run_record apparule-api-common "$AR/apparule-api-common@$D" apparule-api-uploads "$AR/apparule-api-uploads@$D"; s=$?
check "record: Ready revisions on the digests and the commit print the record" 0 $s "commit=$B"
[ "$(grep -cE "^(common|uploads)=$D\$" "$STATE/out")" -eq 2 ] || { failed=$((failed + 1)); echo "FAIL record: not two service lines"; }
fresh; service apparule-api-common
run_record apparule-api-common "$AR/apparule-api-common@$D" built:apparule-api-media "$AR/apparule-api-media@$OTHER" built:apparule-api-tryon "$AR/apparule-api-tryon@$OTHER"; s=$?
check "record: a service this project does not run is recorded as built, with no revision read" 0 $s "unstaged=media tryon"
[ "$(grep -cE "^(media|tryon)=$OTHER\$" "$STATE/out")" -eq 2 ] || { failed=$((failed + 1)); echo "FAIL record: the built digests are not recorded"; }
fresh; service apparule-api-common
run_record apparule-api-common "$AR/apparule-api-common@$D" built:apparule-api-media "$AR/apparule-api-media@"; s=$?
check "record: a built service with no digest fails" 1 $s "is not sha256"
fresh; service apparule-api-common
run_record apparule-api-common "$AR/apparule-api-common@$D"; s=$?
grep -q '^unstaged=' "$STATE/out" && { failed=$((failed + 1)); echo "FAIL record: a record with every service staged lists an unstaged line"; }
fresh; service apparule-api-common; manifest "$AR/apparule-api-common@$OTHER"
run_record apparule-api-common "$AR/apparule-api-common@$OTHER"; s=$?
check "record: a revision on another digest fails" 1 $s "not $OTHER or its linux/amd64 image"
fresh; service apparule-api-common; index "$AR/apparule-api-common@$INDEX" "$D" "$ATTESTATION"
run_record apparule-api-common "$AR/apparule-api-common@$INDEX"; s=$?
check "record: a revision on the index's linux/amd64 image records the index" 0 $s "common=$INDEX"
fresh; service apparule-api-common; index "$AR/apparule-api-common@$INDEX" "$OTHER" "$D"
run_record apparule-api-common "$AR/apparule-api-common@$INDEX"; s=$?
check "record: a revision on an image the index does not run on linux/amd64 fails" 1 $s "not $INDEX or its linux/amd64 image"
fresh; service apparule-api-common
run_record apparule-api-common "$AR/apparule-api-common@$INDEX"; s=$?
check "record: another digest the registry does not serve fails" 1 $s "cannot be read"
fresh; service apparule-api-common . '.spec.containers[0].env[1].value = "'"$A"'"'
run_record apparule-api-common "$AR/apparule-api-common@$D"; s=$?
check "record: a revision deployed from another commit fails" 1 $s "was deployed from '$A'"

run_target() {
  env GITHUB_EVENT_NAME="$1" GITHUB_REF="$2" "$target" "$3" "$4" apparule-website "${5-apparule-website}" "${6-apparule-website}" \
    >"$STATE/out" 2>&1
}
fresh; run_target release refs/tags/v1.2.3 v1.2.3 apparule-website; s=$?
check "target: a release tag aimed at apparule-website passes" 0 $s "release v1.2.3 deploys to apparule-website"
fresh; run_target push refs/heads/main v1.2.3 apparule-website; s=$?
check "target: a push refuses" 1 $s "only on a published release"
fresh; run_target workflow_dispatch refs/tags/v1.2.3 v1.2.3 apparule-website; s=$?
check "target: a dispatch refuses" 1 $s "only on a published release"
fresh; run_target release refs/tags/v1.2.3 v1.2.3 sandbox-e306a; s=$?
check "target: the staging project refuses" 1 $s "is not the production project"
fresh; run_target release refs/heads/main v1.2.3 apparule-website; s=$?
check "target: a release whose ref is not its tag refuses" 1 $s "is not refs/tags/v1.2.3"
fresh; run_target release refs/tags/v1.2.3 v1.2.3 apparule-website apparule-website ""; s=$?
check "target: no FIREBASE_APPHOSTING_BACKEND_ID refuses before any deploy" 1 $s "no FIREBASE_APPHOSTING_BACKEND_ID variable"
fresh; run_target release refs/tags/v1.2.3 v1.2.3 apparule-website ""; s=$?
check "target: no FIREBASE_PROJECT_ID refuses before any deploy" 1 $s "no FIREBASE_PROJECT_ID variable"
fresh; run_target release refs/tags/v1.2.3 v1.2.3 apparule-website sandbox-e306a; s=$?
check "target: a web project other than production refuses" 1 $s "FIREBASE_PROJECT_ID 'sandbox-e306a' is not the production project"

# The production backend, its rollouts (newest of the release commit C), their builds and the traffic.
BACKEND=projects/apparule-website/locations/us-central1/backends/apparule-website
RUNTIME=firebase-app-hosting-compute@apparule-website.iam.gserviceaccount.com
web_state() {
  jq -n --arg n "$BACKEND" --arg a "$RUNTIME" '{backends:[{name:$n, uri:"apparule-website--apparule-website.us-central1.hosted.app", serviceAccount:$a}]}' >"$STATE/backends.json"
  jq -n '{permissions:["iam.serviceAccounts.actAs"]}' >"$STATE/actas.json"
  jq -n '{permissions:["firebaseapphosting.backends.list","firebaseapphosting.rollouts.create","firebaseapphosting.rollouts.list","firebaseapphosting.builds.get","firebaseapphosting.traffic.get","serviceusage.services.get","developerconnect.gitRepositoryLinks.get","developerconnect.gitRepositoryLinks.fetchReadToken"]}' >"$STATE/perms.json"
  jq -n --arg n "$BACKEND" '{rollouts:[
      {name:($n + "/rollouts/r1"), build:($n + "/builds/b1"), state:"SUCCEEDED", createTime:"2026-12-08T10:00:00Z"},
      {name:($n + "/rollouts/r2"), build:($n + "/builds/b2"), state:"SUCCEEDED", createTime:"2026-12-08T11:00:00Z"}]}' >"$STATE/rollouts.json"
  jq -n --arg h "$B" '{source:{codebase:{hash:$h}}}' >"$STATE/build-b1.json"
  jq -n --arg h "$C" '{source:{codebase:{hash:$h}}}' >"$STATE/build-b2.json"
  jq -n '{current:{splits:[{build:"projects/413934040673/locations/us-central1/backends/apparule-website/builds/b2", percent:100}]}}' >"$STATE/traffic.json"
}
run_web() { env PATH="$work/bin:$PATH" "$web" "$@" >"$STATE/out" 2>&1; }

fresh; web_state; run_web preflight apparule-website apparule-website apparule-website; s=$?
check "web preflight: variables, permissions, the backend and its account pass" 0 $s "the deployer may roll it out as $RUNTIME"
if ! { grep -qi '^header = "authorization' "$STATE/curl.config" && grep -q stub-access-token "$STATE/curl.config" &&
  ! grep -q stub-access-token "$STATE/curl.calls"; }; then
  failed=$((failed + 1)); echo "FAIL web preflight: the token is not passed on stdin only"
fi
fresh; web_state; jq '.permissions -= ["firebaseapphosting.rollouts.create"]' "$STATE/perms.json" >"$STATE/p" && mv "$STATE/p" "$STATE/perms.json"
run_web preflight apparule-website apparule-website apparule-website; s=$?
check "web preflight: a deployer without rollouts.create refuses" 1 $s "the deployer lacks firebaseapphosting.rollouts.create"
for permission in developerconnect.gitRepositoryLinks.fetchReadToken developerconnect.gitRepositoryLinks.get serviceusage.services.get; do
  fresh; web_state; jq --arg p "$permission" '.permissions -= [$p]' "$STATE/perms.json" >"$STATE/p" && mv "$STATE/p" "$STATE/perms.json"
  run_web preflight apparule-website apparule-website apparule-website; s=$?
  check "web preflight: a deployer without $permission refuses" 1 $s "the deployer lacks $permission"
done
fresh; web_state; echo '{}' >"$STATE/actas.json"
run_web preflight apparule-website apparule-website apparule-website; s=$?
check "web preflight: a deployer that may not act as the backend's account refuses" 1 $s "the deployer lacks iam.serviceAccounts.actAs on $RUNTIME"
fresh; web_state; jq 'del(.backends[0].serviceAccount)' "$STATE/backends.json" >"$STATE/b" && mv "$STATE/b" "$STATE/backends.json"
run_web preflight apparule-website apparule-website apparule-website; s=$?
check "web preflight: a backend that names no account refuses" 1 $s "names no account it runs as"
fresh; web_state; run_web preflight apparule-website apparule-website ""; s=$?
check "web preflight: no FIREBASE_APPHOSTING_BACKEND_ID refuses" 1 $s "no FIREBASE_APPHOSTING_BACKEND_ID variable"
fresh; web_state; run_web preflight apparule-website apparule-website apparule-web; s=$?
check "web preflight: a backend the project does not hold refuses" 1 $s "has no App Hosting backend apparule-web"

fresh; web_state; (cd "$STATE" && run_web rollout apparule-website apparule-website apparule-website "$C"); s=$?
check "web rollout: starts the rollout of the release commit" 0 $s "rollout output"
grep -qxF -- "--yes firebase-tools@15.32.1 apphosting:rollouts:create apparule-website --project apparule-website --git-commit $C --force" "$STATE/npx.calls" ||
  { failed=$((failed + 1)); echo "FAIL web rollout: npx was not called with the backend, project and commit"; }
fresh; web_state; echo 1 >"$STATE/npx.status"; (cd "$STATE" && run_web rollout apparule-website apparule-website apparule-website "$C"); s=$?
check "web rollout: a failed rollout fails the step" 1 $s "the App Hosting rollout of $C on apparule-website failed"
fresh; web_state; (cd "$STATE" && run_web rollout "" apparule-website apparule-website "$C"); s=$?
check "web rollout: no FIREBASE_PROJECT_ID refuses before rolling" 1 $s "no FIREBASE_PROJECT_ID variable"
[ ! -e "$STATE/npx.calls" ] || { failed=$((failed + 1)); echo "FAIL web rollout: rolled out without its variables"; }

fresh; web_state; run_web verify apparule-website apparule-website "$C"; s=$?
check "web verify: the release commit's rollout serves all traffic and the site answers" 0 $s "r2 SUCCEEDED on $C, b2 takes 100% of traffic"
fresh; web_state; jq '(.rollouts[] | select(.name | endswith("/r2")) | .state) = "FAILED"' "$STATE/rollouts.json" >"$STATE/r" && mv "$STATE/r" "$STATE/rollouts.json"
run_web verify apparule-website apparule-website "$C"; s=$?
check "web verify: a failed rollout of the commit refuses" 1 $s "is FAILED, not SUCCEEDED"
fresh; web_state; run_web verify apparule-website apparule-website "$D2"; s=$?
check "web verify: no rollout of the commit refuses" 1 $s "no recent rollout"
fresh; web_state; sed -i.bak 's#/builds/b2#/builds/b1#' "$STATE/traffic.json" && rm "$STATE/traffic.json.bak"
run_web verify apparule-website apparule-website "$C"; s=$?
check "web verify: traffic on an older build refuses" 1 $s "/builds/b2 takes 0% of"
fresh; web_state; touch "$STATE/site-down"; run_web verify apparule-website apparule-website "$C"; s=$?
check "web verify: a site that does not answer refuses" 1 $s "does not answer"

total=$((passed + failed))
echo "ran $total production release cases, $failed failed"
[ "$total" -gt 0 ] || exit 1
[ "$failed" -eq 0 ] || exit 3
