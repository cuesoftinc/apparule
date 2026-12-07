#!/usr/bin/env bash
# Fetches the Rocketbox avatars the venue's audience is made of (MIT, microsoft/Microsoft-Rocketbox):
# each avatar's FBX, its colour maps and its head and body normal maps and head specular map,
# checked against the repository's git blob hashes, the textures shrunk to 1024 px PNGs. An
# avatar already fetched is skipped.
# usage: fetch_audience.sh <dir>
set -euo pipefail
DIR=$1
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=microsoft/Microsoft-Rocketbox
mkdir -p $DIR
cd $DIR
AVATARS=$(sed -n '/^AVATARS = \[/,/^\]/p' "$HERE/audience.py" | grep -oE '"[A-Za-z0-9_]+"' | tr -d '"')
for n in $AVATARS; do
  [ -s $n/done2 ] && continue
  base=
  for group in Adults Professions; do
    if gh api "repos/$REPO/contents/Assets/Avatars/$group/$n/Export" --jq '.[].name' > /dev/null 2>&1; then
      base=Assets/Avatars/$group/$n
      break
    fi
  done
  [ -n "$base" ] || { echo "no Rocketbox avatar $n"; exit 1; }
  mkdir -p $n/Export $n/Textures
  { gh api "repos/$REPO/contents/$base/Export" --jq '.[]|"Export/\(.name) \(.sha)"'
    gh api "repos/$REPO/contents/$base/Textures" --jq '.[]|"Textures/\(.name) \(.sha)"'; } > $n/list.txt
  grep -E "^Export/$n\.fbx |_color\.tga |_(head|body)_normal\.tga |_head_specular\.tga " $n/list.txt | while read p sha; do
    png=$n/${p%.tga}.png
    [ -s $png ] && continue
    [ -s $n/$p ] && [ "$(git hash-object $n/$p)" = "$sha" ] && continue
    curl -sL --fail --retry 3 -o $n/$p "https://raw.githubusercontent.com/$REPO/master/$base/$p"
    got=$(git hash-object $n/$p)
    if [ "$got" != "$sha" ]; then echo "hash mismatch $n/$p $got $sha"; exit 1; fi
    case $p in *.tga) ffmpeg -nostdin -y -loglevel error -i $n/$p -vf scale=1024:1024 $png && rm $n/$p;; esac
  done
  echo ok > $n/done2
  echo "fetched $n"
done
echo "audience: $(echo $AVATARS | wc -w | tr -d " ") avatars in $DIR"
