#!/usr/bin/env bash
# Runs .github/scripts/copy-to-artifact-registry.sh, copy-to-docker-hub.sh, deploy-with-retry.sh, deploy-if-exists.sh and deploy-tryon-jobs.sh
# against stub docker, gcloud and sleep.
# Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
copy="$root/.github/scripts/copy-to-artifact-registry.sh"
hub="$root/.github/scripts/copy-to-docker-hub.sh"
retry="$root/.github/scripts/deploy-with-retry.sh"
exists="$root/.github/scripts/deploy-if-exists.sh"
[ -x "$copy" ] && [ -x "$hub" ] && [ -x "$retry" ] && [ -x "$exists" ] && [ -x "$root/.github/scripts/deploy-tryon-jobs.sh" ] || { echo "missing deploy scripts" >&2; exit 1; }
command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

D1=sha256:$(printf 'a%.0s' {1..64})
D2=sha256:$(printf 'b%.0s' {1..64})
CHILD=sha256:$(printf 'c%.0s' {1..64})
OTHER=sha256:$(printf 'd%.0s' {1..64})
AR=us-central1-docker.pkg.dev/sandbox-e306a/cuesoft
NOT_FOUND="ERROR: (gcloud.run.services.update) Image 'mirror.gcr.io/cuesoft/apparule-api-common@sha256:c5caa130b463955cbc1a11696c996bfb55b53eb6a0c41f5998c607ac06eef896' not found."
IMPORT="ERROR: (gcloud.run.services.update) Container import failed."
QUOTA="ERROR: (gcloud.run.services.update) Quota exceeded for total allowable CPU per project per region."

mkdir -p "$work/bin"
# docker: a registry held in $STATE/registry as "<ref> <digest>" lines.
cat >"$work/bin/docker" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STATE/docker.calls"
[ "$1 $2" = "buildx imagetools" ] || exit 2
op=$3
shift 3
case "$op" in
  create)
    tag=$2 src=${*: -1}
    left=$(cat "$STATE/create.failures" 2>/dev/null || echo 0)
    if [ "$left" -gt 0 ]; then echo $((left - 1)) >"$STATE/create.failures"; echo "push failed" >&2; exit 1; fi
    digest=${FAKE_COPY_DIGEST:-${src#*@}}
    repo=${tag%:*}
    printf '%s %s\n%s@%s %s\n%s@%s %s\n' "$tag" "$digest" "$repo" "$digest" "$digest" "$repo" "$FAKE_CHILD" "$FAKE_CHILD" >>"$STATE/registry"
    ;;
  inspect)
    ref=$1
    digest=$(awk -v r="$ref" '$1 == r { d = $2 } END { print d }' "$STATE/registry" 2>/dev/null)
    [ -n "$digest" ] || { echo "$ref: not found" >&2; exit 1; }
    if [ "${2:-}" = "--raw" ]; then
      printf '{"mediaType":"application/vnd.oci.image.index.v1+json","manifests":[{"digest":"%s","platform":{"os":"%s","architecture":"amd64"}},{"digest":"%s","platform":{"os":"unknown","architecture":"unknown"}}]}\n' "$FAKE_CHILD" "${FAKE_OS:-linux}" "$OTHER"
    else
      printf '{"digest":"%s"}\n' "$digest"
    fi
    ;;
  *) exit 2 ;;
