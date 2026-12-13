#!/usr/bin/env bash
# Usage: rollback-cloud-run.sh <previous images file> <region>
# Puts every service in the file (previous-cloud-run-images.sh output) back on the image, DD_VERSION and DD_GIT_COMMIT_SHA it ran before the
# deploy, through deploy-with-retry.sh. It tries every service even when one fails, then exits 1 if any did. Database migrations common ran
# on start are not undone: they are forward only (docs/deploy-runbook.md).
# Env: PROJECT (optional).
set -uo pipefail
[ "$#" -eq 2 ] && [ -s "$1" ] || { echo "usage: rollback-cloud-run.sh <previous images file> <region>" >&2; exit 2; }
file=$1
region=$2
here=$(cd "$(dirname "$0")" && pwd)
scope=(--region "$region")
[ -z "${PROJECT:-}" ] || scope+=(--project "$PROJECT")

failed=0
rolled=0
while read -r service image version sha; do
  [ -n "${service:-}" ] || continue
  [[ "$image" == *-docker.pkg.dev/* && "$image" =~ @sha256:[0-9a-f]{64}$ ]] || { echo "::error::$service: '$image' is not an Artifact Registry digest"; failed=$((failed + 1)); continue; }
  env_vars=()
  [ "$version" = "-" ] || env_vars+=("DD_VERSION=$version")
  [ "$sha" = "-" ] || env_vars+=("DD_GIT_COMMIT_SHA=$sha")
  args=(gcloud run services update "$service" "${scope[@]}" --image "$image" --quiet)
  if [ "${#env_vars[@]}" -gt 0 ]; then
    joined=$(IFS=,; echo "${env_vars[*]}")
    args+=(--update-env-vars "$joined")
  fi
  if "$here/deploy-with-retry.sh" "${args[@]}"; then
    echo "$service is back on $image"
    rolled=$((rolled + 1))
  else
    echo "::error::$service did not roll back to $image"
    failed=$((failed + 1))
  fi
done < "$file"
echo "rolled back $rolled services, $failed failed"
[ "$failed" -eq 0 ] && [ "$rolled" -gt 0 ]
