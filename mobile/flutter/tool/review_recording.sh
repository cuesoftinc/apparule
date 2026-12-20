#!/bin/zsh
# Records the App Review flow: the prod-flavor profile build on the owner's physical iPhone against the production API,
# driven by integration_test/app_review_recording_test.dart and captured from the iPhone Mirroring window.
# Usage (from anywhere): mobile/flutter/tool/review_recording.sh <device-udid> <out.mp4> [new-email]
# Signs in as the store review account: REVIEW_SIGNIN_EMAIL and REVIEW_SIGNIN_CODE are read by name from Doppler
# apparule/prd at run time into the host driver's environment only (never an argument, a define, a file or the log),
# and the driver hands both to the app. CODE_MODE=owner, or no code readable, pauses at the code screen and asks
# the owner to type it on the phone. [new-email] adds registering and deleting a throwaway account at the end; its
# emailed code is typed on the phone, or written to $REVIEW_CODE_FILE. With no [new-email], the throwaway account is the
# reserved sign-up address when REVIEW_SIGNUP_EMAIL is readable by name from Doppler apparule/prd: nothing is emailed to
# it, and REVIEW_SIGNUP_CODE goes to the app the way the review code does (the driver's environment only; never an
# argument, a define, a file or the log). CODE_MODE=owner, or no code readable, asks the owner to type it instead.
# CAPTURE=usb (default) records the wired, unlocked iPhone's screen, and the owner taps and types on the phone itself.
# CAPTURE=mirror records the iPhone Mirroring window instead; Apple blocks the iPhone camera while mirroring, so the
# camera scene is then noted, not shown. CAPTURE=none records nothing (the cleanup run).
# The run uninstalls io.cuesoft.apparule from the phone first, so it starts from a first launch.
# Apple wants the video to open on the app launching, so <out.mp4> is cut to start TRIM_LEAD seconds (default 2) before
# the flow's first STEP line; the whole capture stays beside it as <out>.untrimmed.mp4 (or .mov for CAPTURE=usb).
# CAPTURE=mirror crops to the iPhone Mirroring window's opaque body and blacks out its see-through corners, so no
# other window behind it shows.
set -eu
zmodload zsh/datetime
[ -n "${2:-}" ] && OUT=${2:a}
cd "$(dirname "$0")/.."
export PATH=$HOME/fvm/versions/3.44.7/bin:$PATH
DEVICE=${1:?device udid}; OUT=${OUT:?out.mp4}; NEW_EMAIL=${3:-}
CAPTURE=${CAPTURE:-usb}
WHERE="on the phone"; [ "$CAPTURE" = mirror ] && WHERE="in the iPhone Mirroring window"
TARGET=${TARGET:-integration_test/app_review_recording_test.dart}
export REVIEW_CODE_FILE=${REVIEW_CODE_FILE:-$HOME/work/apple-recording/code.txt}
mkdir -p "$(dirname "$REVIEW_CODE_FILE")" "$(dirname "$OUT")"
LOG=$OUT.log

command -v ffmpeg >/dev/null || [ "$CAPTURE" = none ] || { echo "ffmpeg is not installed"; exit 2; }
# A file written before the per-platform keys has no iOS key; regenerate it rather than record with iOS push off.
grep -q '"FIREBASE_API_KEY_IOS"' env/prod.json 2>/dev/null || tool/store/write_prod_env.sh
REVIEW_EMAIL=$(doppler secrets get REVIEW_SIGNIN_EMAIL -p apparule -c prd --plain 2>/dev/null) || REVIEW_EMAIL=""
[ -n "$REVIEW_EMAIL" ] || { echo "REVIEW_SIGNIN_EMAIL is not readable from Doppler apparule/prd"; exit 2; }
[ "${NEW_EMAIL:l}" != "${REVIEW_EMAIL:l}" ] || { echo "new-email must not be the review account: the run deletes it"; exit 2; }
CODE=""
if [ "${CODE_MODE:-doppler}" != owner ]; then
  CODE=$(doppler secrets get REVIEW_SIGNIN_CODE -p apparule -c prd --plain 2>/dev/null) || CODE=""