esac
STUB
# fakecmd: prints and exits with the next "<status>|<output>" line of $STATE/script.
cat >"$work/bin/fakecmd" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STATE/cmd.calls"
line=$(head -n 1 "$STATE/script")
tail -n +2 "$STATE/script" >"$STATE/script.next" && mv "$STATE/script.next" "$STATE/script"
echo "${line#*|}" >&2
exit "${line%%|*}"
STUB
cat >"$work/bin/sleep" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STATE/sleep.calls"
STUB
# gcloud: run services describe exits and prints "<status>|<message>" from $STATE/describe.
cat >"$work/bin/gcloud" <<'STUB'
#!/usr/bin/env bash
if [ "$1 $2" = "builds submit" ]; then
  # A Cloud Build copy: each gcrane cp step puts the destination tag in the registry, as the real build would.
  echo "$*" >>"$STATE/build.calls"
  while [ "$#" -gt 0 ]; do [ "$1" = --config ] && config=$2; shift; done
  cp "$config" "$STATE/build.config"
  if [ "$(cat "$STATE/build.status" 2>/dev/null || echo SUCCESS)" = SUCCESS ]; then
    jq -r '.steps[] | .args[1] + " " + .args[2]' "$config" | while read -r src dst; do
      digest=${src#*@}; repo=${dst%:*}
      printf '%s %s\n%s@%s %s\n%s@%s %s\n' "$dst" "$digest" "$repo" "$digest" "$digest" "$repo" "$FAKE_CHILD" "$FAKE_CHILD" >>"$STATE/registry"
    done
  fi
  echo 1234-abcd
  exit 0
fi
if [ "$1 $2" = "builds describe" ]; then
  case "$*" in *logUrl*) echo "https://console.cloud.google.com/cloud-build/builds/1234-abcd" ;; *) cat "$STATE/build.status" 2>/dev/null || echo SUCCESS ;; esac
  exit 0
fi
[ "$1 $2 $3" = "run services describe" ] || exit 2
echo "$*" >>"$STATE/describe.calls"
line=$(cat "$STATE/describe")
echo "${line#*|}" >&2
exit "${line%%|*}"
STUB
chmod +x "$work/bin/"*

passed=0
failed=0
count() { [ -f "$STATE/$1" ] && wc -l <"$STATE/$1" | tr -d ' ' || echo 0; }
expect() {
  local name=$1 want_status=$2 got_status=$3 want_calls=$4 got_calls=$5 want_text=$6
  if [ "$got_status" -eq "$want_status" ] && [ "$got_calls" -eq "$want_calls" ] && grep -qF -- "$want_text" "$STATE/out"; then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name: exit $got_status (want $want_status), calls $got_calls (want $want_calls), output:"; sed 's/^/     /' "$STATE/out"
  fi
}
fresh() { STATE=$(mktemp -d "$work/case.XXXX"); export STATE; : >"$STATE/registry"; }
run_copy() { env PATH="$work/bin:$PATH" OTHER="$OTHER" FAKE_CHILD="$CHILD" GITHUB_STEP_SUMMARY= SOURCE_PREFIX=us-central1-docker.pkg.dev/stage/cuesoft "$@" >"$STATE/out" 2>&1; }
run_retry() { env PATH="$work/bin:$PATH" "$retry" fakecmd run services update >"$STATE/out" 2>&1; }

fresh; run_copy "$copy" sha-b441072 "$AR/apparule-api-common@$D1" "$AR/apparule-api-uploads@$D2"; s=$?
expect "copy: both digests copied and verified" 0 $s 2 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "verified 2 of 2 images"
grep -qx "$AR/apparule-api-common:sha-b441072-aaaaaaaaaaaa $D1" "$STATE/registry" || { failed=$((failed + 1)); echo "FAIL copy: tag is not <prefix>-<digest12>"; }

fresh
printf '%s\n' "$AR/apparule-api-common:sha-b441072-aaaaaaaaaaaa $D1" "$AR/apparule-api-common@$D1 $D1" "$AR/apparule-api-common@$CHILD $CHILD" >>"$STATE/registry"
run_copy "$copy" sha-b441072 "$AR/apparule-api-common@$D1"; s=$?
expect "copy: a re-run finds the immutable tag in place and pushes nothing" 0 $s 0 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "already holds $D1"

fresh; echo 2 >"$STATE/create.failures"; run_copy "$copy" sha-b441072 "$AR/apparule-api-common@$D1"; s=$?
expect "copy: two failed pushes are retried, the third lands" 0 $s 3 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "verified 1 of 1 images"

fresh; echo 9 >"$STATE/create.failures"; run_copy "$copy" sha-b441072 "$AR/apparule-api-common@$D1"; s=$?
expect "copy: three failed pushes stop the release before any deploy" 1 $s 3 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "failed"

fresh; run_copy env FAKE_COPY_DIGEST="$OTHER" "$copy" sha-b441072 "$AR/apparule-api-common@$D1"; s=$?
expect "copy: a registry that does not serve the built digest fails" 1 $s 1 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "not the built digest"

