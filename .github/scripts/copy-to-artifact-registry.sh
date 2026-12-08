#!/usr/bin/env bash
# Usage: copy-to-artifact-registry.sh <tag-prefix> <registry-image@sha256:digest>...
# Copies each digest from SOURCE_PREFIX (default docker.io/cuesoft) into the project's Artifact Registry as
# <tag-prefix>-<first 12 of the digest>,
# then proves the registry serves that digest and its linux/amd64 image. Cloud Run reads Artifact Registry directly,
# so nothing is deployed until the exact digest is pullable on the path Cloud Run uses.
set -euo pipefail
prefix=${1:?usage: copy-to-artifact-registry.sh <tag-prefix> <registry-image@sha256:digest>...}
shift
[ "$#" -gt 0 ] || { echo "::error::no images to copy" >&2; exit 1; }
source_prefix=${SOURCE_PREFIX:-docker.io/cuesoft}
retry_delay=${COPY_RETRY_DELAY:-15}

resolve() { docker buildx imagetools inspect "$1" --format '{{json .Manifest}}' 2>/dev/null | jq -r '.digest // empty' || true; }

copied=0
for ref in "$@"; do
  repo=${ref%@*}
  digest=${ref#*@}
  [[ "$repo" != "$ref" && "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "::error::$ref is not <image>@sha256:<digest>"; exit 1; }
  source="${source_prefix}/${repo##*/}@${digest}"
  tag="${prefix}-${digest:7:12}"
  # The registry's tags are immutable and this tag names the digest: a re-run finds it in place and copies nothing.
  if [ "$(resolve "${repo}:${tag}")" = "$digest" ]; then
    echo "${repo}:${tag} already holds ${digest}"
  else
    for attempt in 1 2 3; do
      docker buildx imagetools create --tag "${repo}:${tag}" "$source" && break
      [ "$attempt" -lt 3 ] || { echo "::error::copying $source to ${repo}:${tag} failed"; exit 1; }
      echo "Copy failed, retrying in ${retry_delay}s (attempt ${attempt})"
      sleep "$retry_delay"
    done
  fi
  resolved=$(resolve "$ref")
  [ "$resolved" = "$digest" ] || { echo "::error::$ref resolves to '${resolved}', not the built digest"; exit 1; }
  raw=$(docker buildx imagetools inspect "$ref" --raw)
  if jq -e 'has("manifests")' >/dev/null <<<"$raw"; then
    child=$(jq -r '[.manifests[] | select(.platform.os == "linux" and .platform.architecture == "amd64") | .digest][0] // empty' <<<"$raw")
    [ -n "$child" ] || { echo "::error::$ref has no linux/amd64 image for Cloud Run"; exit 1; }
    [ "$(resolve "${repo}@${child}")" = "$child" ] || { echo "::error::${repo}@${child} (linux/amd64) is not served"; exit 1; }
  fi
  copied=$((copied + 1))
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || echo "- \`$source\` is \`${repo}:${tag}\`" >> "$GITHUB_STEP_SUMMARY"
done
echo "verified $copied of $# images in Artifact Registry"
