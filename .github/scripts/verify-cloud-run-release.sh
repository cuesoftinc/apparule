#!/usr/bin/env bash
# Usage: verify-cloud-run-release.sh <project> <region> <version> (<service> <image@sha256:digest>)...
# Fails unless each service's newest revision is Ready, takes all traffic, runs that digest (or, for an image index,
# its linux/amd64 image) with DD_VERSION=<version>, and keeps zero minimum instances (C50), except the services named in
# WARM_SERVICES (space separated), which consume Kafka with no request open and so stay on.
set -euo pipefail
[ "$#" -ge 5 ] && [ $((($# - 3) % 2)) -eq 0 ] || {
  echo "usage: verify-cloud-run-release.sh <project> <region> <version> (<service> <image@sha256:digest>)..." >&2
  exit 2
}
project=$1
region=$2
version=$3
shift 3
here=$(cd "$(dirname "$0")" && pwd)
fail() { echo "::error::$*" >&2; exit 1; }

checked=0
while [ "$#" -gt 0 ]; do
  service=$1
  image=$2
  shift 2
  digest=${image##*@}
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "$image is not <image>@sha256:<digest>"
  # A revision that waits for its database inside the startup window is not Ready yet: look again for up to
  # READY_WAIT_SECONDS (default 120) before calling it failed.
  waited=0
  while :; do
    svc=$(timeout 60 gcloud run services describe "$service" --project "$project" --region "$region" --format json) ||
      fail "cannot read $project/$service"
    ready=$(jq -r '.status.latestReadyRevisionName // empty' <<<"$svc")
    created=$(jq -r '.status.latestCreatedRevisionName // empty' <<<"$svc")
    { [ -n "$ready" ] && [ "$ready" = "$created" ]; } && break
    [ "$waited" -lt "${READY_WAIT_SECONDS:-120}" ] || break
    sleep 5
    waited=$((waited + 5))
  done
  [ -n "$ready" ] && [ "$ready" = "$created" ] || fail "$service: newest revision '$created' is not Ready (Ready: '$ready')"
  serving=$(jq -r --arg r "$ready" '[.status.traffic[]? | select(.revisionName == $r) | .percent // 0] | add // 0' <<<"$svc")
  [ "$serving" = 100 ] || fail "$service: $ready takes ${serving}% of traffic, not 100%"
  service_min=$(jq -r '.metadata.annotations["run.googleapis.com/minScale"] // "0"' <<<"$svc")
  rev=$(timeout 60 gcloud run revisions describe "$ready" --project "$project" --region "$region" --format json) ||
    fail "cannot read revision $ready"
  ran=$(jq -r '.status.imageDigest // .spec.containers[0].image // empty' <<<"$rev")
  if [[ "$ran" != *"@$digest" ]]; then
    served=$("$here/cloud-run-image-digests.sh" "$image") || fail "$service: $ready runs '$ran', not $digest, and $image cannot be read"
    grep -qxF -- "${ran##*@}" <<<"$served" || fail "$service: $ready runs '$ran', not $digest or its linux/amd64 image"
  fi
  dd=$(jq -r '[.spec.containers[0].env[]? | select(.name == "DD_VERSION") | .value][0] // empty' <<<"$rev")
  [ "$dd" = "$version" ] || fail "$service: $ready has DD_VERSION '$dd', not $version"
  revision_min=$(jq -r '.metadata.annotations["autoscaling.knative.dev/minScale"] // "0"' <<<"$rev")
  if [[ " ${WARM_SERVICES:-} " == *" $service "* ]]; then
    min_note="min instances $service_min (warm by design)"
  else
    [ "$service_min" = 0 ] && [ "$revision_min" = 0 ] ||
      fail "$service: minimum instances are $service_min (service) and $revision_min (revision), not 0"
    min_note="min instances 0"
  fi
  echo "$project/$service: $ready Ready, 100% of traffic, $digest, DD_VERSION=$version, $min_note"
  checked=$((checked + 1))
done
echo "verified $checked services at $version"