fresh; run_copy env FAKE_OS=windows "$copy" sha-b441072 "$AR/apparule-api-common@$D1"; s=$?
expect "copy: an index without linux/amd64 fails" 1 $s 1 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "no linux/amd64 image"

CB="env COPY_VIA=cloud-build CLOUD_BUILD_PROJECT=apparule-website CLOUD_BUILD_SERVICE_ACCOUNT=apparule-image-copy@apparule-website.iam.gserviceaccount.com COPY_POLL_SECONDS=0"
fresh; run_copy $CB "$copy" v1.2.3 "$AR/apparule-api-common@$D1" "$AR/apparule-api-uploads@$D2" "$AR/apparule-api-common@$D1"; s=$?
expect "cloud build: the digests are copied by one build, one step each, and nothing goes through the runner" 0 $s 1 "$(count build.calls)" "verified 3 of 3 images"
[ "$(jq '.steps | length' "$STATE/build.config")" = 2 ] && [ "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" = 0 ] || { failed=$((failed + 1)); echo "FAIL cloud build: want 2 steps (common and live-provider are one image) and no runner copy"; }
[ "$(jq -r '.serviceAccount' "$STATE/build.config")" = projects/apparule-website/serviceAccounts/apparule-image-copy@apparule-website.iam.gserviceaccount.com ] || { failed=$((failed + 1)); echo "FAIL cloud build: runs as the wrong account"; }
grep -q -- "--region us-central1 --project apparule-website" "$STATE/build.calls" || { failed=$((failed + 1)); echo "FAIL cloud build: not submitted to us-central1 of the production project"; }

fresh
printf '%s\n' "$AR/apparule-api-common:v1.2.3-aaaaaaaaaaaa $D1" "$AR/apparule-api-common@$D1 $D1" "$AR/apparule-api-common@$CHILD $CHILD" >>"$STATE/registry"
run_copy $CB "$copy" v1.2.3 "$AR/apparule-api-common@$D1"; s=$?
expect "cloud build: a tag already in place submits no build" 0 $s 0 "$(count build.calls)" "already holds $D1"

fresh; echo FAILURE >"$STATE/build.status"; run_copy $CB COPY_RETRY_DELAY=0 "$copy" v1.2.3 "$AR/apparule-api-common@$D1"; s=$?
expect "cloud build: a build that fails is retried, then stops the release without a copy through the runner" 1 $s 3 "$(count build.calls)" "the Cloud Build copy of the tested images failed"
[ "$(grep -c '^buildx imagetools create' "$STATE/docker.calls" 2>/dev/null || true)" = 0 ] || { failed=$((failed + 1)); echo "FAIL cloud build: fell back to a copy through the runner"; }

fresh; run_copy env COPY_VIA=cloud-build "$copy" v1.2.3 "$AR/apparule-api-common@$D1"; s=$?
expect "cloud build: no project names where the build runs" 1 $s 0 "$(count build.calls)" "CLOUD_BUILD_PROJECT"

fresh; run_copy "$copy" sha-b441072 "$AR/apparule-api-common:latest"; s=$?
expect "copy: a reference without a digest fails" 1 $s 0 "$(count docker.calls)" "is not <image>@sha256:<digest>"

fresh; run_copy "$copy" sha-b441072; s=$?
expect "copy: no images fails" 1 $s 0 "$(count docker.calls)" "no images to copy"

fresh; run_copy env SOURCE_PREFIX= "$copy" sha-b441072 "$AR/apparule-api-common@$D1"; s=$?
expect "copy: no source registry fails before any call" 1 $s 0 "$(count docker.calls)" "SOURCE_PREFIX names no registry"

fresh
printf '%s\n' "$AR/apparule-api-common@$D1 $D1" "$AR/apparule-api-common@$CHILD $CHILD" >>"$STATE/registry"
run_copy env SOURCE_PREFIX= VERIFY_ONLY=1 "$copy" sha-b441072 "$AR/apparule-api-common@$D1"; s=$?
expect "verify only: an image already in the registry is proven and nothing is pushed" 0 $s 0 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "verified 1 of 1 images"

