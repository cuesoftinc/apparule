#!/usr/bin/env bash
# Usage: copy-to-docker-hub.sh <sha12> <image@sha256:digest>...
# Best-effort reconcile of Docker Hub (DOCKER_HUB_PREFIX, default docker.io/cuesoft) with the images a release holds, as <image>:<sha12> and
# <image>:latest, for the self-hosted images. The build jobs push what they build to Docker Hub with the same digest, and an image retagged
# from an earlier release is already there by digest, so an image Docker Hub serves is tagged from Docker Hub itself and nothing is read from
# Artifact Registry. Only an image Docker Hub does not serve (its push failed) is copied from the project's Artifact Registry (REGISTRY),
# which is internet egress billed to the project, so it warns. Every image is retried with a growing delay because the shared Docker Hub login
# answers 429; the exit status says whether every tag landed, and the release never waits on it (the job carries continue-on-error).
# Cloud Run deploys from Artifact Registry and reads nothing from here.
set -uo pipefail
sha12=${1:?usage: copy-to-docker-hub.sh <sha12> <image@sha256:digest>...}
shift
[ "$#" -gt 0 ] || { echo "::error::no images to copy" >&2; exit 1; }
registry=${REGISTRY:?REGISTRY names the Artifact Registry repository the images are in}
hub=${DOCKER_HUB_PREFIX:-docker.io/cuesoft}
attempts=${HUB_ATTEMPTS:-5}
delay=${HUB_RETRY_DELAY:-30}

resolve() { docker buildx imagetools inspect "$1" --format '{{json .Manifest}}' 2>/dev/null | jq -r '.digest // empty' || true; }

copied=0
failed=0
for ref in "$@"; do
  image=${ref%@*}
  digest=${ref#*@}
  [[ "$image" != "$ref" && "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "::error::$ref is not <image>@sha256:<digest>"; exit 1; }
  # Docker Hub serves the digest when the build pushed it there or an earlier release did; otherwise fall back to Artifact Registry.
  source="${hub}/${image}@${digest}"
  from=hub
  if [ "$(resolve "$source")" != "$digest" ]; then
    source="${registry}/${image}@${digest}"
    from="Artifact Registry"
  fi
  if [ "$(resolve "${hub}/${image}:${sha12}")" = "$digest" ] && [ "$(resolve "${hub}/${image}:latest")" = "$digest" ]; then
    copied=$((copied + 1))
    echo "${hub}/${image}:${sha12} and :latest already hold ${digest}"
    continue
  fi
  [ "$from" = hub ] || echo "::warning::${image} is not on Docker Hub: copying ${digest} from Artifact Registry (egress)"
  landed=
  for attempt in $(seq 1 "$attempts"); do
    if docker buildx imagetools create --tag "${hub}/${image}:${sha12}" --tag "${hub}/${image}:latest" "$source"; then
      landed=1
      break
    fi
    echo "Docker Hub tagging of ${image} failed (attempt ${attempt} of ${attempts})"
    [ "$attempt" -lt "$attempts" ] && sleep $((delay * attempt))
  done
  if [ -n "$landed" ]; then
    copied=$((copied + 1))
    echo "${hub}/${image}:${sha12} is ${digest} (from ${from})"
  else
    failed=$((failed + 1))
    echo "::warning::${image} was not tagged on Docker Hub; the self-hosted image lags this release"
  fi
done
echo "tagged ${copied} of $# images on Docker Hub, ${failed} failed"
[ "$failed" -eq 0 ]
