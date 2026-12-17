#!/usr/bin/env bash
# Usage: copy-to-artifact-registry.sh <tag-prefix> <registry-image@sha256:digest>...
# Copies each digest from SOURCE_PREFIX (a registry path such as <region>-docker.pkg.dev/<project>/cuesoft) into the project's
# Artifact Registry as <tag-prefix>-<first 12 of the digest>,
# then proves the registry serves that digest and its linux/amd64 image. Cloud Run reads Artifact Registry directly,
# so nothing is deployed until the exact digest is pullable on the path Cloud Run uses.
# COPY_VIA=cloud-build copies inside Google instead of through the runner: one Cloud Build in CLOUD_BUILD_REGION (default us-central1) of
# CLOUD_BUILD_PROJECT, run as CLOUD_BUILD_SERVICE_ACCOUNT (an email), copies every missing digest with gcrane (the same manifest, so the same
# digest), and the runner reads only manifests to verify. A copy through the runner streams every blob out of the source registry over the
# internet, which is billed as Artifact Registry internet egress. With COPY_VIA set a failed or incomplete build fails the run; nothing falls
# back to a copy through the runner.
# VERIFY_ONLY=1 copies nothing and needs no SOURCE_PREFIX: it only proves the images are already in the registry.
set -euo pipefail
prefix=${1:?usage: copy-to-artifact-registry.sh <tag-prefix> <registry-image@sha256:digest>...}
shift
[ "$#" -gt 0 ] || { echo "::error::no images to copy" >&2; exit 1; }
verify_only=${VERIFY_ONLY:-}
source_prefix=${SOURCE_PREFIX:-}
[ -n "$verify_only" ] || [ -n "$source_prefix" ] || { echo "::error::SOURCE_PREFIX names no registry to copy from" >&2; exit 1; }
retry_delay=${COPY_RETRY_DELAY:-15}
copy_via=${COPY_VIA:-}
[ -z "$copy_via" ] || [ "$copy_via" = cloud-build ] || { echo "::error::COPY_VIA '$copy_via' is not cloud-build" >&2; exit 1; }
gcrane_image=${GCRANE_IMAGE:-gcr.io/go-containerregistry/gcrane:v0.21.7}

resolve() { docker buildx imagetools inspect "$1" --format '{{json .Manifest}}' 2>/dev/null | jq -r '.digest // empty' || true; }

# Cloud Build runs in the project that owns the destination registry, as an account that reads the source and writes the destination.
if [ -n "$copy_via" ] && [ -z "$verify_only" ]; then
  build_project=${CLOUD_BUILD_PROJECT:?CLOUD_BUILD_PROJECT names the project the build runs in}
  build_account=${CLOUD_BUILD_SERVICE_ACCOUNT:?CLOUD_BUILD_SERVICE_ACCOUNT names the account the build runs as}
  build_region=${CLOUD_BUILD_REGION:-us-central1}
  steps='[]'
  for ref in "$@"; do
    repo=${ref%@*}
    digest=${ref#*@}
    [[ "$repo" != "$ref" && "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "::error::$ref is not <image>@sha256:<digest>"; exit 1; }
    tag="${prefix}-${digest:7:12}"
    # common and live-provider are one image: one copy.
    jq -e --arg dst "${repo}:${tag}" 'any(.[]; .args[2] == $dst)' <<<"$steps" >/dev/null && continue
    [ "$(resolve "${repo}:${tag}")" = "$digest" ] ||
      steps=$(jq -c --arg id "${repo##*/}-${digest:7:12}" --arg image "$gcrane_image" --arg src "${source_prefix}/${repo##*/}@${digest}" --arg dst "${repo}:${tag}" \
        '. + [{id: $id, name: $image, args: ["cp", $src, $dst], waitFor: ["-"]}]' <<<"$steps")
  done
  if [ "$steps" != '[]' ]; then
    config="$(mktemp)"
    jq -n --argjson steps "$steps" --arg sa "projects/${build_project}/serviceAccounts/${build_account}" \
      '{steps: $steps, serviceAccount: $sa, options: {logging: "CLOUD_LOGGING_ONLY"}, timeout: "1800s"}' >"$config"
    for attempt in 1 2 3; do
      id=$(gcloud builds submit --no-source --async --region "$build_region" --project "$build_project" --config "$config" --format='value(id)') || id=""
      status=
      if [ -n "$id" ]; then
        echo "Cloud Build ${id} copies $(jq length <<<"$steps") image(s) inside ${build_region}"
        for _ in $(seq 1 "${COPY_MAX_POLLS:-240}"); do
          status=$(gcloud builds describe "$id" --region "$build_region" --project "$build_project" --format='value(status)') || status=
          [[ "$status" != "" && "$status" != QUEUED && "$status" != PENDING && "$status" != WORKING ]] && break
          sleep "${COPY_POLL_SECONDS:-10}"
        done
        [ "$status" != SUCCESS ] || break
        echo "Cloud Build ${id} ended ${status}: $(gcloud builds describe "$id" --region "$build_region" --project "$build_project" --format='value(logUrl)')"
      fi
      [ "$attempt" -lt 3 ] || { echo "::error::the Cloud Build copy of the tested images failed"; exit 1; }
      echo "Copy failed, retrying in ${retry_delay}s (attempt ${attempt})"
      sleep "$retry_delay"
    done
    rm -f "$config"
  fi
fi

copied=0
for ref in "$@"; do
  repo=${ref%@*}
  digest=${ref#*@}
  [[ "$repo" != "$ref" && "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "::error::$ref is not <image>@sha256:<digest>"; exit 1; }
  source="${source_prefix}/${repo##*/}@${digest}"
  tag="${prefix}-${digest:7:12}"
  # The registry's tags are immutable and this tag names the digest: a re-run finds it in place and copies nothing.
  if [ -n "$verify_only" ]; then
    :
  elif [ "$(resolve "${repo}:${tag}")" = "$digest" ]; then
    echo "${repo}:${tag} already holds ${digest}"
  elif [ -n "$copy_via" ]; then
    echo "::error::${repo}:${tag} does not hold ${digest} after the Cloud Build copy"
    exit 1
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
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || [ -n "$verify_only" ] || echo "- \`$source\` is \`${repo}:${tag}\`" >> "$GITHUB_STEP_SUMMARY"
done
echo "verified $copied of $# images in Artifact Registry"
