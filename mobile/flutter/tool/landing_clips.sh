#!/bin/zsh
# Records every recorded landing clip (web landing-clips.ts stage "recording") on the "Apparule iPhone" simulator.
# usage: tool/landing_clips.sh <out dir> [clip ...]   (run from mobile/flutter; heavy: builds the dev app for the
# simulator; naming clips records only those). Per theme the test plays a warm pass then the recorded take of each
# clip; this script trims on the test's marks and encodes 704 and 512 AV1 WebM, H.264 MP4 and first/last AVIF
# posters into <out dir>. The web build fails when a recording clip is missing from the loop below.
set -e
OUT=${1:?out dir}; ONLY=${(j:,:)@[2,-1]}; W=$(mktemp -d ~/work/landing-clips.XXXXXX); GO=/private/tmp/landing-clips.go
export PATH=$HOME/fvm/versions/3.44.7/bin:$PATH
# the one reused iPhone, never a new device per run
NAME="Apparule iPhone"
U=$(xcrun simctl list devices | grep "$NAME" | grep -oE "[0-9A-F-]{36}" | head -1)
[ -z "$U" ] && { echo "no simulator named $NAME"; exit 1; }
cleanup() { pkill -INT -f "simctl io $U recordVideo" 2>/dev/null; [ -n "$TP" ] && kill $TP 2>/dev/null; [ -n "$RP" ] && kill -INT $RP 2>/dev/null; rm -f $GO; cp $W/test.log ~/work/landing-clips-test.log 2>/dev/null; rm -rf $W; }
trap cleanup EXIT
exec 3>&1; echo "work dir $W"
xcrun simctl bootstatus $U -b >/dev/null
xcrun simctl status_bar $U override --time "9:41" --dataNetwork 5g --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --operatorName "" --batteryState discharging --batteryLevel 100
rm -f $GO
flutter test integration_test/landing_clips_test.dart -d $U --flavor dev --dart-define=CLIPS_GO=$GO --dart-define=CLIPS_ONLY=$ONLY > $W/test.log 2>&1 &
TP=$!
for i in {1..1800}; do grep -q "CLIPS READY" $W/test.log && break; kill -0 $TP 2>/dev/null || { cat $W/test.log; exit 1; }; sleep 1; done
now() { perl -MTime::HiRes=time -e 'printf "%d\n", time*1000'; }
xcrun simctl io $U recordVideo --codec=h264 --force $W/raw.mov 2> $W/rec.log &
RP=$!
for i in {1..100}; do grep -q "Recording started" $W/rec.log 2>/dev/null && break; sleep 0.1; done
REC=$(now); touch $GO
wait $TP || { cat $W/test.log; exit 1; }
kill -INT $RP; wait $RP; RP=
for clip in capture measurements request designer-profile orders vault reels-ios; do
  [ -n "$ONLY" ] && [[ ",$ONLY," != *",$clip,"* ]] && continue
  for theme in light dark; do
    s=$(awk -v k="MARK $clip-$theme START" 'index($0,k){print $NF}' $W/test.log | tail -1)
    e=$(awk -v k="MARK $clip-$theme END" 'index($0,k){print $NF}' $W/test.log | tail -1)
    [ -z "$s" -o -z "$e" ] && { echo "NO MARKS $clip $theme"; exit 1; }
    "$(dirname $0)/landing_clips_encode.sh" $W/raw.mov $clip $theme $(( (s-REC) )) $(( e-s )) $OUT
  done
done
