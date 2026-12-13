#!/usr/bin/env bash
# Usage: assert-production-release.sh <release tag>
# Refuses unless the run is the release event of a vX.Y.Z tag that is the run's commit and a commit of main. It runs from
# main's checkout, never the tag's, and before any registry sign-in (scripts/check-production-release.sh).
# Env: GITHUB_EVENT_NAME, GITHUB_REF, GITHUB_SHA.
set -euo pipefail
tag=${1:-}
fail() { echo "::error::$*" >&2; exit 1; }

[ "${GITHUB_EVENT_NAME:-}" = release ] || fail "production releases run only on a published release, not '${GITHUB_EVENT_NAME:-}'"
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "release tag '$tag' is not vX.Y.Z"
[ "${GITHUB_REF:-}" = "refs/tags/$tag" ] || fail "ref '${GITHUB_REF:-}' is not refs/tags/$tag"
timeout 120 git fetch --no-tags --quiet origin "+refs/tags/${tag}:refs/tags/${tag}" +refs/heads/main:refs/remotes/origin/main ||
  fail "cannot fetch $tag and main"
commit=$(git rev-parse --verify --quiet "refs/tags/${tag}^{commit}") || fail "tag $tag is not on origin"
[ "$commit" = "${GITHUB_SHA:-}" ] || fail "tag $tag is $commit, the run is on '${GITHUB_SHA:-}'"
git merge-base --is-ancestor "$commit" refs/remotes/origin/main || fail "tag $tag ($commit) is not a commit of main"
echo "release $tag is $commit, a commit of main"
