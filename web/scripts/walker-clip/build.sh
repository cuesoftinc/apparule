#!/bin/zsh
# Cuts the model out of the runway clip: matte with Robust Video Matting on CPU,
# clean the matte, encode a VP9 alpha webm and an HEVC alpha mov, write the track and
# the matted still frame (frame 110, the Reduce Motion pose) for engines that decode no alpha.
# usage: build.sh <source.mp4> <web dir> <work dir> <python with torch and cv2>
set -euo pipefail
SRC=$1; WEB=$2; WORK=$3; PY=$4
HERE=${0:A:h}
mkdir -p $WORK; cd $WORK
WEIGHTS=https://github.com/PeterL1n/RobustVideoMatting/releases/download/v1.0.0/rvm_mobilenetv3_fp32.torchscript
[ -s rvm.torchscript ] || curl -L --fail -o rvm.torchscript $WEIGHTS
[ -d alpha ] || $PY $HERE/rvm_run.py $SRC alpha 0.5
$PY $HERE/post.py 900 $SRC $WORK
ffmpeg -y -loglevel error -framerate 24 -i rgba/f%03d.png -c:v libvpx-vp9 -pix_fmt yuva420p -crf 31 -b:v 0 -g 6 -row-mt 1 -an $WEB/public/landing/runway/walker.webm
ffmpeg -y -loglevel error -framerate 24 -i rgba/f%03d.png -c:v hevc_videotoolbox -alpha_quality 0.7 -pix_fmt bgra -b:v 1100k -g 6 -allow_sw 1 -tag:v hvc1 -an $WEB/public/landing/runway/walker.mov
$PY $HERE/track.py metrics.json $WEB/src/components/landing/scenes/walkerTrack.ts
cwebp -quiet -q 90 -alpha_q 100 rgba/f110.png -o $WEB/public/landing/runway/walker-still.webp
