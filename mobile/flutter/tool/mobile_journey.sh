#!/usr/bin/env bash
# The customer journey on a simulated phone, as .github/workflows/mobile-journey.yml runs it:
#   tool/mobile_journey.sh build|run|check android|ios
# build  the prod flavor with the journey compiled in (no sign-in value goes into it)
# run    drive it on the running emulator, or on a simulator this boots
# check  refuse the artifacts in build/journey when they hold the sign-in address or code
# run reads REVIEW_SIGNIN_EMAIL and REVIEW_SIGNIN_CODE; without them it goes as far as the welcome screen and fails.
set -euo pipefail
cd "$(dirname "$0")/.."

command=${1:?build, run or check}
platform=${2:?android or ios}
api=${JOURNEY_API_URL:-https://staging-api.apparule.com}
target=integration_test/mobile_journey_test.dart
out=build/journey
private=${RUNNER_TEMP:-${TMPDIR:-/tmp}}/mobile-journey

case "$platform" in
android) binary=build/app/outputs/flutter-apk/app-prod-debug.apk ;;
ios) binary=build/ios/iphonesimulator/Runner.app ;;
*) echo "unknown platform $platform" >&2 && exit 2 ;;
esac

build() {
  if [ "$platform" = android ]; then
    # The Play Integrity project number is public (env/README.md).
    flutter build apk --debug --flavor prod -t "$target" --dart-define=API_URL="$api" \
      --dart-define=APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER=761227574628
  else
    flutter build ios --simulator --debug --flavor prod -t "$target" --dart-define=API_URL="$api"
  fi
}

# The newest iOS runtime's first iPhone, booted; prints its id.
simulator() {
  local udid
  udid=$(xcrun simctl list devices available --json | python3 -I -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
runtimes = [r for r, found in devices.items() if ".iOS-" in r and any(d["name"].startswith("iPhone") for d in found)]
newest = max(runtimes, key=lambda r: [int(part) for part in r.split(".iOS-")[1].split("-")])
print(next(d["udid"] for d in devices[newest] if d["name"].startswith("iPhone")))
')
  xcrun simctl boot "$udid" >&2
  xcrun simctl bootstatus "$udid" -b >&2
  echo "$udid"
}

run() {
  # GitHub masks a secret as written; mask the lower-case address too.
  if [ -n "${GITHUB_ACTIONS:-}" ] && [ -n "${REVIEW_SIGNIN_EMAIL:-}" ]; then
    echo "::add-mask::$(printf %s "$REVIEW_SIGNIN_EMAIL" | tr '[:upper:]' '[:lower:]')"
  fi
  local device
  if [ "$platform" = android ]; then
    device=$(adb devices | awk '/^emulator-/ { print $1; exit }')
    # No autofill sheet over the sign-in fields.
    adb shell settings put secure autofill_service null
    # A picture can take minutes with nothing touching the screen.
    adb shell svc power stayon true
  else
    device=$(simulator)
  fi
  rm -rf "$out" "$private"
  mkdir -p "$out" "$private"
  local status=0
  : >"$private/progress"
  tail -f "$private/progress" &
  local follow=$!
  # Never to the job log: flutter drive forwards the app's output, and a widget dump holds what was typed.
  JOURNEY_PLATFORM="$platform" JOURNEY_OUT="$out" JOURNEY_PRIVATE="$private" \
    flutter drive --flavor prod --driver=test_driver/mobile_journey_driver.dart --target="$target" \
    --use-application-binary="$binary" -d "$device" >"$private/drive.log" 2>&1 &
  local drive=$! stopped=""
  # Stop before the workflow step's own limit, which would kill this script before it could say why.
  while kill -0 "$drive" 2>/dev/null; do
    if [ "$SECONDS" -ge "${JOURNEY_LIMIT_SECONDS:-2760}" ]; then
      echo "::error::the journey was stopped after ${SECONDS}s; the last line above says how far it got"
      pkill -P "$drive" || true
      kill "$drive" 2>/dev/null || true
      stopped=1
      break
    fi
    sleep 5
  done
  wait "$drive" || status=$?
  # flutter drive can exit 0 when it is stopped, which must never read as a pass.
  if [ -n "$stopped" ]; then status=124; fi
  sleep 1
  kill "$follow" 2>/dev/null || true
  if [ "$status" -ne 0 ] && [ ! -e "$private/handed-over" ]; then
    # The address and code never left the driver, so the log cannot hold them.
    tail -n 100 "$private/drive.log"
  fi
  # The system's own lines only (the app's output is not public): did the app die or start twice?
  if [ "$status" -ne 0 ] && [ "$platform" = android ]; then
    adb logcat -d -s ActivityManager:I ActivityTaskManager:I | grep -F io.cuesoft.apparule | tail -n 40 || true
  fi
  # The exit code alone never passes a run: count the steps the driver reported.
  local passed
  passed=$(grep -c '| PASS |' "$out/journey.md" 2>/dev/null) || true
  if [ "$status" -eq 0 ] && { [ "${passed:-0}" -lt 13 ] || grep -qE '\| (FAIL|NOT RUN) \|' "$out/journey.md"; }; then
    echo "::error::only ${passed:-0} of the 13 steps reported PASS"
    status=1
  fi
  echo "The journey ended with exit $status; its report is $out/journey.md."
  return "$status"
}

# Every file that would be uploaded. Screenshots are images, which no text search reads: the app refuses to have a
# screen with the address or code on it captured (integration_test/helpers/journey_host.dart).
check() {
  [ -d "$out" ] || return 0
  if find "$out" -type f ! -name journey.md ! -path "$out/screenshots/*.png" | grep -q .; then
    echo "::error::unexpected files in $out; not uploading" && exit 1
  fi
  local email=${REVIEW_SIGNIN_EMAIL:-} code=${REVIEW_SIGNIN_CODE:-}
  if [ -n "$email" ] &&
    grep -raqiF -f <(printf '%s\n%s\n' "$email" "${email//@/%40}") "$out"; then
    echo "::error::the sign-in address is in the artifacts; not uploading" && exit 1
  fi
  if [ -n "$code" ] && [ -f "$out/journey.md" ] && grep -qwF -f <(printf '%s\n' "$code") "$out/journey.md"; then
    echo "::error::the sign-in code is in the report; not uploading" && exit 1
  fi
  # A run that stopped early says so on the run page, not only in its report.
  local line
  if [ -f "$out/journey.md" ] && line=$(grep -m1 '^\*\*' "$out/journey.md"); then
    echo "::error title=Mobile journey incomplete::${line//\*\*/}"
  fi
}

case "$command" in
build) build ;;
run) run ;;
check) check ;;
*) echo "unknown command $command" >&2 && exit 2 ;;
esac
