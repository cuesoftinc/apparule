#!/bin/sh
# Builds the Runway Walk scrub copies: every frame a keyframe, so a seek decodes one picture.
# Usage: runway-scrub.sh <source clip> <output prefix, e.g. public/landing/runway/runway-scrub>
# Writes <prefix>-first.avif (the clip's first frame at 720 wide), <prefix>-720.mp4, -720.webm, -480.mp4, -480.webm (silent, at most 8 MB each).
set -eu
src=${1:?source clip}
out=${2:?output prefix}
command -v ffmpeg >/dev/null || { echo "ffmpeg is not installed" >&2; exit 1; }
ffmpeg -v error -y -i "$src" -frames:v 1 -vf "scale=720:-2:flags=lanczos" -c:v libsvtav1 -crf 16 -preset 2 -pix_fmt yuv420p "${out}-first.avif"
for h in 720 480; do
  scale="scale=${h}:-2:flags=lanczos"
  ffmpeg -v error -y -i "$src" -an -vf "$scale" -c:v libx264 -preset slow -g 1 -crf 26 -pix_fmt yuv420p -movflags +faststart "${out}-${h}.mp4"
  ffmpeg -v error -y -i "$src" -an -vf "$scale" -c:v libvpx-vp9 -g 1 -crf 50 -b:v 0 -row-mt 1 -deadline good -cpu-used 2 -pix_fmt yuv420p "${out}-${h}.webm"
done
for f in "${out}"-*.mp4 "${out}"-*.webm; do
  size=$(wc -c <"$f")
  [ "$size" -le 8388608 ] || { echo "$f is $size bytes, over 8 MB" >&2; exit 1; }
  echo "$f $size"
done
