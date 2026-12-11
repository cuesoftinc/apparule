#!/usr/bin/env bash
# Runs .github/scripts/copy-to-artifact-registry.sh, copy-to-docker-hub.sh and deploy-with-retry.sh against stub docker, gcloud and sleep.
# Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
copy="$root/.github/scripts/copy-to-artifact-registry.sh"
hub="$root/.github/scripts/copy-to-docker-hub.sh"
retry="$root/.github/scripts/deploy-with-retry.sh"
exists="$root/.github/scripts/deploy-if-exists.sh"
[ -x "$copy" ] && [ -x "$hub" ] && [ -x "$retry" ] && [ -x "$exists" ] || { echo "missing deploy scripts" >&2; exit 1; }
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
    tag=$2 src=$3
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
# gcloud: run services describe (or run jobs describe) exits and prints "<status>|<message>" from $STATE/describe.
cat >"$work/bin/gcloud" <<'STUB'
#!/usr/bin/env bash
[ "$1 $2 $3" = "run services describe" ] || [ "$1 $2 $3" = "run jobs describe" ] || exit 2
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
fresh; run_hub "$hub" b441072aaaaa "apparule-api-common@$D1" "apparule-web@$D2"; s=$?
expect "hub: both images are copied from Artifact Registry with their sha and latest tags" 0 $s 2 "$(grep -c '^buildx imagetools create --tag docker.io/cuesoft/.*:b441072aaaaa --tag docker.io/cuesoft/.*:latest '"$AR"'/' "$STATE/docker.calls")" "copied 2 of 2 images to Docker Hub, 0 failed"

fresh; echo 2 >"$STATE/create.failures"; run_hub "$hub" b441072aaaaa "apparule-api-common@$D1"; s=$?
expect "hub: a rate limited copy is retried until it lands" 0 $s 3 "$(grep -c '^buildx imagetools create' "$STATE/docker.calls")" "copied 1 of 1 images to Docker Hub, 0 failed"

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

run_job() { env PATH="$work/bin:$PATH" REGION=us-central1 DEPLOY_KIND=jobs "$exists" apparule-tryon-drape "$1" fakecmd run jobs update >"$STATE/out" 2>&1; }
fresh; echo '0|' >"$STATE/describe"; printf '0|Done.\n' >"$STATE/script"; run_job "$AR/apparule-api-tryon@$D1"; s=$?
expect "exists: a declared job is deployed and needs no list" 0 $s 1 "$(count cmd.calls)" "Done."
grep -qx "run jobs describe apparule-tryon-drape --region us-central1 --format value(metadata.name)" "$STATE/describe.calls" || { failed=$((failed + 1)); echo "FAIL exists: a job is looked up as a job"; }

fresh; echo '1|ERROR: (gcloud.run.jobs.describe) Cannot find job [apparule-tryon-drape]' >"$STATE/describe"; run_job "$AR/apparule-api-tryon@$D1"; s=$?
expect "exists: a job the stack has not created is skipped" 0 $s 0 "$(count cmd.calls)" "not declared in this project yet"

fresh; echo '1|ERROR: (gcloud.run.jobs.describe) Cannot find job [apparule-tryon-drape]' >"$STATE/describe"; REQUIRE_DECLARED=1 run_job "$AR/apparule-api-tryon@$D1"; s=$?
expect "exists: REQUIRE_DECLARED leaves a job the stack keeps off skipped" 0 $s 0 "$(count cmd.calls)" "not declared in this project yet"

fresh; echo '0|' >"$STATE/describe"; run_job "$AR/apparule-api-tryon@"; s=$?
expect "exists: a job that exists with no digest fails" 1 $s 0 "$(count cmd.calls)" "exists but there is no tested digest"

fresh; echo '0|' >"$STATE/describe"; env PATH="$work/bin:$PATH" REGION=us-central1 DEPLOY_KIND=pods "$exists" j "$AR/apparule-api-tryon@$D1" fakecmd >"$STATE/out" 2>&1; s=$?
expect "exists: an unknown kind is refused" 2 $s 0 "$(count cmd.calls)" "DEPLOY_KIND must be"

total=$((passed + failed))
echo "ran $total deploy-script cases, $failed failed"
[ "$total" -gt 0 ] || exit 1
[ "$failed" -eq 0 ] || exit 3
