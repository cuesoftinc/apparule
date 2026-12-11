#!/bin/zsh
# usage: landing_clips_encode.sh <raw.mov> <clip> <light|dark> <start ms into raw> <duration ms> <out dir>
# Trims the take, encodes 704/512 AV1 WebM + H.264 MP4 at 60 fps (no audio) inside the landing clip budget
# (per 8 s: 704 1.6/2.4 MB, 512 0.9/1.4 MB) and the first/last AVIF posters (704 w, at most 60 KB).
RAW=$1; ID=$2; T=$3; SSM=$4; DUM=$5; OUT=$6
export SVT_LOG=1
ss=$(echo "scale=3; $SSM/1000" | bc); du=$(echo "scale=3; $DUM/1000" | bc)
echo "$ID $T trim ss=$ss dur=$du"
mkdir -p $OUT
M=$(mktemp -d)/master.mov
ffmpeg -hide_banner -loglevel error -y -i $RAW -an -vf "tpad=stop_mode=clone:stop_duration=30,fps=60,trim=start=$ss:duration=$du,setpts=PTS-STARTPTS" -c:v libx264 -preset veryfast -crf 8 -pix_fmt yuv420p $M || exit 1
for w in 704 512; do
  case $w in 704) ba=1600000; bh=2400000;; 512) ba=900000; bh=1400000;; esac
  ba=$(echo "$ba*$du/8" | bc | cut -d. -f1); bh=$(echo "$bh*$du/8" | bc | cut -d. -f1)
  for crf in 28 32 36 40 44 48; do
    ffmpeg -hide_banner -loglevel error -y -i $M -an -vf "scale=$w:-2:flags=lanczos" -c:v libsvtav1 -preset 5 -crf $crf -g 120 -pix_fmt yuv420p $OUT/$ID-$T-$w.webm || exit 1
    sz=$(stat -f %z $OUT/$ID-$T-$w.webm); [ $sz -le $ba ] && break
  done
  echo "  $ID-$T-$w.webm $sz (budget $ba, crf $crf)"
  for crf in 20 23 26 29 32 35; do
    ffmpeg -hide_banner -loglevel error -y -i $M -an -vf "scale=$w:-2:flags=lanczos" -c:v libx264 -profile:v high -preset slow -crf $crf -g 120 -pix_fmt yuv420p -movflags +faststart $OUT/$ID-$T-$w.mp4 || exit 1
    sz=$(stat -f %z $OUT/$ID-$T-$w.mp4); [ $sz -le $bh ] && break
  done
  echo "  $ID-$T-$w.mp4 $sz (budget $bh, crf $crf)"
done
for p in first last; do
  if [ $p = first ]; then sel=(-i $M); else sel=(-sseof -0.05 -i $M); fi
  for crf in 30 36 42 48; do
    ffmpeg -hide_banner -loglevel error -y $sel -frames:v 1 -vf "scale=704:-2:flags=lanczos" -c:v libsvtav1 -crf $crf -pix_fmt yuv420p -f avif $OUT/$ID-$T-$p.avif || exit 1
    sz=$(stat -f %z $OUT/$ID-$T-$p.avif); [ $sz -le 60000 ] && break
  done
  echo "  $ID-$T-$p.avif $sz"
done
ffprobe -v error -count_frames -select_streams v -show_entries stream=nb_read_frames,width,height -of csv=p=0 $OUT/$ID-$T-704.mp4 | sed "s/^/  frames704 /"
rm -rf $(dirname $M)
