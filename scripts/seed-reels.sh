#!/bin/sh
# usage: seed-reels.sh <source dir> <destination dir>
# Turns the seed clips (reel-<key>.mp4, optional poster-reel-<key>.png) into the layout
# `make seed-local` reads: <destination>/<reel key>/{source.mp4,poster.jpg,info.json,master.m3u8,v0.m3u8,seg*.ts}.
# Every clip is cut to 9:16 at 720x1280 and at most SEED_REEL_MAX_S seconds (ruling C64: 20 s);
# one 720p rendition stands for the ladder the media service makes in staging.
set -eu
# The footage has no model releases: it only ever feeds the local stack.
case "${SEED_TARGET:-local}" in local) ;; *) echo "seed-reels: refusing to run for SEED_TARGET=$SEED_TARGET (local seed only, never shipped)" >&2; exit 2 ;; esac
for v in K_SERVICE K_REVISION KUBERNETES_SERVICE_HOST CI GITHUB_ACTIONS; do
	eval "[ -z \"\${$v:-}\" ]" || { echo "seed-reels: $v is set; this is not a local machine (local seed only, never shipped)" >&2; exit 2; }
done
src=${1:?source directory}
dst=${2:?destination directory}
max=${SEED_REEL_MAX_S:-20}
command -v ffmpeg >/dev/null || { echo "seed-reels: ffmpeg is required" >&2; exit 2; }
n=0
for f in "$src"/reel-*.mp4; do
	[ -e "$f" ] || { echo "seed-reels: no reel-*.mp4 files in $src" >&2; exit 2; }
	key=$(basename "$f" .mp4)
	out="$dst/$key"
	rm -rf "$out"
	mkdir -p "$out"
	ffmpeg -loglevel error -y -i "$f" -t "$max" -vf "scale=720:1280:force_original_aspect_ratio=increase,crop=720:1280,setsar=1,fps=30" \
		-c:v libx264 -preset veryfast -crf 23 -profile:v main -pix_fmt yuv420p -c:a aac -b:a 96k -movflags +faststart "$out/source.mp4"
	poster="$src/poster-$key.png"
	if [ -e "$poster" ]; then
		ffmpeg -loglevel error -y -i "$poster" -vf scale=720:-2 -q:v 3 "$out/poster.jpg"
	else
		ffmpeg -loglevel error -y -ss 1 -i "$out/source.mp4" -frames:v 1 -q:v 3 "$out/poster.jpg"
		[ -s "$out/poster.jpg" ] || ffmpeg -loglevel error -y -i "$out/source.mp4" -frames:v 1 -q:v 3 "$out/poster.jpg"
	fi
	ffmpeg -loglevel error -y -i "$out/source.mp4" -c:v libx264 -preset veryfast -profile:v main -pix_fmt yuv420p -g 30 -keyint_min 30 -sc_threshold 0 \
		-c:a aac -b:a 96k -f hls -hls_time 2 -hls_playlist_type vod -hls_segment_filename "$out/seg%02d.ts" "$out/v0.m3u8"
	ms=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out/source.mp4" | awk '{printf "%d", $1 * 1000}')
	printf '{"width":720,"height":1280,"duration_ms":%s}\n' "$ms" >"$out/info.json"
	printf '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=720x1280\nv0.m3u8\n' >"$out/master.m3u8"
	n=$((n + 1))
done
echo "seed-reels: built $n reel ladders in $dst"
