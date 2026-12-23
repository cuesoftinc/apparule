#!/usr/bin/env bash
# Usage: release-journeys.sh <release tag>
# A store upload needs the customer journey proven on BOTH phones on the app it ships. This finds the newest successful
# mobile-journey run whose commit has the release commit's exact mobile/ tree, and requires both of its reports
# (artifacts mobile-journey-android and mobile-journey-ios, which the journey uploads only once that phone's check passed):
# each must be that phone's report, with at least 13 steps PASS, none FAIL or NOT RUN, and no connect retry. It fails closed: no matching run,
# a missing or expired report, a short report, or any lookup it cannot make refuses the upload. Prints run= and tested=.
# Env: GITHUB_SHA (the release commit, checked out), REPO, GH_TOKEN.
set -euo pipefail
tag=${1:-}
fail() { echo "::error::$*" >&2; exit 1; }
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "release tag '$tag' is not vX.Y.Z"
commit=${GITHUB_SHA:-}
git cat-file -e "${commit}^{commit}" 2>/dev/null || fail "the release commit '$commit' is not in the checkout"
tree=$(git rev-parse --verify --quiet "${commit}:mobile") || fail "the release commit has no mobile/ tree"
runs=$(timeout 60 gh run list --repo "$REPO" --workflow mobile-journey.yml --status success --limit 100 \
  --json databaseId,headSha --jq '.[] | "\(.databaseId) \(.headSha)"') || fail "cannot list the mobile-journey runs"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
reasons=''
while read -r id sha; do
  [ -n "${sha:-}" ] || continue
  git cat-file -e "${sha}^{commit}" 2>/dev/null || timeout 60 git fetch --quiet --depth 1 origin "$sha" 2>/dev/null || continue
  [ "$(git rev-parse --verify --quiet "${sha}:mobile")" = "$tree" ] || continue
  ok=1
  for phone in android ios; do
    case $phone in android) title='Android emulator' ;; ios) title='iOS simulator' ;; esac
    report="$dir/$id-$phone/journey.md"
    if ! timeout 120 gh run download "$id" --repo "$REPO" --name "mobile-journey-$phone" --dir "$dir/$id-$phone" >/dev/null 2>&1 ||
      [ ! -f "$report" ]; then
      reasons="$reasons; run $id (${sha::12}) has no $phone report (missing or expired)"
      ok=0
      break
    fi
    passed=$(grep -c '| PASS |' "$report") || passed=0
    if ! grep -qxF "### Mobile journey, $title" "$report"; then
      reasons="$reasons; run $id's $phone report is not the $title's"
      ok=0
      break
    fi
    # A run that needed the driver's connect retry is not a clean pass (coordinator, 23 Dec 2026).
    if grep -qF 'Connect retried once' "$report"; then
      reasons="$reasons; run $id's $phone report needed the connect retry, which is not a clean pass"
      ok=0
      break
    fi
    if [ "$passed" -lt 13 ] || grep -qE '\| (FAIL|NOT RUN) \|' "$report"; then
      reasons="$reasons; run $id's $phone report has $passed steps PASS, or a step FAIL or NOT RUN"
      ok=0
      break
    fi
    echo "$title: $passed steps PASS on run $id (${sha::12})" >&2
  done
  if [ "$ok" -eq 1 ]; then
    echo "run=$id"
    echo "tested=$sha"
    exit 0
  fi
done <<<"$runs"
fail "no successful mobile-journey run on this app (mobile/ tree ${tree::12}) holds a 13-step PASS from both phones${reasons}; run the journey on the release branch and wait for both phones to pass"