fresh; run_copy env SOURCE_PREFIX= VERIFY_ONLY=1 "$copy" sha-b441072 "$AR/apparule-api-common@$D1"; s=$?
expect "verify only: an image the registry does not serve fails and nothing is pushed" 1 $s 0 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "not the built digest"

run_hub() { env PATH="$work/bin:$PATH" REGISTRY="$AR" HUB_RETRY_DELAY=0 GITHUB_STEP_SUMMARY= "$@" >"$STATE/out" 2>&1; }
HUB=docker.io/cuesoft
fresh; run_hub "$hub" b441072aaaaa "apparule-api-common@$D1" "apparule-web@$D2"; s=$?
expect "hub: images Docker Hub lacks are copied from Artifact Registry with their sha and latest tags" 0 $s 2 "$(grep -c '^buildx imagetools create --tag docker.io/cuesoft/.*:b441072aaaaa --tag docker.io/cuesoft/.*:latest '"$AR"'/' "$STATE/docker.calls")" "tagged 2 of 2 images on Docker Hub, 0 failed"

fresh; printf '%s\n' "$HUB/apparule-api-common@$D1 $D1" "$HUB/apparule-web@$D2 $D2" >>"$STATE/registry"
run_hub "$hub" b441072aaaaa "apparule-api-common@$D1" "apparule-web@$D2"; s=$?
expect "hub: images Docker Hub serves by digest are tagged inside Docker Hub, with nothing read from Artifact Registry" 0 $s 2 "$(grep -c '^buildx imagetools create --tag docker.io/cuesoft/.*:b441072aaaaa --tag docker.io/cuesoft/.*:latest docker.io/cuesoft/' "$STATE/docker.calls")" "tagged 2 of 2 images on Docker Hub, 0 failed"
expect "hub: no Artifact Registry source is used when Docker Hub holds the digest" 0 $s 0 "$(grep -c "$AR" "$STATE/docker.calls" || true)" "(from hub)"

fresh; printf '%s\n' "$HUB/apparule-api-common@$D1 $D1" "$HUB/apparule-api-common:b441072aaaaa $D1" "$HUB/apparule-api-common:latest $D1" >>"$STATE/registry"
run_hub "$hub" b441072aaaaa "apparule-api-common@$D1"; s=$?
expect "hub: an image already tagged sha and latest with the digest is left alone" 0 $s 0 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "already hold"

fresh; echo 2 >"$STATE/create.failures"; run_hub "$hub" b441072aaaaa "apparule-api-common@$D1"; s=$?
expect "hub: a rate limited copy is retried until it lands" 0 $s 3 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "tagged 1 of 1 images on Docker Hub, 0 failed"

fresh; echo 99 >"$STATE/create.failures"; run_hub env HUB_ATTEMPTS=2 "$hub" b441072aaaaa "apparule-api-common@$D1"; s=$?
expect "hub: a copy that never lands is reported and exits non-zero for the job to tolerate" 1 $s 2 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "1 failed"

fresh; run_hub env -u REGISTRY "$hub" b441072aaaaa "apparule-api-common@$D1"; s=$?
expect "hub: no source registry fails before any call" 1 $s 0 "$(count docker.calls)" "REGISTRY names the Artifact Registry"

fresh; printf '0|Done.\n' >"$STATE/script"; run_retry; s=$?
expect "retry: a clean deploy runs once" 0 $s 1 "$(count cmd.calls)" "Done."

fresh; printf '1|%s\n0|Done.\n' "$NOT_FOUND" >"$STATE/script"; run_retry; s=$?
expect "retry: an image Cloud Run cannot pull fails at once, one revision" 1 $s 1 "$(count cmd.calls)" "not found"
[ "$(count sleep.calls)" -eq 0 ] || { failed=$((failed + 1)); echo "FAIL retry: slept after a missing image"; }

fresh; printf '1|%s\n0|Done.\n' "$IMPORT" >"$STATE/script"; run_retry; s=$?
expect "retry: a failed container import fails at once, one revision" 1 $s 1 "$(count cmd.calls)" "Container import failed"

