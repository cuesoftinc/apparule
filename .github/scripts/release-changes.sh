#!/usr/bin/env bash
# Usage: release-changes.sh <release tag> <workflow file> <path>...
# Prints changed=true|false, base=<tag or none> and reason=<one line> for $GITHUB_OUTPUT: whether any of the paths changed
# between the release tag and the base, the newest earlier published vX.Y.Z release (not a draft or prerelease) that is an
# ancestor of the tag and whose run of the same workflow succeeded. A release whose run failed is never the base, so its
# changes ship with the next one; with no such release (the first tag run of a workflow) everything runs. With
# SHIPPED_JOB=<job name> (the store workflows: their upload job) the base must also be a release whose run ran that job to
# success: a server-only release (release-apps.sh) uploaded no app, so the app changes since the last real upload still go
# with the next. It is read from the runs, never from release notes, which can be edited after publishing.
# Env: GH_TOKEN, GITHUB_REPOSITORY, SHIPPED_JOB. Runs after the release gate, which has checked the tag is the run's commit on main.
set -euo pipefail
tag=${1:?release tag}
workflow=${2:?workflow file}
shift 2
[ "$#" -gt 0 ] || { echo "::error::no paths to compare" >&2; exit 1; }
fail() { echo "::error::$*" >&2; exit 1; }
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "release tag '$tag' is not vX.Y.Z"

timeout 120 git fetch --quiet --force --tags origin || fail "cannot fetch the release tags"
commit=$(git rev-parse --verify --quiet "refs/tags/${tag}^{commit}") || fail "tag $tag is not on origin"

released=$(gh release list --repo "$GITHUB_REPOSITORY" --exclude-drafts --exclude-pre-releases --limit 500 --json tagName --jq '.[].tagName') ||
  fail "cannot list the published releases"
# A release run's head branch is its tag.
succeeded=$(gh run list --repo "$GITHUB_REPOSITORY" --workflow "$workflow" --event release --status success --limit 500 --json headBranch,databaseId --jq '.[] | "\(.headBranch) \(.databaseId)"') ||
  fail "cannot list the successful runs of $workflow"

# uploaded <tag>: one of the tag's successful runs ran the upload job to success.
uploaded() {
  local id jobs
  while read -r _ id; do
    jobs=$(timeout 120 gh run view "$id" --repo "$GITHUB_REPOSITORY" --json jobs --jq '.jobs[] | "\(.conclusion)|\(.name)"' </dev/null) ||
      fail "cannot read the jobs of run $id"
    grep -qxF -- "success|$SHIPPED_JOB" <<<"$jobs" && return 0
  done < <(awk -v tag="$1" '$1 == tag' <<<"$succeeded")
  return 1
}

base=none
while IFS= read -r candidate; do
  [ -n "$candidate" ] && [ "$candidate" != "$tag" ] || continue
  awk -v tag="$candidate" '$1 == tag { found = 1 } END { exit !found }' <<<"$succeeded" || continue
  [ -z "${SHIPPED_JOB:-}" ] || uploaded "$candidate" || continue
  earlier=$(git rev-parse --verify --quiet "refs/tags/${candidate}^{commit}") || continue
  [ "$earlier" != "$commit" ] || continue
  git merge-base --is-ancestor "$earlier" "$commit" || continue
  base=$candidate
  break
done < <(grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' <<<"$released" | sort -t. -k1.2,1nr -k2,2nr -k3,3nr)

if [ "$base" = none ]; then
  echo "changed=true"
  echo "base=none"
  if [ -n "${SHIPPED_JOB:-}" ]; then
    echo "reason=no earlier release of $workflow ran '$SHIPPED_JOB' to success, so everything ships"
  else
    echo "reason=no earlier release of $workflow succeeded, so everything ships"
  fi
  exit 0
fi

count=$(git diff --name-only "$base" "$commit" -- "$@" | wc -l | tr -d ' ')
echo "base=$base"
if [ "$count" -gt 0 ]; then
  echo "changed=true"
  echo "reason=$count files under $* changed since $base"
else
  echo "changed=false"
  echo "reason=nothing under $* changed since $base"
fi
