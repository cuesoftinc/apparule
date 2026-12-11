#!/usr/bin/env bash
# Usage: production-release-images.sh <release tag>
# After assert-production-release.sh: finds the newest successful staging release run (release.yml, push to main) on the
# release commit or an ancestor of it (a push to main or a manual run of release.yml) whose api/ tree is the release's, downloads the digests that run read back from
# its Cloud Run services (artifact staging-digests, record-staging-digests.sh) and prints version=, tested=, run= and
# <service>=<digest> lines. It reads no registry and falls back to no older run. Messages go to stderr.
# Every service is required: one the record lacks refuses the release, and nothing is left out. A service on the record's
# unstaged= line was built at the tested commit but never ran in staging (no staging service); it is promoted with a warning.
# Env: GITHUB_SHA, REPO, GH_TOKEN; SERVICES (every API service, each required).
set -euo pipefail
tag=${1:-}
services=${SERVICES:-common moderation uploads segmentation commerce media realtime live-provider tryon}
fail() { echo "::error::$*" >&2; exit 1; }

[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "release tag '$tag' is not vX.Y.Z"
commit=${GITHUB_SHA:-}
git cat-file -e "${commit}^{commit}" 2>/dev/null || fail "the release commit '$commit' is not in the checkout"

runs=$({
  for event in push workflow_dispatch; do
    timeout 60 gh run list --repo "$REPO" --workflow release.yml --branch main --event "$event" --status success \
      --limit 100 --json databaseId,headSha,createdAt || exit 1
  done
} | jq -rs 'add | sort_by(.createdAt) | reverse | .[] | "\(.databaseId) \(.headSha)"') || fail "cannot list the staging release runs"
tested=""
run=""
while read -r id sha; do
  [ -n "${sha:-}" ] || continue
  git cat-file -e "${sha}^{commit}" 2>/dev/null || continue
  git merge-base --is-ancestor "$sha" "$commit" || continue
  tested=$sha
  run=$id
  break
done <<<"$runs"
[ -n "$tested" ] || fail "no successful staging release ran on $tag or an ancestor of it"
git diff --quiet "$tested" "$commit" -- api .dockerignore ||
  fail "api/ changed after the staging release of ${tested::12}; let that change reach staging, then cut the release"

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
timeout 120 gh run download "$run" --repo "$REPO" --name staging-digests --dir "$dir" >&2 ||
  fail "staging run $run (${tested::12}) recorded no digests (artifact staging-digests); let a staging release that records them run, then cut the release"
record="$dir/staging-digests.txt"
[ -f "$record" ] || fail "staging run $run's artifact staging-digests holds no staging-digests.txt"
recorded=$(sed -n 's/^commit=//p' "$record")
[ "$recorded" = "$tested" ] || fail "staging run $run recorded digests for '$recorded', not $tested"
echo "staging run $run released ${tested::12}, an ancestor of $tag with the same api/ tree" >&2

echo "version=$tag"
echo "tested=$tested"
echo "run=$run"
unstaged=" $(sed -n 's/^unstaged=//p' "$record") "
count=0
for svc in $services; do
  digest=$(sed -n "s/^${svc}=//p" "$record")
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "staging run $run recorded no single digest for $svc"
  echo "${svc}=${digest}"
  if [[ "$unstaged" == *" $svc "* ]]; then
    echo "::warning::$svc: staging has no such service; promoting the image built at ${tested::12} ($digest)" >&2
  else
    echo "$svc: staging ran $digest" >&2
  fi
  count=$((count + 1))
done
[ "$count" -gt 0 ] || fail "no services named"
