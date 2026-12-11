#!/usr/bin/env bash
# Usage: tag-release-images.sh <vX.Y.Z> (<service>=<digest>)...
# Tags each digest staging ran as SOURCE_PREFIX/apparule-api-<service>:X.Y.Z (the web service is SOURCE_PREFIX/apparule-web), then reads the tag back.
# A version tag that already holds the digest is left alone; one that holds another digest refuses (a version names one image).
# live-provider is the common image's second binary and gets no tag of its own.
set -euo pipefail
tag=${1:-}
shift || true
source_prefix=${SOURCE_PREFIX:-docker.io/cuesoft}
TAG_RETRY_DELAY=${TAG_RETRY_DELAY:-30}
fail() { echo "::error::$*" >&2; exit 1; }
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "release tag '$tag' is not vX.Y.Z"
[ "$#" -gt 0 ] || fail "no service digests given"
version=${tag#v}

resolve() { docker buildx imagetools inspect "$1" --format '{{json .Manifest}}' 2>/dev/null | jq -r '.digest // empty' || true; }

tagged=0
for pair in "$@"; do
  svc=${pair%%=*}
  digest=${pair#*=}
  [[ "$svc" =~ ^[a-z][a-z-]*$ && "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "'$pair' is not <service>=sha256:<digest>"
  [ "$svc" != live-provider ] || continue
  repo="${source_prefix}/apparule-api-${svc}"
  [ "$svc" != web ] || repo="${source_prefix}/apparule-web"
  held=$(resolve "${repo}:${version}")
  if [ -n "$held" ] && [ "$held" != "$digest" ]; then
    fail "${repo}:${version} already holds ${held}, not ${digest}"
  fi
  if [ -z "$held" ]; then
    for attempt in 1 2 3 4 5; do
      docker buildx imagetools create --tag "${repo}:${version}" "${repo}@${digest}" && break
      [ "$attempt" -lt 5 ] || fail "tagging ${repo}:${version} failed"
      echo "Tagging ${repo}:${version} failed, retrying (attempt ${attempt})" >&2
      sleep $((TAG_RETRY_DELAY * attempt))
    done
  fi
  [ "$(resolve "${repo}:${version}")" = "$digest" ] || fail "${repo}:${version} does not resolve to ${digest} after tagging"
  echo "${repo}:${version} is ${digest}"
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || echo "- \`${repo}:${version}\` is \`${digest}\`" >> "$GITHUB_STEP_SUMMARY"
  tagged=$((tagged + 1))
done
[ "$tagged" -gt 0 ] || fail "nothing to tag"
echo "tagged $tagged images with ${version}"
