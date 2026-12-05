#!/bin/sh
# usage: seed-reels.sh <source dir> <destination dir>
# Turns the seed clips (reel-<key>.mp4, poster-reel-<key>.png) into the layout
# `make seed-local` reads: <destination>/<reel key>/{source.mp4,poster.jpg,master.m3u8,v0.m3u8,seg*.ts}.
# One 720p rendition stands for the ladder the media service makes in staging.
set -eu
src=${1:?source directory}
dst=${2:?destination directory}
command -v ffmpeg >/dev/null || { echo "seed-reels: ffmpeg is required" >&2; exit 2; }
n=0
for f in "$src"/reel-*.mp4; do
	[ -e "$f" ] || { echo "seed-reels: no reel-*.mp4 files in $src" >&2; exit 2; }
	key=$(basename "$f" .mp4)
	out="$dst/$key"
	rm -rf "$out"
	mkdir -p "$out"
	cp "$f" "$out/source.mp4"
	poster="$src/poster-$key.png"
	if [ -e "$poster" ]; then
		ffmpeg -loglevel error -y -i "$poster" -vf scale=720:-2 -q:v 3 "$out/poster.jpg"
	else
		ffmpeg -loglevel error -y -i "$f" -frames:v 1 -q:v 3 "$out/poster.jpg"
	fi
	ffmpeg -loglevel error -y -i "$f" -c:v libx264 -preset veryfast -profile:v main -pix_fmt yuv420p -g 30 -keyint_min 30 -sc_threshold 0 \
		-c:a aac -b:a 96k -f hls -hls_time 2 -hls_playlist_type vod -hls_segment_filename "$out/seg%02d.ts" "$out/v0.m3u8"
	w=$(ffprobe -v error -select_streams v:0 -show_entries stream=width -of csv=p=0 "$f")
	h=$(ffprobe -v error -select_streams v:0 -show_entries stream=height -of csv=p=0 "$f")
	printf '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=%sx%s\nv0.m3u8\n' "$w" "$h" >"$out/master.m3u8"
	n=$((n + 1))
done
echo "seed-reels: built $n reel ladders in $dst"
