#!/usr/bin/env bash
# Usage: deploy-if-exists.sh <service> <image@sha256:digest> <deploy command...>
# Runs the deploy command (through deploy-with-retry.sh) when the Cloud Run service exists in REGION (and PROJECT, when
# set). A service that exists but has no image digest fails: nothing is skipped silently. A service the stack has not
# created yet (a flag still off) is skipped with a notice, unless REQUIRE_DECLARED=1, which fails it too. A deployed
# service is appended to DEPLOYED_FILE as "<service> <image>", which the read-back steps read.
# DEPLOY_KIND=jobs does the same for a Cloud Run job (gcloud run jobs describe); a job has no revision to read back, so it is not listed,
# and REQUIRE_DECLARED does not apply to it.
# Env: REGION, DEPLOYED_FILE; PROJECT (optional); DEPLOY_KIND (services by default, or jobs); REQUIRE_DECLARED (1 to fail an undeclared service).
set -uo pipefail
[ "$#" -ge 3 ] || { echo "usage: deploy-if-exists.sh <service> <image@sha256:digest> <deploy command...>" >&2; exit 2; }
service=$1
image=$2
shift 2
: "${REGION:?REGION is empty}"
kind=${DEPLOY_KIND:-services}
[ "$kind" = services ] || [ "$kind" = jobs ] || { echo "DEPLOY_KIND must be services or jobs" >&2; exit 2; }
[ "$kind" = jobs ] || : "${DEPLOYED_FILE:?DEPLOYED_FILE is empty}"
here=$(cd "$(dirname "$0")" && pwd)
scope=(--region "$REGION")
[ -z "${PROJECT:-}" ] || scope+=(--project "$PROJECT")

have_digest=0
[[ "$image" =~ @sha256:[0-9a-f]{64}$ ]] && have_digest=1

err=$(mktemp)
trap 'rm -f "$err"' EXIT
if timeout 60 gcloud run "$kind" describe "$service" "${scope[@]}" --format 'value(metadata.name)' >/dev/null 2>"$err"; then
  [ "$have_digest" -eq 1 ] || { echo "::error::$service exists but there is no tested digest to deploy to it; it would keep running its old image" >&2; exit 1; }
  "$here/deploy-with-retry.sh" "$@" || exit $?
  [ "$kind" = jobs ] || echo "$service $image" >> "$DEPLOYED_FILE"
elif grep -qiE 'cannot find|not found|could not be found|does not exist' "$err"; then
  if [ "$kind" = services ] && [ "${REQUIRE_DECLARED:-}" = 1 ]; then
    echo "::error::$service is not declared in this project, and this release requires it" >&2
    exit 1
  fi
  echo "::notice::$service is not declared in this project yet; skipped"
else
  cat "$err" >&2
  echo "::error::cannot read $service" >&2
  exit 1
fi
