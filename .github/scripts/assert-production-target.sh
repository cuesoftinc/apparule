#!/usr/bin/env bash
# Usage: assert-production-target.sh <version> <project> <production project> <web project> <web backend>
# Refuses any run but a published release of a vX.Y.Z tag aimed at the production project, whatever the environment allows,
# and any release whose web rollout variables are missing, before a single service is touched.
set -euo pipefail
[ "$#" -eq 5 ] || {
  echo "usage: assert-production-target.sh <version> <project> <production project> <web project> <web backend>" >&2
  exit 2
}
version=$1
project=$2
production=$3
web_project=$4
web_backend=$5
fail() { echo "::error::$*" >&2; exit 1; }
[ "${GITHUB_EVENT_NAME:-}" = release ] || fail "production deploys run only on a published release, not '${GITHUB_EVENT_NAME:-}'"
[[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "release version '$version' is not vX.Y.Z"
[ "${GITHUB_REF:-}" = "refs/tags/$version" ] || fail "ref '${GITHUB_REF:-}' is not refs/tags/$version"
[ -n "$production" ] || fail "no production project named"
[ "$project" = "$production" ] || fail "GCP_PROJECT_ID '$project' is not the production project '$production'"
[ -n "$web_project" ] || fail "the Production environment has no FIREBASE_PROJECT_ID variable (cuesoft-iac apparule stack)"
[ "$web_project" = "$production" ] || fail "FIREBASE_PROJECT_ID '$web_project' is not the production project '$production'"
[ -n "$web_backend" ] || fail "the Production environment has no FIREBASE_APPHOSTING_BACKEND_ID variable (cuesoft-iac apparule stack)"
echo "release $version deploys to $project, the web to backend $web_backend"
