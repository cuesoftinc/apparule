#!/usr/bin/env bash
# Runs .github/scripts/release-apps.sh (does a release ship the phone apps?) against release events, and
# .github/scripts/release-changes.sh with SHIPPED_ONLY=1 (the store workflows' base) against a scratch git repository and a
# stub gh. Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
apps="$root/.github/scripts/release-apps.sh"
changes="$root/.github/scripts/release-changes.sh"
[ -x "$apps" ] && [ -x "$changes" ] || { echo "missing $apps or $changes" >&2; exit 1; }
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
passed=0 failed=0
check() { # <name> <want status> <text the output must hold> <command...>
  local name=$1 want=$2 text=$3 out status
  shift 3
  out=$("$@" 2>&1)
  status=$?
  if [ "$status" -eq "$want" ] && grep -qF -- "$text" <<<"$out"; then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name: exit $status (want $want), output:"; sed 's/^/     /' <<<"$out"
  fi
}
event() { # <file> <release body as a JSON value>
  printf '{"action":"released","release":{"tag_name":"v1.2.3","body":%s}}\n' "$2" >"$work/$1"
}
ship() { GITHUB_EVENT_PATH="$work/$1" "$apps"; }

# A release is server only unless its notes say "Apps: ship" on a line of its own.
event plain '"Server fixes only."'
check "notes without the marker are server only" 0 "ship=false" ship plain
event empty '""'
check "empty notes are server only" 0 "ship=false" ship empty
event null 'null'
check "no notes at all are server only" 0 "ship=false" ship null
event yes '"Fixes.\r\n\r\nApps: ship\r\n"'
check "Apps: ship on its own line ships" 0 "ship=true" ship yes
event spaced '"  Apps: ship  "'
check "Apps: ship with surrounding spaces ships" 0 "ship=true" ship spaced
event inline '"We will not say Apps: ship here."'
check "Apps: ship inside a sentence is server only" 0 "ship=false" ship inline
event lower '"apps: ship"'
check "a lower-case marker is server only" 0 "ship=false" ship lower
event no '"Apps: no"'
check "Apps: no is server only" 0 "ship=false" ship no
# Fails closed: an event it cannot read, or one that is not a release, stops the job.
check "a missing event fails" 1 "cannot read the release event" env GITHUB_EVENT_PATH="$work/none.json" "$apps"
check "no event path fails" 1 "cannot read the release event" env -u GITHUB_EVENT_PATH "$apps"
printf 'not json' >"$work/broken"
check "an unreadable event fails" 1 "not a readable release event" ship broken
printf '{"ref":"refs/heads/main"}' >"$work/push"
check "an event that is not a release fails" 1 "not a readable release event" ship push

# release-changes.sh with SHIPPED_ONLY=1: a server-only release is never the base, so its app changes go with the next.
mkdir -p "$work/bin" "$work/repo"
cat >"$work/bin/gh" <<'STUB'
#!/usr/bin/env bash
# release list: $STATE/released; run list: $STATE/succeeded; api releases: the script's own --jq over $STATE/releases.json
# (fail-api makes it fail).
case "$1 $2" in
  "release list") cat "$STATE/released" ;;
  "run list") cat "$STATE/succeeded" ;;
  "api --paginate")
    [ -f "$STATE/fail-api" ] && exit 1
    expr=''
    while [ "$#" -gt 0 ]; do [ "$1" = --jq ] && expr=$2; shift; done
    [ -n "$expr" ] || exit 1
    jq -r "$expr" "$STATE/releases.json" ;;
  *) echo "unexpected gh $*" >&2; exit 1 ;;
esac
STUB
chmod +x "$work/bin/gh"
cd "$work/repo" || exit 1
git init --quiet -b main && git config user.email t@example.invalid && git config user.name test
mkdir -p mobile api && echo one >mobile/app && echo one >api/svc && git add . && git commit --quiet -m one && git tag v1.0.0
echo two >mobile/app && git commit --quiet -am "app change" && git tag v1.0.1
echo two >api/svc && git commit --quiet -am "server change" && git tag v1.0.2
git clone --quiet --bare "$work/repo" "$work/origin.git" && git remote add origin "$work/origin.git"
mkdir -p "$work/state"
printf 'v1.0.2\nv1.0.1\nv1.0.0\n' >"$work/state/released"
printf 'v1.0.1\nv1.0.0\n' >"$work/state/succeeded" # v1.0.1 was a server-only release; its store runs succeeded as skipped
# v1.0.0 shipped (CRLF notes, as GitHub stores them); v1.0.1 was server only (the marker only inside a sentence); a draft
# that says Apps: ship never counts.
printf '%s' '[{"tag_name":"v1.0.2","draft":false,"body":"Server."},{"tag_name":"v1.0.1","draft":false,"body":"Not Apps: ship yet."},{"tag_name":"v1.0.0","draft":false,"body":"First.\r\nApps: ship\r\n"},{"tag_name":"v0.9.9","draft":true,"body":"Apps: ship"}]' >"$work/state/releases.json"
base() { PATH="$work/bin:$PATH" STATE="$work/state" GITHUB_REPOSITORY=o/r SHIPPED_ONLY="$1" "$changes" v1.0.2 store.yml mobile/; }
check "a server-only release is not the base: the app change since the last shipped release builds" 0 "changed=true" base 1
check "the base is the last release that shipped" 0 "base=v1.0.0" base 1
check "without SHIPPED_ONLY the newest successful run is the base" 0 "base=v1.0.1" base 0
check "without SHIPPED_ONLY that hides the app change" 0 "changed=false" base 0
printf '%s' '[{"tag_name":"v1.0.1","draft":false,"body":null},{"tag_name":"v1.0.0","draft":false,"body":""}]' >"$work/state/releases.json"
check "no release ever shipped: everything builds" 0 "reason=no earlier release that shipped the apps" base 1
touch "$work/state/fail-api"
check "a failed lookup of shipped releases fails the job" 1 "cannot list which releases shipped the apps" base 1

echo "ran $((passed + failed)) release apps cases, $failed failed"
[ "$failed" -eq 0 ] || exit 3
