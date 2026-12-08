#!/usr/bin/env bash
# Usage: assert-production-target.sh <version> <project> <production project>
# Refuses any run but a published release of a vX.Y.Z tag aimed at the production project, whatever the environment allows.
set -euo pipefail
[ "$#" -eq 3 ] || { echo "usage: assert-production-target.sh <version> <project> <production project>" >&2; exit 2; }
version=$1
project=$2
production=$3
fail() { echo "::error::$*" >&2; exit 1; }
[ "${GITHUB_EVENT_NAME:-}" = release ] || fail "production deploys run only on a published release, not '${GITHUB_EVENT_NAME:-}'"
[[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "release version '$version' is not vX.Y.Z"
[ "${GITHUB_REF:-}" = "refs/tags/$version" ] || fail "ref '${GITHUB_REF:-}' is not refs/tags/$version"
[ -n "$production" ] || fail "no production project named"
[ "$project" = "$production" ] || fail "GCP_PROJECT_ID '$project' is not the production project '$production'"
echo "release $version deploys to $project"
