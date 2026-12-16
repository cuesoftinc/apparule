#!/usr/bin/env bash
# Fails when a Cloud Run deploy in .github/workflows or .github/scripts takes its image from anywhere but the
# project's Artifact Registry by digest, when a workflow deploys before copy-to-artifact-registry.sh has verified its
# digests there, when deploy-with-retry.sh retries an image Cloud Run cannot pull, or when the release builds the segmentation image
# without the Anny fit (WITH_ANNY=true), which a MEASURE_METHOD=anny_fit_v1 revision needs to start.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

shopt -s nullglob
files=(.github/workflows/*.yml .github/workflows/*.yaml .github/scripts/*.sh)
checked=0
bad=0
for file in "${files[@]}"; do
  # The rollback and the one-time redeploy put a service on a digest it ran or built; it must hold the same three rules the statement checks enforce.
  if [ "$file" = .github/scripts/rollback-cloud-run.sh ] || [ "$file" = .github/scripts/redeploy-built-digests.sh ]; then
    for needle in '-docker.pkg.dev/' '@sha256:' '--image'; do
      grep -qF -- "$needle" "$file" || { bad=$((bad + 1)); echo "$file: does not hold $needle"; }
    done
    continue
  fi
  # deploy-tryon-jobs.sh rolls the image it is given; it must refuse anything but an Artifact Registry digest, and each workflow call of it
  # is checked below as a deploy of the image it passes.
  if [ "$file" = .github/scripts/deploy-tryon-jobs.sh ]; then
    # shellcheck disable=SC2016 # literal text the script must hold
    for needle in '-docker\.pkg\.dev/' '@sha256:' '--image "$image"'; do
      grep -qF -- "$needle" "$file" || { bad=$((bad + 1)); echo "$file: does not hold $needle"; }
    done
    continue
  fi
  joined=$(sed -e ':a' -e '/\\$/{N;s/\\\n[[:space:]]*/ /;ba' -e '}' "$file") || { echo "cannot read $file" >&2; exit 1; }
  while IFS= read -r line; do
    if [[ "$line" =~ deploy-tryon-jobs\.sh[[:space:]]+\"?([^\"[:space:]]+) ]]; then
      image=${BASH_REMATCH[1]}
    else
      [[ "$line" =~ gcloud[[:space:]]+run[[:space:]]+(deploy|services[[:space:]]+update|jobs[[:space:]]+update|jobs[[:space:]]+deploy)([[:space:]]|$) ]] || continue
      [[ "$line" =~ --image[=[:space:]]+\"?([^\"[:space:]]+) ]] || continue
      image=${BASH_REMATCH[1]}
    fi
    # An image held in a variable resolves through the file's own `NAME: value` env entry.
    if [[ "$image" =~ ^\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?$ ]]; then
      name=${BASH_REMATCH[1]}
      image=$(sed -nE "s/^[[:space:]]+${name}:[[:space:]]+(.*)$/\\1/p" "$file" | head -n 1)
      [ -n "$image" ] || image="unresolved \$$name"
    fi
    checked=$((checked + 1))
    if [[ "$image" != *-docker.pkg.dev/* || "$image" != *@* || "$image" == *docker.io/* || "$image" == *mirror.gcr.io* ]]; then
      bad=$((bad + 1))
      echo "$file: statement $checked does not deploy from Artifact Registry by digest: ${image:0:140}"
    fi
  done <<<"$joined"
  first_deploy=$(grep -nE 'gcloud[[:space:]]+run[[:space:]]+(deploy|services[[:space:]]+update|jobs[[:space:]]+(update|deploy))[[:space:]].*--image' "$file" | head -n 1 | cut -d: -f1)
  if [ -n "$first_deploy" ] && [[ "$file" == .github/workflows/* ]]; then
    first_copy=$(grep -n 'copy-to-artifact-registry\.sh' "$file" | head -n 1 | cut -d: -f1)
    if [ -z "$first_copy" ] || [ "$first_copy" -gt "$first_deploy" ]; then
      bad=$((bad + 1))
      echo "$file: deploys (line $first_deploy) before copy-to-artifact-registry.sh verifies the digests in the registry"
    fi
  fi
done

retry=.github/scripts/deploy-with-retry.sh
if [ -f "$retry" ]; then
  if grep -qiE 'not found|import failed|pull|image' <<<"$(grep -E '^[[:space:]]*grep' "$retry")"; then
    bad=$((bad + 1))
    echo "$retry: retries an image Cloud Run cannot pull, which mints a failed revision per attempt"
  fi
fi

release=.github/workflows/release.yml
fit=0
if [ -f "$release" ]; then
  entry=$(grep -E '"service":"segmentation"' "$release" || true)
  if [[ "$entry" == *'"build_args":"WITH_ANNY=true"'* ]] && grep -qE '^[[:space:]]+build-args:[[:space:]]+\$\{\{ matrix\.build_args \}\}' "$release"; then
    fit=1
  else
    bad=$((bad + 1))
    echo "$release: the segmentation image is not built with WITH_ANNY=true (its SERVICES entry and the build step's build-args)"
  fi
else
  bad=$((bad + 1))
  echo "$release is missing: nothing builds the segmentation image"
fi

echo "checked $checked image deploys and $fit segmentation build with the Anny fit, $bad off Artifact Registry, retrying pull failures or without the fit"
[ "$checked" -gt 0 ] || { echo "read zero Cloud Run image deploys" >&2; exit 1; }
[ "$bad" -eq 0 ] || exit 3