fi
[ -n "$CODE" ] && echo "review code: read from Doppler, handed to the app by the driver" \
  || echo "review code: the owner types it on the phone when asked"
SIGNUP_EMAIL=""; SIGNUP_CODE=""
if [ -z "$NEW_EMAIL" ]; then
  SIGNUP_EMAIL=$(doppler secrets get REVIEW_SIGNUP_EMAIL -p apparule -c prd --plain 2>/dev/null) || SIGNUP_EMAIL=""
fi
if [ -n "$SIGNUP_EMAIL" ]; then
  [ "${SIGNUP_EMAIL:l}" != "${REVIEW_EMAIL:l}" ] || { echo "REVIEW_SIGNUP_EMAIL must not be the review account: the run deletes it"; exit 2; }
  if [ "${CODE_MODE:-doppler}" != owner ]; then
    SIGNUP_CODE=$(doppler secrets get REVIEW_SIGNUP_CODE -p apparule -c prd --plain 2>/dev/null) || SIGNUP_CODE=""
  fi
  [ -n "$SIGNUP_CODE" ] && echo "new account: the reserved sign-up address; its code read from Doppler, handed to the app by the driver" \
    || echo "new account: the reserved sign-up address; the owner types its code on the phone when asked"
fi

TOOLS=$(mktemp -d)
[ "$CAPTURE" = usb ] && swiftc -O -o "$TOOLS/capture" tool/review_recording/capture.swift
xcrun devicectl device uninstall app --device "$DEVICE" io.cuesoft.apparule >/dev/null 2>&1 || true
STEP0=$OUT.step0
rm -f "$REVIEW_CODE_FILE" "$LOG" "$STEP0"; touch "$LOG"
until mkdir ~/work/heavy.lock 2>/dev/null; do
  kill -0 $(cat ~/work/heavy.lock/pid 2>/dev/null) 2>/dev/null || rm -rf ~/work/heavy.lock
  sleep 15
done
echo $$ > ~/work/heavy.lock/pid
caffeinate -dimsu & CAFF=$!

# The owner's prompts: the test prints OWNER/STEP/SKIP lines; this turns them into what to do on the phone.
prompts() { while IFS= read -r line; do
  case $line in
    *"OWNER ENTER_CODE"*) print -P "%B>>> Owner: enter the code on the phone (type it $WHERE)%b" ;;
    *"OWNER CODE_DONE"*) echo "    code entered, continuing" ;;
    *"OWNER ALLOW_CAMERA"*) print -P "%B>>> Owner: if the camera prompt shows, tap Allow $WHERE%b" ;;
    *"WAITING_FOR_CODE"*) echo "    (or write the emailed code to $REVIEW_CODE_FILE)" ;;
    *MISSING*|*CLEANUP*|*NOTE*) print -P "%B$line%b" ;;
    *"STEP "*) [ -s "$STEP0" ] || print -r -- $EPOCHREALTIME > "$STEP0"; echo "$line" ;;
    *SKIP*|*BLOCKING*|*"All tests passed"*|*"Failure Details"*|*EXCEPTION*) echo "$line" ;;
  esac
done; }
tail -n 0 -F "$LOG" 2>/dev/null > >(prompts) & WATCH=$!

DEFINES=(--dart-define-from-file=env/prod.json)
[ -n "$NEW_EMAIL" ] && DEFINES+=("--dart-define=NEW_EMAIL=$NEW_EMAIL")
[ "$CAPTURE" = mirror ] && DEFINES+=(--dart-define=REVIEW_MIRRORED=true)
DEFINES+=(${=EXTRA_DEFINES:-})
REVIEW_SIGNIN_EMAIL=$REVIEW_EMAIL REVIEW_SIGNIN_CODE=$CODE REVIEW_SIGNUP_EMAIL=$SIGNUP_EMAIL REVIEW_SIGNUP_CODE=$SIGNUP_CODE flutter drive --profile --flavor prod -d "$DEVICE" \
  --driver=test_driver/app_review_driver.dart --target="$TARGET" "${DEFINES[@]}" >> "$LOG" 2>&1 & RUN=$!
