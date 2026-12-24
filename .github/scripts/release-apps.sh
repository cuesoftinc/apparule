#!/usr/bin/env bash
# Usage: release-apps.sh
# Prints ship=true|false and reason=<one line> for $GITHUB_OUTPUT: whether this release ships the phone apps. A release
# ships them only when its notes hold the line "Apps: ship" on its own (outside code fences, and no other "Apps:" line);
# anything else, empty notes included, is a server-only release and neither store builds. Add it BEFORE publishing: the run
# reads the notes as published, and editing them later ships nothing (publish a new release instead). It fails closed: an event file it cannot read, or one that is not a
# release, fails the job, so nothing reaches a store. v1.2.35 (24 Dec 2026) found that a server-only release would have
# shipped an unchanged app, because the store workflows built whenever mobile/ had changed.
# Env: GITHUB_EVENT_PATH (the release event).
set -euo pipefail
fail() { echo "::error::$*" >&2; exit 1; }
event=${GITHUB_EVENT_PATH:-}
[ -n "$event" ] && [ -r "$event" ] || fail "cannot read the release event (GITHUB_EVENT_PATH)"
notes=$(jq -er 'if (.release | type) == "object" then (.release.body // "") else error("not a release event") end' "$event") ||
  fail "the event is not a readable release event"
# Outside code fences, exactly one line may start with "Apps:", and it must be "Apps: ship"; a second or contradicting line
# (Apps: no) is server only.
verdict=$(awk '
  # A fence closes only with its own character, at least as long (CommonMark); indented 4+ spaces is code, not a marker.
  match($0, /^ ? ? ?(```+|~~~+)/) {
    run = substr($0, RSTART, RLENGTH); sub(/^ +/, "", run); ch = substr(run, 1, 1)
    if (!fence) { fence = ch; flen = length(run); next }
    if (ch == fence && length(run) >= flen && $0 ~ /^ ? ? ?(```+|~~~+)[[:space:]]*$/) { fence = ""; next }
  }
  fence != "" { next }
  /^ ? ? ?Apps:/ { n++; if ($0 ~ /^ ? ? ?Apps: ship[[:space:]]*$/) yes++ }
  END { print (n == 1 && yes == 1) ? "ship" : "no" }' <<<"${notes//$'\r'/}")
if [ "$verdict" = ship ]; then
  echo "ship=true"
  echo "reason=the release notes say Apps: ship"
else
  echo "ship=false"
  echo "reason=a server-only release: its notes do not say Apps: ship"
fi