fresh; printf '1|%s\n1|%s\n0|Done.\n' "$QUOTA" "$QUOTA" >"$STATE/script"; run_retry; s=$?
expect "retry: CPU quota is retried until it frees" 0 $s 3 "$(count cmd.calls)" "out of CPU quota"
[ "$(count sleep.calls)" -eq 2 ] || { failed=$((failed + 1)); echo "FAIL retry: quota retries did not sleep twice"; }

fresh; printf '2|ERROR: (gcloud.run.services.update) PERMISSION_DENIED\n' >"$STATE/script"; run_retry; s=$?
expect "retry: any other error fails at once with its status" 2 $s 1 "$(count cmd.calls)" "PERMISSION_DENIED"

run_exists() { env PATH="$work/bin:$PATH" REGION=us-central1 DEPLOYED_FILE="$STATE/deployed" "$exists" apparule-api-media "$1" fakecmd run services update >"$STATE/out" 2>&1; }

fresh; echo '0|' >"$STATE/describe"; printf '0|Done.\n' >"$STATE/script"; run_exists "$AR/apparule-api-media@$D1"; s=$?
expect "exists: a declared service is deployed and listed" 0 $s 1 "$(count cmd.calls)" "Done."
grep -qx "apparule-api-media $AR/apparule-api-media@$D1" "$STATE/deployed" || { failed=$((failed + 1)); echo "FAIL exists: the deployed service is not listed"; }

fresh; echo '1|ERROR: (gcloud.run.services.describe) Cannot find service [apparule-api-media]' >"$STATE/describe"; run_exists "$AR/apparule-api-media@$D1"; s=$?
expect "exists: a service the stack has not created is skipped" 0 $s 0 "$(count cmd.calls)" "not declared in this project yet"
[ ! -s "$STATE/deployed" ] || { failed=$((failed + 1)); echo "FAIL exists: a skipped service is listed"; }

fresh; echo '1|ERROR: (gcloud.run.services.describe) PERMISSION_DENIED' >"$STATE/describe"; run_exists "$AR/apparule-api-media@$D1"; s=$?
expect "exists: a read that fails for another reason fails the release" 1 $s 0 "$(count cmd.calls)" "cannot read apparule-api-media"

fresh; echo '0|' >"$STATE/describe"; run_exists "$AR/apparule-api-media@"; s=$?
expect "exists: a service that exists with no digest fails, never skipped" 1 $s 0 "$(count cmd.calls)" "exists but there is no tested digest"
[ ! -s "$STATE/deployed" ] || { failed=$((failed + 1)); echo "FAIL exists: a service with no digest is listed"; }

fresh; echo '1|ERROR: (gcloud.run.services.describe) Cannot find service [apparule-api-media]' >"$STATE/describe"; run_exists "$AR/apparule-api-media@"; s=$?
expect "exists: an undeclared service with no digest is skipped with a notice" 0 $s 0 "$(count cmd.calls)" "not declared in this project yet"

fresh; echo '1|ERROR: (gcloud.run.services.describe) Cannot find service [apparule-api-media]' >"$STATE/describe"; REQUIRE_DECLARED=1 run_exists "$AR/apparule-api-media@$D1"; s=$?
expect "exists: REQUIRE_DECLARED fails a service the stack has not created" 1 $s 0 "$(count cmd.calls)" "this release requires it"

fresh; echo '0|' >"$STATE/describe"; printf '0|Done.\n' >"$STATE/script"; REQUIRE_DECLARED=1 run_exists "$AR/apparule-api-media@$D1"; s=$?
expect "exists: REQUIRE_DECLARED still deploys a declared service" 0 $s 1 "$(count cmd.calls)" "Done."

fresh; echo '0|' >"$STATE/describe"; printf '1|ERROR: PERMISSION_DENIED\n' >"$STATE/script"; run_exists "$AR/apparule-api-media@$D1"; s=$?
expect "exists: a failed deploy fails the release and is not listed" 1 $s 1 "$(count cmd.calls)" "PERMISSION_DENIED"
[ ! -s "$STATE/deployed" ] || { failed=$((failed + 1)); echo "FAIL exists: a failed deploy is listed"; }

