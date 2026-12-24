#!/usr/bin/env bash
# Runs .github/scripts/release-apps.sh (does a release ship the phone apps?) against release events, and
# .github/scripts/release-changes.sh with SHIPPED_JOB (the store workflows' base) against a scratch git repository and a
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
# Outside code fences, exactly one "Apps:" line, and it must say ship.
event fenced '"To ship apps, add:\n```\nApps: ship\n```\nServer only."'
check "Apps: ship inside a code fence is server only" 0 "ship=false" ship fenced
event contradict '"Apps: ship\nApps: no"'
check "Apps: ship with a contradicting Apps: line is server only" 0 "ship=false" ship contradict
event twice '"Apps: ship\nApps: ship"'
check "two Apps: lines are server only" 0 "ship=false" ship twice
event afterfence '"```\nApps: no\n```\nApps: ship"'
check "Apps: ship outside a fence ships even with another inside it" 0 "ship=true" ship afterfence
event mixed '"```\n~~~\nApps: ship\n```"'
check "a ~~~ line inside a backtick fence does not close it" 0 "ship=false" ship mixed
event indented '"Notes:\n\n    Apps: ship"'
check "an indented code block is not the marker" 0 "ship=false" ship indented
event info '"```bash\necho hi\n```\nApps: ship"'
check "Apps: ship after a closed fence with an info string ships" 0 "ship=true" ship info
# Fails closed: an event it cannot read, or one that is not a release, stops the job.
check "a missing event fails" 1 "cannot read the release event" env GITHUB_EVENT_PATH="$work/none.json" "$apps"
check "no event path fails" 1 "cannot read the release event" env -u GITHUB_EVENT_PATH "$apps"
printf 'not json' >"$work/broken"
check "an unreadable event fails" 1 "not a readable release event" ship broken
printf '{"ref":"refs/heads/main"}' >"$work/push"
check "an event that is not a release fails" 1 "not a readable release event" ship push

# release-changes.sh with SHIPPED_JOB: the base is the newest release whose run ran the upload job to success, read from the
# runs, never from the notes. A server-only release (its run succeeded, the upload job skipped) is never the base.
mkdir -p "$work/bin" "$work/repo"
cat >"$work/bin/gh" <<'STUB'
#!/usr/bin/env bash
# The script's own --jq runs over JSON fixtures: release list -> $STATE/released (lines), run list -> $STATE/runs.json,
# run view <id> -> $STATE/jobs-<id>.json (missing file = the lookup fails).
expr=''
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do [ "${args[$i]}" = --jq ] && expr=${args[$((i + 1))]}; done
case "$1 $2" in
  "release list") cat "$STATE/released" ;;
  "run list") jq -r "$expr" "$STATE/runs.json" ;;
  "run view") [ -f "$STATE/jobs-$3.json" ] || exit 1; jq -r "$expr" "$STATE/jobs-$3.json" ;;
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
up='mobile · Android bundle to Google Play'
# v1.0.1 was server only: its run succeeded, the upload job was skipped. v1.0.0 uploaded.
printf '%s' '[{"headBranch":"v1.0.1","databaseId":11},{"headBranch":"v1.0.0","databaseId":10}]' >"$work/state/runs.json"
printf '{"jobs":[{"name":"mobile · Android release skipped","conclusion":"success"},{"name":"%s","conclusion":"skipped"}]}' "$up" >"$work/state/jobs-11.json"
printf '{"jobs":[{"name":"mobile · Android release skipped","conclusion":"skipped"},{"name":"%s","conclusion":"success"}]}' "$up" >"$work/state/jobs-10.json"
base() { PATH="$work/bin:$PATH" STATE="$work/state" GITHUB_REPOSITORY=o/r SHIPPED_JOB="$1" "$changes" v1.0.2 store.yml mobile/; }
check "a release that uploaded nothing is not the base: the app change since the last upload builds" 0 "changed=true" base "$up"
check "the base is the last release that uploaded" 0 "base=v1.0.0" base "$up"
check "without SHIPPED_JOB the newest successful run is the base" 0 "base=v1.0.1" base ""
check "without SHIPPED_JOB that hides the app change" 0 "changed=false" base ""
check "an upload job of another name never counts" 0 "reason=no earlier release of store.yml ran 'mobile · iOS archive to TestFlight' to success" base "mobile · iOS archive to TestFlight"
# Two runs of one tag: the later one uploaded, the earlier one did not (a re-published or re-run release).
printf '%s' '[{"headBranch":"v1.0.1","databaseId":11},{"headBranch":"v1.0.1","databaseId":12},{"headBranch":"v1.0.0","databaseId":10}]' >"$work/state/runs.json"
printf '{"jobs":[{"name":"%s","conclusion":"success"}]}' "$up" >"$work/state/jobs-12.json"
check "a tag counts when any of its successful runs uploaded" 0 "base=v1.0.1" base "$up"
printf '%s' '[{"headBranch":"v1.0.1","databaseId":11},{"headBranch":"v1.0.0","databaseId":10}]' >"$work/state/runs.json"
printf '{"jobs":[{"name":"%s","conclusion":"failure"}]}' "$up" >"$work/state/jobs-10.json"
check "a failed upload is not the base: everything builds" 0 "changed=true" base "$up"
mv "$work/state/jobs-11.json" "$work/state/jobs-11.gone"
check "a run whose jobs cannot be read fails the job" 1 "cannot read the jobs of run 11" base "$up"

echo "ran $((passed + failed)) release apps cases, $failed failed"
[ "$failed" -eq 0 ] || exit 3
