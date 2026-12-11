#!/bin/sh
# Builds the Runway Walk scrub copies: every frame a keyframe, so a seek decodes one picture.
# Usage: runway-scrub.sh <source clip> <output prefix, e.g. public/landing/runway/runway-scrub> [portrait|wide|crop]
# portrait (the default): <prefix>-first.avif (the clip's first frame at 720 wide), <prefix>-720.mp4, -720.webm, -480.mp4, -480.webm (silent, at most 8 MB each).
# crop (a 16:9 clip): the centre 9:16 of the clip as a portrait scrub, the same files and sizes as portrait.
# wide (16:9 clips): <prefix>-first.avif (the first frame at 1280 wide), <prefix>-720.mp4, -720.webm (1280 by 720) and -1080.mp4, -1080.webm (1920 by 1080); 720 at most 8 MB, 1080 at most 13 MB (a wider crowd needs the higher CRFs set below).
set -eu
src=${1:?source clip}
out=${2:?output prefix}
mode=${3:-portrait}
command -v ffmpeg >/dev/null || { echo "ffmpeg is not installed" >&2; exit 1; }
case "$mode" in
  portrait) first=720; sizes="720:720 480:480"; limit_big=8388608; crf=26; webm_crf=50; pre="" ;;
  crop) first=720; sizes="720:720 480:480"; limit_big=8388608; crf=26; webm_crf=50; pre="crop=ceil(ih*9/32)*2:ih," ;;
  wide) first=1280; sizes="1280:720 1920:1080"; limit_big=13631488; crf=30; webm_crf=60; pre="" ;;
  *) echo "mode is portrait, wide or crop" >&2; exit 1 ;;
esac
ffmpeg -v error -y -i "$src" -frames:v 1 -vf "${pre}scale=${first}:-2:flags=lanczos" -c:v libsvtav1 -crf 16 -preset 2 -pix_fmt yuv420p "${out}-first.avif"
for pair in $sizes; do
  w=${pair%%:*}
  h=${pair##*:}
  if [ "$mode" = wide ]; then scale="scale=${w}:${h}:flags=lanczos"; else scale="${pre}scale=${w}:-2:flags=lanczos"; fi
  ffmpeg -v error -y -i "$src" -an -vf "$scale" -c:v libx264 -preset slow -g 1 -crf "${RUNWAY_CRF:-$crf}" -pix_fmt yuv420p -movflags +faststart "${out}-${h}.mp4"
  ffmpeg -v error -y -i "$src" -an -vf "$scale" -c:v libvpx-vp9 -g 1 -crf "${RUNWAY_WEBM_CRF:-$webm_crf}" -b:v 0 -row-mt 1 -deadline good -cpu-used 2 -pix_fmt yuv420p "${out}-${h}.webm"
done
for f in "${out}"-*.mp4 "${out}"-*.webm; do
  size=$(wc -c <"$f")
  limit=8388608
  case "$f" in *-1080.*) limit=$limit_big ;; esac
  [ "$size" -le "$limit" ] || { echo "$f is $size bytes, over $limit" >&2; exit 1; }
  echo "$f $size"
done