CODE=""; SIGNUP_CODE=""
if [ "$CAPTURE" = mirror ]; then
  until grep -q "Running Xcode build" "$LOG" 2>/dev/null || ! kill -0 $RUN 2>/dev/null; do sleep 1; done
  osascript -e 'tell application "System Events" to tell process "iPhone Mirroring" to click menu item "Home Screen" of menu 1 of menu bar item "View" of menu bar 1' >/dev/null 2>&1 || true
fi
until grep -q "Xcode build done" "$LOG" 2>/dev/null || ! kill -0 $RUN 2>/dev/null; do sleep 1; done
rm -rf ~/work/heavy.lock
RAW=${OUT%.*}.untrimmed.$([ "$CAPTURE" = usb ] && echo mov || echo mp4)
rm -f "$RAW"
START=$EPOCHREALTIME
if [ "$CAPTURE" = mirror ]; then
  open -a "iPhone Mirroring"; sleep 2
  # The window's opaque body (its own transparent margin left out) and a mask for its rounded corners.
  BOUNDS=($(swift tool/review_recording/window_bounds.swift "$TOOLS/corners.png"))
  [ ${#BOUNDS[@]} -eq 4 ] || { echo "iPhone Mirroring window not found"; kill $RUN $WATCH $CAFF 2>/dev/null; exit 2; }
  START=$EPOCHREALTIME
  ffmpeg -loglevel error -y -f avfoundation -pixel_format nv12 -framerate 30 -capture_cursor 0 -i "Capture screen 0:none" \
    -i "$TOOLS/corners.png" -filter_complex "[0:v]crop=${BOUNDS[3]}:${BOUNDS[4]}:${BOUNDS[1]}:${BOUNDS[2]}[v];[v][1:v]overlay=format=auto" \
    -r 30 -c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p "$RAW" 2>"$OUT.ffmpeg.log" & REC=$!
elif [ "$CAPTURE" = none ]; then
  sleep 0 & REC=$!
else
  "$TOOLS/capture" Walkie-Talkie "$RAW" > "$OUT.capture.log" 2>&1 & REC=$!
fi
echo "CAPTURE_STARTED $START" >> "$LOG"
echo "recording ($CAPTURE); the app installs and launches now"
wait $RUN && RESULT=passed || RESULT=failed
kill -INT $REC 2>/dev/null; wait $REC 2>/dev/null || true
sleep 1; kill $WATCH 2>/dev/null || true
rm -rf "$TOOLS"
# Cut the install and VM Service wait (the app paused on its launch screen) so the video opens on the launch.
RECORDING=$OUT
if [ "$CAPTURE" != none ] && [ -s "$RAW" ]; then
  if [ "$CAPTURE" = usb ]; then
    STARTED=$(sed -n 's/^RECORDING_STARTED //p' "$OUT.capture.log" 2>/dev/null | head -1)
    [ -n "$STARTED" ] && START=$STARTED
  fi
  if [ -s "$STEP0" ]; then
    typeset -F 2 SKIP_TO
    (( SKIP_TO = $(cat "$STEP0") - START - ${TRIM_LEAD:-2} ))
    (( SKIP_TO < 0 )) && SKIP_TO=0
    if ffmpeg -loglevel error -y -ss $SKIP_TO -i "$RAW" -c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p \
      -c:a aac -movflags +faststart "$OUT" 2>>"$OUT.ffmpeg.log"; then
      echo "trimmed the first ${SKIP_TO}s (install and launch wait); untrimmed: $RAW"
    else
      echo "trim failed (see $OUT.ffmpeg.log); untrimmed recording: $RAW"; RECORDING=$RAW
    fi
  else
    echo "no STEP line reached the log, so nothing was trimmed"; RECORDING=$RAW
  fi
fi
kill $CAFF 2>/dev/null || true
echo "run $RESULT; recording: $RECORDING; log: $LOG"
