#!/bin/sh
# Builds the Runway Walk scrub copies from the walk's master: a short keyframe interval (a keyframe every 6th frame), so a seek decodes at most five pictures and the picture stays clean.
# Usage: runway-scrub.sh <master clip> <output prefix, e.g. public/landing/events/blue-wide> [wide|crop|portrait]
# wide (a 16:9 master): <prefix>-first.avif (the first frame at 1920 wide), <prefix>-720.mp4, -720.webm (1280 by 720) and -1080.mp4, -1080.webm (1920 by 1080, about 8 to 10 Mbps); 720 at most 8 MB, 1080 at most 13 MB.
# crop (a 16:9 master): the centre 9:16 of the master as a portrait scrub: <prefix>-first.avif (1080 wide), -480, -720 and -1080 as .mp4 and .webm (480 at most 3 MB, 720 at most 5 MB, 1080 at most 7 MB, 1080 about 4 to 5 Mbps).
# portrait (a 9:16 master): the same files as crop, from the whole frame.
# A master below the output size is scaled up (lanczos); the files are never sharper than the master.
set -eu
src=${1:?master clip}
out=${2:?output prefix}
mode=${3:-wide}
command -v ffmpeg >/dev/null || { echo "ffmpeg is not installed" >&2; exit 1; }
case "$mode" in
  wide) first=1920; sizes="1280:720:5M:19:31:8388608 1920:1080:10M:19:31:13631488"; pre="" ;;
  crop) first=1080; sizes="480:854:1800k:21:33:3145728 720:1280:3M:21:33:5242880 1080:1920:5M:22:33:7340032"; pre="crop=trunc(ih*9/32)*2:ih," ;;
  portrait) first=1080; sizes="480:854:1800k:21:33:3145728 720:1280:3M:21:33:5242880 1080:1920:5M:22:33:7340032"; pre="" ;;
  *) echo "mode is wide, crop or portrait" >&2; exit 1 ;;
esac
ffmpeg -nostdin -v error -y -i "$src" -frames:v 1 -vf "${pre}scale=${first}:-2:flags=lanczos" -c:v libsvtav1 -crf 16 -preset 2 -pix_fmt yuv420p "${out}-first.avif"
for spec in $sizes; do
  w=$(echo "$spec" | cut -d: -f1)
  h=$(echo "$spec" | cut -d: -f2)
  rate=$(echo "$spec" | cut -d: -f3)
  crf=$(echo "$spec" | cut -d: -f4)
  webm_crf=$(echo "$spec" | cut -d: -f5)
  limit=$(echo "$spec" | cut -d: -f6)
  if [ "$mode" = wide ]; then scale="scale=${w}:${h}:flags=lanczos"; label=$h; else scale="${pre}scale=${w}:-2:flags=lanczos"; label=$w; fi
  ffmpeg -nostdin -v error -y -i "$src" -an -vf "$scale" -c:v libx264 -profile:v high -preset slow -g 6 -sc_threshold 0 -crf "${RUNWAY_CRF:-$crf}" -maxrate "$rate" -bufsize "$rate" -pix_fmt yuv420p -movflags +faststart "${out}-${label}.mp4"
  # one-pass VP9 does not hold a rate, so a file over its limit is encoded again at a CRF three higher
  vcrf=${RUNWAY_WEBM_CRF:-$webm_crf}
  tries=0
  while :; do
    ffmpeg -nostdin -v error -y -i "$src" -an -vf "$scale" -c:v libvpx-vp9 -g 6 -crf "$vcrf" -b:v 0 -row-mt 1 -deadline good -cpu-used 2 -pix_fmt yuv420p "${out}-${label}.webm"
    [ "$(wc -c <"${out}-${label}.webm")" -le "$limit" ] && break
    tries=$((tries + 1))
    [ "$tries" -lt 8 ] || break
    vcrf=$((vcrf + 3))
  done
  for f in "${out}-${label}.mp4" "${out}-${label}.webm"; do
    size=$(wc -c <"$f")
    [ "$size" -le "$limit" ] || { echo "$f is $size bytes, over $limit" >&2; exit 1; }
    echo "$f $size"
  done
done
