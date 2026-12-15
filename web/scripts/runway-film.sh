#!/bin/sh
# Builds the hero film's files from its 9:16 master: <prefix>-1080p.mp4 (1080 wide, about 4 to 5 Mbps), -720p.mp4, -480p.mp4 and -480p.webm, and <poster> (the first frame at 720 wide: the film is laid out under 450 px, and the poster is the first screen's biggest file).
# Usage: runway-film.sh <master clip> <output prefix, e.g. public/landing/runway/runway> <poster file, e.g. public/landing/runway/hero-walk-first.avif>
# The film is streamed, not scrubbed, so it keeps a normal keyframe interval (every 2 s). A master below the output size is scaled up (lanczos).
set -eu
src=${1:?master clip}
out=${2:?output prefix}
poster=${3:?poster file}
command -v ffmpeg >/dev/null || { echo "ffmpeg is not installed" >&2; exit 1; }
ffmpeg -nostdin -v error -y -i "$src" -frames:v 1 -vf "scale=720:-2:flags=lanczos" -c:v libsvtav1 -crf 16 -preset 2 -pix_fmt yuv420p "$poster"
for spec in 1080:5M:20:6291456 720:3M:21:4194304 480:1500k:22:2097152; do
  w=$(echo "$spec" | cut -d: -f1)
  rate=$(echo "$spec" | cut -d: -f2)
  crf=$(echo "$spec" | cut -d: -f3)
  limit=$(echo "$spec" | cut -d: -f4)
  ffmpeg -nostdin -v error -y -i "$src" -an -vf "scale=${w}:-2:flags=lanczos" -c:v libx264 -profile:v high -preset slow -g 48 -crf "$crf" -maxrate "$rate" -bufsize "$rate" -pix_fmt yuv420p -movflags +faststart "${out}-${w}p.mp4"
  size=$(wc -c <"${out}-${w}p.mp4")
  [ "$size" -le "$limit" ] || { echo "${out}-${w}p.mp4 is $size bytes, over $limit" >&2; exit 1; }
  echo "${out}-${w}p.mp4 $size"
done
ffmpeg -nostdin -v error -y -i "$src" -an -vf "scale=480:-2:flags=lanczos" -c:v libvpx-vp9 -g 48 -crf 34 -b:v 1500k -maxrate 1500k -row-mt 1 -deadline good -cpu-used 2 -pix_fmt yuv420p "${out}-480p.webm"
echo "${out}-480p.webm $(wc -c <"${out}-480p.webm")"
