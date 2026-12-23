#!/usr/bin/env bash
# Runs .github/scripts/release-journeys.sh (the store uploads' both-phones journey gate) against a scratch git repository
# and a stub gh. Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
gate="$root/.github/scripts/release-journeys.sh"
[ -x "$gate" ] || { echo "missing $gate" >&2; exit 1; }
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/bin" "$work/repo"
# gh: run list prints $STATE/runs ("<id> <sha>" lines, newest first; a file named fail-list makes it fail);
# run download copies $STATE/artifact-<id>-<name>/ into --dir, and fails when there is none.
cat >"$work/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "run list")
    [ -f "$STATE/fail-list" ] && exit 1
    cat "$STATE/runs" ;;
  "run download")
    id=$3 name='' dir=''
    shift 3
    while [ "$#" -gt 0 ]; do
      case $1 in --name) name=$2; shift ;; --dir) dir=$2; shift ;; esac
      shift
    done
    [ -d "$STATE/artifact-$id-$name" ] || exit 1
    mkdir -p "$dir" && cp -R "$STATE/artifact-$id-$name/." "$dir/" ;;
  *) echo "unexpected gh $*" >&2; exit 1 ;;
esac
STUB
chmod +x "$work/bin/gh"

cd "$work/repo" || exit 1
git init --quiet && git config user.email t@example.invalid && git config user.name test
mkdir -p mobile .github/workflows && echo one >mobile/app && echo journey >.github/workflows/mobile-journey.yml
git add mobile .github && git commit --quiet -m app
app=$(git rev-parse HEAD)
echo two >mobile/app && git commit --quiet -am changed
changed=$(git rev-parse HEAD)
git checkout --quiet "$changed~1" && echo edited >.github/workflows/mobile-journey.yml && git commit --quiet -am "edited journey"
edited=$(git rev-parse HEAD)
git checkout --quiet "$app"

report() { # <dir> <title> <pass count> [extra row]
  mkdir -p "$1"
  {
    echo "### Mobile journey, $2"
    echo
    echo '| Step | Result | Detail |'
    echo '| --- | --- | --- |'
    for i in $(seq 1 "$3"); do echo "| step $i | PASS |  |"; done
    [ -z "${4:-}" ] || echo "$4"
  } >"$1/journey.md"
}
failures=0
case_() { # <name> <expect pass|refuse> [text the output must hold]
  local out status
  out=$(PATH="$work/bin:$PATH" STATE="$STATE" GITHUB_STEP_SUMMARY="${CASE_SUMMARY:-}" GITHUB_SHA="$app" REPO=o/r "$gate" v1.2.3 2>&1)
  status=$?
  if { [ "$2" = pass ] && [ "$status" -ne 0 ]; } || { [ "$2" = refuse ] && [ "$status" -eq 0 ]; } ||
    { [ -n "${3:-}" ] && ! grep -qF -- "$3" <<<"$out"; }; then
    failures=$((failures + 1))
    echo "FAIL $1 (exit $status): $out"
  else
    echo "ok   $1"
  fi
}
fresh() { STATE=$(mktemp -d "$work/state.XXXX"); : >"$STATE/runs"; }

fresh
echo "11 $app" >"$STATE/runs"
report "$STATE/artifact-11-mobile-journey-android" 'Android emulator' 13
report "$STATE/artifact-11-mobile-journey-ios" 'iOS simulator' 13
summ=$(mktemp "$work/summary.XXXX")
CASE_SUMMARY=$summ case_ "both phones 13 PASS on the same mobile/ tree" pass "run=11"
grep -qF 'Both phones passed' "$summ" || { failures=$((failures + 1)); echo "FAIL the pass is not written to the run summary"; }

fresh
echo "12 $app" >"$STATE/runs"
report "$STATE/artifact-12-mobile-journey-android" 'Android emulator' 13
case_ "the iOS report is missing (the v1.2.34 case)" refuse "no ios report"

fresh
echo "13 $app" >"$STATE/runs"
report "$STATE/artifact-13-mobile-journey-android" 'Android emulator' 12
report "$STATE/artifact-13-mobile-journey-ios" 'iOS simulator' 13
case_ "a phone has only 12 steps PASS" refuse "12 steps PASS"

fresh
echo "14 $app" >"$STATE/runs"
report "$STATE/artifact-14-mobile-journey-android" 'Android emulator' 13 '| sign out | FAIL |  |'
report "$STATE/artifact-14-mobile-journey-ios" 'iOS simulator' 13
case_ "a step FAIL beside 13 PASS" refuse "FAIL or NOT RUN"

fresh
echo "15 $app" >"$STATE/runs"
report "$STATE/artifact-15-mobile-journey-android" 'Android emulator' 13
report "$STATE/artifact-15-mobile-journey-ios" 'iOS simulator' 13 '| search | NOT RUN |  |'
case_ "a step NOT RUN beside 13 PASS" refuse "FAIL or NOT RUN"

fresh
echo "16 $changed" >"$STATE/runs"
report "$STATE/artifact-16-mobile-journey-android" 'Android emulator' 13
report "$STATE/artifact-16-mobile-journey-ios" 'iOS simulator' 13
case_ "both phones passed, but on a different mobile/ tree" refuse "no successful mobile-journey run"

fresh
echo "17 $app" >"$STATE/runs"
report "$STATE/artifact-17-mobile-journey-android" 'Android emulator' 13
report "$STATE/artifact-17-mobile-journey-ios" 'Android emulator' 13
case_ "the iOS artifact holds the Android report" refuse "not the iOS simulator's"

fresh
echo "20 $app" >"$STATE/runs"
report "$STATE/artifact-20-mobile-journey-android" 'Android emulator' 13 'Connect retried once after SentinelException.'
report "$STATE/artifact-20-mobile-journey-ios" 'iOS simulator' 13
case_ "a pass that used the one connect retry counts, and says so" pass "after one connect retry"

fresh
echo "21 $edited" >"$STATE/runs"
report "$STATE/artifact-21-mobile-journey-android" 'Android emulator' 13
report "$STATE/artifact-21-mobile-journey-ios" 'iOS simulator' 13
case_ "both phones passed on the same app but an edited mobile-journey.yml" refuse "no successful mobile-journey run"

fresh
echo "22 $app" >"$STATE/runs"
report "$STATE/artifact-22-mobile-journey-android" 'Android emulator' 12 '| step 12 | PASS |  |'
report "$STATE/artifact-22-mobile-journey-ios" 'iOS simulator' 13
case_ "12 steps PASS with one row repeated" refuse "12 steps PASS"

fresh
printf '18 %s\n19 %s\n' "$app" "$app" >"$STATE/runs"
report "$STATE/artifact-18-mobile-journey-android" 'Android emulator' 13
report "$STATE/artifact-19-mobile-journey-android" 'Android emulator' 13
report "$STATE/artifact-19-mobile-journey-ios" 'iOS simulator' 13
case_ "the newest run lacks iOS, an older one on the same tree has both" pass "run=19"

fresh
case_ "no journey run at all" refuse "no successful mobile-journey run"

fresh
touch "$STATE/fail-list"
case_ "the run list cannot be read" refuse "cannot list the mobile-journey runs"

[ "$failures" -eq 0 ] || { echo "$failures case(s) failed"; exit 3; }
echo "release-journeys.sh: all cases pass"
