#!/usr/bin/env bash
# Usage: record-staging-digests.sh <project> <region> <commit> (<service> <image@sha256:digest>)...
# Prints commit=<commit> and <short service>=<digest> once each service's Ready revision runs that digest (or, for an
# image index, its linux/amd64 image) with DD_GIT_COMMIT_SHA=<commit>; fails otherwise. release-production.yml promotes
# only these lines (artifact staging-digests).
set -euo pipefail
[ "$#" -ge 5 ] && [ $((($# - 3) % 2)) -eq 0 ] || {
  echo "usage: record-staging-digests.sh <project> <region> <commit> (<service> <image@sha256:digest>)..." >&2
  exit 2
}
project=$1
region=$2
commit=$3
shift 3
here=$(cd "$(dirname "$0")" && pwd)
fail() { echo "::error::$*" >&2; exit 1; }
[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || fail "commit '$commit' is not a full sha"

lines="commit=$commit"
while [ "$#" -gt 0 ]; do
  service=$1
  image=$2
  digest=${image##*@}
  shift 2
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "$service: '$digest' is not sha256:<digest>"
  ready=$(timeout 60 gcloud run services describe "$service" --project "$project" --region "$region" \
    --format 'value(status.latestReadyRevisionName)') || fail "cannot read $project/$service"
  [ -n "$ready" ] || fail "$service has no Ready revision"
  rev=$(timeout 60 gcloud run revisions describe "$ready" --project "$project" --region "$region" --format json) ||
    fail "cannot read revision $ready"
  ran=$(jq -r '.status.imageDigest // .spec.containers[0].image // empty' <<<"$rev")
  if [[ "$ran" != *"@$digest" ]]; then
    served=$("$here/cloud-run-image-digests.sh" "$image") || fail "$service: $ready runs '$ran', not $digest, and $image cannot be read"
    grep -qxF -- "${ran##*@}" <<<"$served" || fail "$service: $ready runs '$ran', not $digest or its linux/amd64 image"
  fi
  sha=$(jq -r '[.spec.containers[0].env[]? | select(.name == "DD_GIT_COMMIT_SHA") | .value][0] // empty' <<<"$rev")
  [ "$sha" = "$commit" ] || fail "$service: $ready was deployed from '$sha', not $commit"
  lines+=$'\n'"${service#apparule-api-}=$digest"
  echo "$project/$service: $ready runs $digest (${ran##*@}) from $commit" >&2
done
echo "$lines"
