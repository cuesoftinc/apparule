#!/usr/bin/env bash
# Usage: copy-to-docker-hub.sh <sha12> <image@sha256:digest>...
# Best-effort copy of images from the project's Artifact Registry (REGISTRY) to Docker Hub (DOCKER_HUB_PREFIX, default
# docker.io/cuesoft) as <image>:<sha12> and <image>:latest, for the self-hosted images. Every image is retried with a growing delay
# because the shared Docker Hub login answers 429; the exit status says whether every copy landed, and the release never
# waits on it (the job carries continue-on-error). Cloud Run deploys from Artifact Registry and reads nothing from here.
set -uo pipefail
sha12=${1:?usage: copy-to-docker-hub.sh <sha12> <image@sha256:digest>...}
shift
[ "$#" -gt 0 ] || { echo "::error::no images to copy" >&2; exit 1; }
registry=${REGISTRY:?REGISTRY names the Artifact Registry repository the images are in}
hub=${DOCKER_HUB_PREFIX:-docker.io/cuesoft}
attempts=${HUB_ATTEMPTS:-5}
delay=${HUB_RETRY_DELAY:-30}

copied=0
failed=0
for ref in "$@"; do
  image=${ref%@*}
  digest=${ref#*@}
  [[ "$image" != "$ref" && "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "::error::$ref is not <image>@sha256:<digest>"; exit 1; }
  landed=
  for attempt in $(seq 1 "$attempts"); do
    if docker buildx imagetools create --tag "${hub}/${image}:${sha12}" --tag "${hub}/${image}:latest" "${registry}/${image}@${digest}"; then
      landed=1
      break
    fi
    echo "Docker Hub copy of ${image} failed (attempt ${attempt} of ${attempts})"
    [ "$attempt" -lt "$attempts" ] && sleep $((delay * attempt))
  done
  if [ -n "$landed" ]; then
    copied=$((copied + 1))
    echo "${hub}/${image}:${sha12} is ${digest}"
  else
    failed=$((failed + 1))
    echo "::warning::${image} was not copied to Docker Hub; the self-hosted image lags this release"
  fi
done
echo "copied ${copied} of $# images to Docker Hub, ${failed} failed"
[ "$failed" -eq 0 ]
