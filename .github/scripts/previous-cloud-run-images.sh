#!/usr/bin/env bash
# Usage: previous-cloud-run-images.sh <project> <region> <service>...
# Prints one line per service that exists, "<service> <image@sha256:digest> <DD_VERSION> <DD_GIT_COMMIT_SHA>", read from its newest Ready
# revision, so rollback-cloud-run.sh can put the service back. A service the project has not created yet is left out with a notice;
# a service whose newest Ready revision does not run an Apparule image from Artifact Registry (the stack's first revision is Google's hello image) is left out
# the same way, since putting it back would break the command the deploy sets; a service that exists but has no Ready revision, or whose
# revision runs no digest, fails.
set -euo pipefail
[ "$#" -ge 3 ] || { echo "usage: previous-cloud-run-images.sh <project> <region> <service>..." >&2; exit 2; }
project=$1
region=$2
shift 2
fail() { echo "::error::$*" >&2; exit 1; }
err=$(mktemp)
trap 'rm -f "$err"' EXIT

count=0
for service in "$@"; do
  if ! ready=$(timeout 60 gcloud run services describe "$service" --project "$project" --region "$region" \
    --format 'value(status.latestReadyRevisionName)' 2>"$err"); then
    if grep -qiE 'cannot find|not found|could not be found|does not exist' "$err"; then
      echo "::notice::$service is not declared in this project yet; nothing to roll back to" >&2
      continue
    fi
    cat "$err" >&2
    fail "cannot read $project/$service"
  fi
  [ -n "$ready" ] || fail "$service has no Ready revision to roll back to"
  rev=$(timeout 60 gcloud run revisions describe "$ready" --project "$project" --region "$region" --format json) ||
    fail "cannot read revision $ready"
  image=$(jq -r '.status.imageDigest // .spec.containers[0].image // empty' <<<"$rev")
  [[ "$image" =~ @sha256:[0-9a-f]{64}$ ]] || fail "$service: $ready runs '$image', which is not an image digest"
  if [[ "$image" != *-docker.pkg.dev/*/apparule-* ]]; then
    echo "::notice::$service runs $image, not an Apparule image in Artifact Registry; nothing to roll back to" >&2
    continue
  fi
  version=$(jq -r '[.spec.containers[0].env[]? | select(.name == "DD_VERSION") | .value][0] // "-"' <<<"$rev")
  sha=$(jq -r '[.spec.containers[0].env[]? | select(.name == "DD_GIT_COMMIT_SHA") | .value][0] // "-"' <<<"$rev")
  echo "$service $image $version $sha"
  echo "$service: $ready runs $image" >&2
  count=$((count + 1))
done
[ "$count" -gt 0 ] || fail "no service to roll back to"
