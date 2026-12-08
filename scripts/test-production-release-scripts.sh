#!/usr/bin/env bash
# Runs the production release scripts against a scratch git repository and stub gh, docker and gcloud.
# Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
images="$root/.github/scripts/production-release-images.sh"
verify="$root/.github/scripts/verify-cloud-run-release.sh"
target="$root/.github/scripts/assert-production-target.sh"
[ -x "$images" ] && [ -x "$verify" ] && [ -x "$target" ] || { echo "missing production release scripts" >&2; exit 1; }
for tool in jq git; do command -v "$tool" >/dev/null || { echo "$tool is required" >&2; exit 1; }; done
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

D=sha256:$(printf 'e%.0s' {1..64})
OTHER=sha256:$(printf 'f%.0s' {1..64})
AR=us-central1-docker.pkg.dev/apparule-website/cuesoft

mkdir -p "$work/bin"
# gh: prints $STATE/runs, the staging release run shas newest first.
cat >"$work/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STATE/gh.calls"
cat "$STATE/runs"
STUB
# docker: "<ref> <digest>" lines in $STATE/registry.
cat >"$work/bin/docker" <<'STUB'
#!/usr/bin/env bash
ref=$4
digest=$(awk -v r="$ref" '$1 == r { d = $2 } END { print d }' "$STATE/registry")
[ -n "$digest" ] || { echo "$ref: not found" >&2; exit 1; }
printf '{"digest":"%s"}\n' "$digest"
STUB
# gcloud: services describe <name> reads $STATE/svc-<name>.json, revisions describe <rev> reads $STATE/rev-<rev>.json.
cat >"$work/bin/gcloud" <<'STUB'
#!/usr/bin/env bash
case "$2 $3" in
  "services describe") cat "$STATE/svc-$4.json" ;;
  "revisions describe") cat "$STATE/rev-$4.json" ;;
  *) exit 2 ;;
esac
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
fresh() {
  STATE=$(mktemp -d "$work/case.XXXX"); export STATE
  : >"$STATE/registry"
  for svc in common moderation uploads segmentation commerce; do
    echo "docker.io/cuesoft/apparule-api-$svc:${B::12} $D" >>"$STATE/registry"
  done
  echo "$B" >"$STATE/runs"
}
run_images() {
  local tag=$1 sha=$2 ref=${3:-refs/tags/$1}
  (cd "$repo" && env PATH="$work/bin:$PATH" GITHUB_REF="$ref" GITHUB_SHA="$sha" REPO=cuesoftinc/apparule GH_TOKEN=x \
    "$images" "$tag") >"$STATE/out" 2>&1
}

fresh; run_images v1.2.3 "$C"; s=$?
check "images: a tag on main after the tested run promotes its five digests" 0 $s "tested=$B"
[ "$(grep -c "=$D\$" "$STATE/out")" -eq 5 ] || { failed=$((failed + 1)); echo "FAIL images: not five service digests"; }

fresh; printf '%s\n%s\n' "$D2" "$B" >"$STATE/runs"; run_images v1.2.3 "$C"; s=$?
check "images: a newer staging run after the tag is skipped" 0 $s "tested=$B"

fresh; echo "$A" >"$STATE/runs"; run_images v1.2.3 "$C"; s=$?
check "images: api/ changed after the newest tested run refuses" 1 $s "api/ changed after the staging release"

fresh; : >"$STATE/runs"; run_images v1.2.3 "$C"; s=$?
check "images: no successful staging run refuses" 1 $s "no successful staging release"

fresh; run_images v9.9.9 "$S"; s=$?
check "images: a tag off main refuses" 1 $s "is not a commit of main"

fresh; run_images v1.2 "$C"; s=$?
check "images: a tag that is not vX.Y.Z refuses" 1 $s "is not vX.Y.Z"

fresh; run_images v1.2.3 "$C" refs/heads/main; s=$?
check "images: a run on a branch refuses" 1 $s "is not refs/tags/v1.2.3"