# deploy-tryon-jobs.sh against a stub gcloud: the worker's settings in $STATE/worker.json, each job "<name>@<project>/<region>" a file under
# $STATE/jobs holding its image; $STATE/stuck makes an update report success but leave the image as it was.
mkdir -p "$work/jobs-bin"
cat >"$work/jobs-bin/gcloud" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STATE/gcloud.calls"
arg() { local want=$1; shift; while [ "$#" -gt 0 ]; do [ "$1" = "$want" ] && { echo "$2"; return; }; shift; done; }
case "$1 $2 $3" in
  "config get-value project") echo stub-project ;;
  "run services describe")
    [ -f "$STATE/worker.json" ] || { echo "ERROR: (gcloud.run.services.describe) Cannot find service [$4]" >&2; exit 1; }
    cat "$STATE/worker.json" ;;
  "run jobs update" | "run jobs describe")
    f="$STATE/jobs/$4@$(arg --project "$@")/$(arg --region "$@")"
    [ -f "$f" ] || { echo "ERROR: (gcloud.run.jobs.${3}) Cannot find job [$4]" >&2; exit 1; }
    if [ "$3" = update ]; then [ -f "$STATE/stuck" ] || arg --image "$@" >"$f"; echo "Job [$4] has successfully been updated."; else cat "$f"; fi ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$work/jobs-bin/gcloud"
tryon="$root/.github/scripts/deploy-tryon-jobs.sh"
TRYON_IMG="$AR/apparule-api-tryon@$D1"
OLD_IMG="$AR/apparule-api-tryon@$D2"
worker() { # NAME=value settings of the worker
  local e='[]' kv
  for kv in "$@"; do e=$(jq -c --arg n "${kv%%=*}" --arg v "${kv#*=}" '. + [{name: $n, value: $v}]' <<<"$e"); done
  jq -n --argjson e "$e" '{spec: {template: {spec: {containers: [{env: $e}]}}}}' >"$STATE/worker.json"
}
job() { mkdir -p "$STATE/jobs/$1@$2"; echo "$OLD_IMG" >"$STATE/jobs/$1@$2/$3"; } # name, project, region
image_of() { cat "$STATE/jobs/$1@$2/$3"; }
run_jobs() { env PATH="$work/jobs-bin:$work/bin:$PATH" REGION=us-central1 PROJECT=apparule-website GITHUB_SHA=abc "$tryon" "$@" >"$STATE/out" 2>&1; }
expect_jobs() { # name, want status, status, then text the output must hold
  if [ "$2" -eq "$3" ] && grep -qF -- "$4" "$STATE/out"; then passed=$((passed + 1)); echo "ok   $1"
  else failed=$((failed + 1)); echo "FAIL $1: exit $3 (want $2), output:"; sed 's/^/     /' "$STATE/out"; fi
}
PROD=(TRYON_JOBS_PROJECT=apparule-website TRYON_JOBS_REGION=us-central1 TRYON_DRAPE_JOB=apparule-tryon-drape TRYON_DRAPE_JOBS_REGION=europe-west4 TRYON_BODY_JOB=apparule-tryon-body)

# Production on 15 Dec 2026: the drape job is in europe-west4, not REGION; the old loop looked it up in us-central1 and skipped it.
fresh; worker "${PROD[@]}"; job apparule-tryon-drape apparule-website europe-west4; job apparule-tryon-body apparule-website us-central1
run_jobs "$TRYON_IMG" production v1.2.19; s=$?
expect_jobs "jobs: the drape job is rolled in the region the worker starts it in" 0 $s "apparule-tryon-drape (europe-west4) runs $TRYON_IMG"
[ "$(image_of apparule-tryon-drape apparule-website europe-west4)" = "$TRYON_IMG" ] && [ "$(image_of apparule-tryon-body apparule-website us-central1)" = "$TRYON_IMG" ] ||
  { failed=$((failed + 1)); echo "FAIL jobs: both jobs run the release image"; }
grep -q -- "--update-env-vars DD_VERSION=v1.2.19,DD_GIT_COMMIT_SHA=abc,DD_ENV=production,DD_SERVICE=apparule-tryon-drape," "$STATE/gcloud.calls" ||
  { failed=$((failed + 1)); echo "FAIL jobs: the drape job carries the release's Datadog version"; }

