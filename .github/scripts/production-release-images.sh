#!/usr/bin/env bash
# Usage: production-release-images.sh <release tag>
# Proves the release is a vX.Y.Z tag on main, finds the newest successful staging release run (release.yml, push to main)
# on an ancestor of the tag whose api/ tree is the tag's, and prints version=, tested= and <service>=<digest> lines: the
# Docker Hub digests that run deployed to staging. Messages go to stderr; nothing is built or pushed.
# Env: GITHUB_REF, GITHUB_SHA, REPO, GH_TOKEN; SOURCE_PREFIX (default docker.io/cuesoft), SERVICES (the five APIs).
set -euo pipefail
tag=${1:-}
source_prefix=${SOURCE_PREFIX:-docker.io/cuesoft}
services=${SERVICES:-common moderation uploads segmentation commerce}
fail() { echo "::error::$*" >&2; exit 1; }

[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "release tag '$tag' is not vX.Y.Z"
[ "${GITHUB_REF:-}" = "refs/tags/$tag" ] || fail "ref '${GITHUB_REF:-}' is not refs/tags/$tag"
commit=$(git rev-parse --verify --quiet "refs/tags/${tag}^{commit}") || fail "tag $tag is not in the checkout"
[ "$commit" = "${GITHUB_SHA:-}" ] || fail "tag $tag is $commit, the run is on '${GITHUB_SHA:-}'"
timeout 120 git fetch --no-tags --quiet origin +refs/heads/main:refs/remotes/origin/main || fail "cannot fetch main"
git merge-base --is-ancestor "$commit" refs/remotes/origin/main || fail "tag $tag ($commit) is not a commit of main"

runs=$(timeout 60 gh run list --repo "$REPO" --workflow release.yml --branch main --event push --status success \
  --limit 100 --json headSha --jq '.[].headSha') || fail "cannot list the staging release runs"
tested=""
while read -r sha; do
  [ -n "$sha" ] || continue
  git cat-file -e "${sha}^{commit}" 2>/dev/null || continue
  git merge-base --is-ancestor "$sha" "$commit" || continue
  tested=$sha
  break
done <<<"$runs"
[ -n "$tested" ] || fail "no successful staging release ran on $tag or an ancestor of it"
git diff --quiet "$tested" "$commit" -- api .dockerignore ||
  fail "api/ changed after the staging release of ${tested::12}; let that change reach staging, then cut the release"
echo "staging released ${tested::12}, an ancestor of $tag with the same api/ tree" >&2

echo "version=$tag"
echo "tested=$tested"
count=0
for svc in $services; do
  ref="${source_prefix}/apparule-api-${svc}:${tested::12}"
  digest=$(docker buildx imagetools inspect "$ref" --format '{{json .Manifest}}' 2>/dev/null | jq -r '.digest // empty' || true)
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "no digest for $ref"
  echo "${svc}=${digest}"
  echo "$svc: $ref is $digest" >&2
  count=$((count + 1))
done
[ "$count" -gt 0 ] || fail "no services named"
