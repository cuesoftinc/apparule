#!/usr/bin/env bash
# Usage: release-journeys.sh <release tag>
# A store upload needs the customer journey proven on BOTH phones on the app it ships. This finds the newest successful
# mobile-journey run whose commit has the release commit's exact mobile/ tree, and requires both of its reports
# (artifacts mobile-journey-android and mobile-journey-ios; the run itself must have succeeded):
# each must be that phone's report, with at least 13 steps PASS, none FAIL or NOT RUN (a pass that used the driver's one connect retry counts and is shown). It fails closed: no matching run,
# a missing or expired report, a short report, or any lookup it cannot make refuses the upload. Prints run= and tested=.
# Env: GITHUB_SHA (the release commit, checked out), REPO, GH_TOKEN.
set -euo pipefail
tag=${1:-}
summary() { [ -z "${GITHUB_STEP_SUMMARY:-}" ] || echo "$*" >>"$GITHUB_STEP_SUMMARY"; }
fail() { echo "::error::$*" >&2; summary "Store upload refused: $*"; exit 1; }
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "release tag '$tag' is not vX.Y.Z"
commit=${GITHUB_SHA:-}
git cat-file -e "${commit}^{commit}" 2>/dev/null || fail "the release commit '$commit' is not in the checkout"
tree=$(git rev-parse --verify --quiet "${commit}:mobile") || fail "the release commit has no mobile/ tree"
journey=$(git rev-parse --verify --quiet "${commit}:.github/workflows/mobile-journey.yml") || fail "the release commit has no mobile-journey.yml"
runs=$(timeout 60 gh run list --repo "$REPO" --workflow mobile-journey.yml --status success --limit 100 \
  --json databaseId,headSha --jq '.[] | "\(.databaseId) \(.headSha)"') || fail "cannot list the mobile-journey runs"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
reasons=''
while read -r id sha; do
  [ -n "${sha:-}" ] || continue
  git cat-file -e "${sha}^{commit}" 2>/dev/null || timeout 60 git fetch --quiet --depth 1 origin "$sha" 2>/dev/null || continue
  [ "$(git rev-parse --verify --quiet "${sha}:mobile")" = "$tree" ] || continue
  # The journey's own workflow too: a run of an edited mobile-journey.yml on the same app proves nothing.
  [ "$(git rev-parse --verify --quiet "${sha}:.github/workflows/mobile-journey.yml")" = "$journey" ] || continue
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
    # Distinct step rows only: a repeated row never counts twice.
    passed=$(grep -F '| PASS |' "$report" | sort -u | wc -l | tr -d ' ')
    if ! grep -qxF "### Mobile journey, $title" "$report"; then
      reasons="$reasons; run $id's $phone report is not the $title's"
      ok=0
      break
    fi
    if [ "$passed" -lt 13 ] || grep -qE '\| (FAIL|NOT RUN) \|' "$report"; then
      reasons="$reasons; run $id's $phone report has $passed steps PASS, or a step FAIL or NOT RUN"
      ok=0
      break
    fi
    # A pass that used the driver's one connect retry still ran all its steps, so it counts; it is shown (coordinator).
    retry=''
    grep -qF 'Connect retried once' "$report" && retry=', after one connect retry'
    echo "$title: $passed steps PASS on run $id (${sha::12})$retry" >&2
    summary "- $title: $passed steps PASS on mobile-journey run $id (${sha::12})$retry"
  done
  if [ "$ok" -eq 1 ]; then
    echo "run=$id"
    echo "tested=$sha"
    summary "Both phones passed the customer journey on this app (mobile/ tree ${tree::12}); the upload may go ahead."
    exit 0
  fi
done <<<"$runs"
fail "no successful mobile-journey run on this app (mobile/ tree ${tree::12}) holds a 13-step PASS from both phones${reasons}; run the journey on this mobile/ tree until both phones pass, then re-run this workflow's failed jobs (no new tag)"
