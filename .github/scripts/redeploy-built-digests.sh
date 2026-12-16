#!/usr/bin/env bash
# Usage: redeploy-built-digests.sh
# Runs once, under the Cloud Run write lock, when the read-back finds a service not on the digest this release built (a writer that skipped the
# lock overwrote it). Puts every service this release deployed back on its built digest and release env, through deploy-with-retry.sh, and waits
# until each service's latest created revision is Ready. Exits 1 when any does not. The try-on jobs are not touched (they run only when the worker starts one).
# Env: REGION, GITHUB_SHA, DEPLOYED_FILE, COMMON, MODERATION, UPLOADS, SEGMENTATION, COMMERCE; PROJECT (optional).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
scope=(--region "$REGION")
[ -z "${PROJECT:-}" ] || scope+=(--project "$PROJECT")
version="sha-${GITHUB_SHA::7}"
failed=0
redeploy() {
  local service=$1 image=$2
  # Only a digest from this project's Artifact Registry, as at deploy and rollback.
  [[ "$image" == *-docker.pkg.dev/* && "$image" =~ @sha256:[0-9a-f]{64}$ ]] || { echo "::error::$service: '$image' is not an Artifact Registry digest"; failed=1; return; }
  echo "Redeploying $service on $image"
  "$here/deploy-with-retry.sh" gcloud run services update "$service" "${scope[@]}" --image "$image" \
    --update-env-vars "DD_VERSION=${version},DD_GIT_COMMIT_SHA=${GITHUB_SHA},DD_ENV=staging,DD_SERVICE=${service},DD_TRACE_REMOVE_INTEGRATION_SERVICE_NAMES_ENABLED=true" --quiet || { echo "::error::$service did not redeploy"; failed=1; return; }
  local ready created
  for _ in $(seq 1 36); do
    ready=$(gcloud run services describe "$service" "${scope[@]}" --format 'value(status.latestReadyRevisionName)')
    created=$(gcloud run services describe "$service" "${scope[@]}" --format 'value(status.latestCreatedRevisionName)')
    [ -n "$ready" ] && [ "$ready" = "$created" ] && return
    sleep 5
  done
  echo "::error::$service did not become ready after the redeploy (created=$created ready=$ready)"
  failed=1
}
for pair in "apparule-api-segmentation $SEGMENTATION" "apparule-api-common $COMMON" "apparule-api-moderation $MODERATION" "apparule-api-uploads $UPLOADS" "apparule-api-commerce $COMMERCE"; do
  read -r service image <<<"$pair"
  redeploy "$service" "$image"
done
while read -r service image; do
  [ -n "${service:-}" ] || continue
  redeploy "$service" "$image"
done < "$DEPLOYED_FILE"
exit "$failed"
