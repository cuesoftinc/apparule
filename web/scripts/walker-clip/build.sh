#!/bin/zsh
# Cuts the model out of the runway clip: matte with Robust Video Matting on CPU,
# clean the matte, encode a VP9 alpha webm and an HEVC alpha mov, write the track and
# the matted still frame (frame 110, the Reduce Motion pose) for engines that decode no alpha,
# then check the shipped clip's hem (check_matte.py exits 3 when it frays).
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
(cd $WEB && npx --no-install prettier --write src/components/landing/scenes/walkerTrack.ts) || echo "run prettier on walkerTrack.ts before committing"
cwebp -quiet -q 90 -alpha_q 100 rgba/f110.png -o $WEB/public/landing/runway/walker-still.webp
# the clip as it ships, decoded with its alpha, must not fray at the hem in any frame
rm -rf shipped; mkdir shipped
ffmpeg -loglevel error -c:v libvpx-vp9 -i $WEB/public/landing/runway/walker.webm -pix_fmt rgba shipped/f%03d.png
$PY $HERE/check_matte.py shipped
