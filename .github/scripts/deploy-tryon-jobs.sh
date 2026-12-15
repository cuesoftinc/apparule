#!/usr/bin/env bash
# Usage: deploy-tryon-jobs.sh <image@sha256:digest> <DD_ENV> <DD_VERSION>
# Rolls every Cloud Run job the deployed apparule-api-tryon worker starts to the worker's image, in the project and region the
# worker starts it in, then reads each job's image back. The worker's own settings name them, with the fallbacks of
# api/tryon/worker/config.py: TRYON_DRAPE_JOB in TRYON_DRAPE_JOBS_PROJECT/TRYON_DRAPE_JOBS_REGION (else the jobs' ones), and
# TRYON_BODY_JOB in TRYON_JOBS_PROJECT/TRYON_JOBS_REGION.
# Production's drape job runs on the L4 in europe-west4, apart from the services' region. Looked up in REGION it was "not
# declared" and skipped on every release, so it kept the 12 Dec image, which cannot read separates, and the 15 Dec redraw
# failed every top-and-bottom look. So a job the worker names fails the release when it is missing, outside this project,
# cannot be updated, or does not read back the image. Only a worker the stack has not declared, or one naming no job, rolls none.
# Env: REGION; PROJECT (optional: gcloud's project); GITHUB_SHA.
set -uo pipefail
[ "$#" -eq 3 ] || { echo "usage: deploy-tryon-jobs.sh <image@sha256:digest> <DD_ENV> <DD_VERSION>" >&2; exit 2; }
image=$1 dd_env=$2 dd_version=$3
: "${REGION:?REGION is empty}"
# Artifact Registry by digest only, as every deploy (scripts/check-deploy-registry.sh holds this file to it).
[[ "$image" =~ ^[a-z0-9-]+-docker\.pkg\.dev/[^@[:space:]]+@sha256:[0-9a-f]{64}$ ]] ||
  { echo "::error::no tested Artifact Registry digest to roll the try-on jobs to: '$image'" >&2; exit 1; }
project=${PROJECT:-$(gcloud config get-value project 2>/dev/null)}
[ -n "$project" ] || { echo "::error::no project: set PROJECT or gcloud's project" >&2; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)

err=$(mktemp)
trap 'rm -f "$err"' EXIT
if ! worker=$(timeout 60 gcloud run services describe apparule-api-tryon --project "$project" --region "$REGION" --format json 2>"$err"); then
  if grep -qiE 'cannot find|not found|could not be found|does not exist' "$err"; then
    echo "::notice::apparule-api-tryon is not declared in this project yet; it starts no jobs to roll"
    exit 0
  fi
  cat "$err" >&2
  echo "::error::cannot read apparule-api-tryon's settings" >&2
  exit 1
fi
setting() { jq -r --arg n "$1" '[.spec.template.spec.containers[0].env[]? | select(.name == $n) | (.value // "")][0] // ""' <<<"$worker"; }
jobs_project=$(setting TRYON_JOBS_PROJECT)
jobs_region=$(setting TRYON_JOBS_REGION)
drape_project=$(setting TRYON_DRAPE_JOBS_PROJECT)
drape_region=$(setting TRYON_DRAPE_JOBS_REGION)
jobs_project=${jobs_project:-$project}
jobs_region=${jobs_region:-$REGION}

failed=0
roll() { # setting, job, project, region
  local setting=$1 job=$2 job_project=$3 job_region=$4 got
  if [ -z "$job" ]; then
    echo "::notice::apparule-api-tryon sets no $setting; no job to roll for it"
    return 0
  fi
  if [ "$job_project" != "$project" ]; then
    echo "::error::$setting $job runs in $job_project, outside $project: this release cannot roll it, so it would keep its old image" >&2
    failed=1
    return 0
  fi
  echo "Rolling $job ($job_project, $job_region) to $image"
  "$here/deploy-with-retry.sh" gcloud run jobs update "$job" --project "$job_project" --region "$job_region" --image "$image" \
    --update-env-vars "DD_VERSION=${dd_version},DD_GIT_COMMIT_SHA=${GITHUB_SHA:-},DD_ENV=${dd_env},DD_SERVICE=${job},DD_TRACE_REMOVE_INTEGRATION_SERVICE_NAMES_ENABLED=true" --quiet ||
    { echo "::error::$job ($job_region) was not rolled; the worker would start it on its old image" >&2; failed=1; return 0; }
  got=$(timeout 60 gcloud run jobs describe "$job" --project "$job_project" --region "$job_region" --format 'value(spec.template.spec.template.spec.containers[0].image)')
  if [ "$got" != "$image" ]; then
    echo "::error::$job ($job_region) reads back '$got', not $image" >&2
    failed=1
    return 0
  fi
  echo "$job ($job_region) runs $image"
}
roll TRYON_DRAPE_JOB "$(setting TRYON_DRAPE_JOB)" "${drape_project:-$jobs_project}" "${drape_region:-$jobs_region}"
roll TRYON_BODY_JOB "$(setting TRYON_BODY_JOB)" "$jobs_project" "$jobs_region"
exit "$failed"
