#!/usr/bin/env bash
# Usage: cloud-run-image-digests.sh <image@sha256:digest>
# Prints the digests a Cloud Run revision reports for that reference: the digest and, when it names an image index,
# the index's linux/amd64 image (Cloud Run resolves an index to it). Fails when the registry does not serve the reference.
set -euo pipefail
ref=${1:?usage: cloud-run-image-digests.sh <image@sha256:digest>}
digest=${ref##*@}
[[ "$ref" == *@* && "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "::error::$ref is not <image>@sha256:<digest>" >&2; exit 2; }
raw=$(docker buildx imagetools inspect "$ref" --raw) || { echo "::error::the registry does not serve $ref" >&2; exit 1; }
jq -e 'type == "object"' >/dev/null 2>&1 <<<"$raw" || { echo "::error::the registry's answer for $ref is not a manifest" >&2; exit 1; }
echo "$digest"
if jq -e 'has("manifests")' >/dev/null <<<"$raw"; then
  child=$(jq -r '[.manifests[] | select(.platform.os == "linux" and .platform.architecture == "amd64") | .digest][0] // empty' <<<"$raw")
  [[ "$child" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "::error::$ref has no linux/amd64 image for Cloud Run" >&2; exit 1; }
  echo "$child"
fi