# Staging: no drape region of its own, so both jobs are in the jobs' region.
fresh; worker TRYON_JOBS_PROJECT=apparule-website TRYON_JOBS_REGION=us-central1 TRYON_DRAPE_JOB=apparule-tryon-drape TRYON_BODY_JOB=apparule-tryon-body
job apparule-tryon-drape apparule-website us-central1; job apparule-tryon-body apparule-website us-central1
run_jobs "$TRYON_IMG" staging sha-abc; s=$?
expect_jobs "jobs: a drape job with no region of its own is in the jobs' region" 0 $s "apparule-tryon-drape (us-central1) runs $TRYON_IMG"

fresh; worker "${PROD[@]}"; job apparule-tryon-body apparule-website us-central1
run_jobs "$TRYON_IMG" production v1; s=$?
expect_jobs "jobs: a job the worker names that is missing fails, not skipped" 1 $s "apparule-tryon-drape (europe-west4) was not rolled"
[ "$(image_of apparule-tryon-body apparule-website us-central1)" = "$TRYON_IMG" ] || { failed=$((failed + 1)); echo "FAIL jobs: a missing drape job still rolls the body job"; }

fresh; worker "${PROD[@]}"; job apparule-tryon-drape apparule-website europe-west4; job apparule-tryon-body apparule-website us-central1; : >"$STATE/stuck"
run_jobs "$TRYON_IMG" production v1; s=$?
expect_jobs "jobs: a job that reads back its old image fails" 1 $s "reads back '$OLD_IMG'"

fresh; worker "${PROD[@]}" TRYON_DRAPE_JOBS_PROJECT=other-project; job apparule-tryon-body apparule-website us-central1
run_jobs "$TRYON_IMG" production v1; s=$?
expect_jobs "jobs: a drape job in another project fails" 1 $s "runs in other-project, outside apparule-website"

fresh; worker TRYON_JOBS_PROJECT=apparule-website TRYON_JOBS_REGION=us-central1
run_jobs "$TRYON_IMG" production v1; s=$?
expect_jobs "jobs: a worker that names no job rolls none" 0 $s "sets no TRYON_DRAPE_JOB"
! grep -q "run jobs update" "$STATE/gcloud.calls" || { failed=$((failed + 1)); echo "FAIL jobs: no job named, none updated"; }

fresh; run_jobs "$TRYON_IMG" production v1; s=$?
expect_jobs "jobs: a worker the stack has not declared rolls none" 0 $s "apparule-api-tryon is not declared"

fresh; worker "${PROD[@]}"; run_jobs "$AR/apparule-api-tryon@" production v1; s=$?
expect_jobs "jobs: no digest fails before any job is touched" 1 $s "no tested Artifact Registry digest"
[ ! -f "$STATE/gcloud.calls" ] || { failed=$((failed + 1)); echo "FAIL jobs: no digest touches nothing"; }

fresh; worker "${PROD[@]}"; run_jobs "docker.io/cuesoft/apparule-api-tryon@$D1" production v1; s=$?
expect_jobs "jobs: an image off Artifact Registry is refused" 1 $s "no tested Artifact Registry digest"

fresh; job apparule-tryon-drape stub-project europe-west4; job apparule-tryon-body stub-project us-central1
worker TRYON_DRAPE_JOB=apparule-tryon-drape TRYON_DRAPE_JOBS_REGION=europe-west4 TRYON_BODY_JOB=apparule-tryon-body
env PATH="$work/jobs-bin:$work/bin:$PATH" REGION=us-central1 GITHUB_SHA=abc "$tryon" "$TRYON_IMG" staging sha-abc >"$STATE/out" 2>&1; s=$?
expect_jobs "jobs: with no PROJECT, gcloud's project is the jobs' project" 0 $s "apparule-tryon-body (us-central1) runs $TRYON_IMG"

total=$((passed + failed))
echo "ran $total deploy-script cases, $failed failed"
[ "$total" -gt 0 ] || exit 1
[ "$failed" -eq 0 ] || exit 3