fresh; run_images v1.2.3 "$B"; s=$?
check "images: a run whose sha is not the tag's refuses" 1 $s "the run is on"

fresh; grep -v apparule-api-commerce "$STATE/registry" >"$STATE/r" && mv "$STATE/r" "$STATE/registry"; run_images v1.2.3 "$C"; s=$?
check "images: a service without an image at the tested sha refuses" 1 $s "no digest for docker.io/cuesoft/apparule-api-commerce"

# A service and its newest revision; overrides as jq assignments.
service() {
  local name=$1 svc_jq=${2:-.} rev_jq=${3:-.}
  jq -n --arg r "$name-00002-abc" \
    '{metadata:{annotations:{}}, status:{latestReadyRevisionName:$r, latestCreatedRevisionName:$r, traffic:[{revisionName:$r, percent:100, latestRevision:true}]}}' |
    jq "$svc_jq" >"$STATE/svc-$name.json"
  jq -n --arg img "$AR/$name@$D" \
    '{metadata:{annotations:{"autoscaling.knative.dev/minScale":"0"}}, spec:{containers:[{image:$img, env:[{name:"DD_VERSION", value:"v1.2.3"}]}]}, status:{imageDigest:$img}}' |
    jq "$rev_jq" >"$STATE/rev-$name-00002-abc.json"
}
run_verify() { env PATH="$work/bin:$PATH" "$verify" apparule-website us-central1 v1.2.3 "$@" >"$STATE/out" 2>&1; }

fresh; service apparule-api-common; service apparule-api-uploads
run_verify apparule-api-common "$AR/apparule-api-common@$D" apparule-api-uploads "$AR/apparule-api-uploads@$D"; s=$?
check "verify: Ready, all traffic, the digest and the version pass" 0 $s "verified 2 services at v1.2.3"

fresh; service apparule-api-common '.status.latestCreatedRevisionName = "apparule-api-common-00003-new"'
run_verify apparule-api-common "$AR/apparule-api-common@$D"; s=$?
check "verify: a newest revision that is not Ready fails" 1 $s "is not Ready"

fresh; service apparule-api-common '.status.traffic = [{revisionName:"apparule-api-common-00001-old", percent:100}]'
run_verify apparule-api-common "$AR/apparule-api-common@$D"; s=$?
check "verify: traffic pinned to an older revision fails" 1 $s "takes 0% of traffic"

fresh; service apparule-api-common
run_verify apparule-api-common "$AR/apparule-api-common@$OTHER"; s=$?
check "verify: a revision on another digest fails" 1 $s "not $OTHER"

fresh; service apparule-api-common . '.spec.containers[0].env = [{name:"DD_VERSION", value:"sha-1234567"}]'
run_verify apparule-api-common "$AR/apparule-api-common@$D"; s=$?
check "verify: a revision with another DD_VERSION fails" 1 $s "has DD_VERSION 'sha-1234567'"

fresh; service apparule-api-moderation . '.metadata.annotations["autoscaling.knative.dev/minScale"] = "1"'
run_verify apparule-api-moderation "$AR/apparule-api-moderation@$D"; s=$?
check "verify: a warm minimum instance fails (C50)" 1 $s "not 0"

fresh; service apparule-api-common '.metadata.annotations["run.googleapis.com/minScale"] = "1"'
run_verify apparule-api-common "$AR/apparule-api-common@$D"; s=$?
check "verify: a service-level minimum instance fails (C50)" 1 $s "not 0"

fresh; run_verify apparule-api-common; s=$?
check "verify: a service without an image is a usage error" 2 $s "usage"

run_target() { env GITHUB_EVENT_NAME="$1" GITHUB_REF="$2" "$target" "$3" "$4" apparule-website >"$STATE/out" 2>&1; }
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

total=$((passed + failed))
echo "ran $total production release cases, $failed failed"
[ "$total" -gt 0 ] || exit 1
[ "$failed" -eq 0 ] || exit 3
