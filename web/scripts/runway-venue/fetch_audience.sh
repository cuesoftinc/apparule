#!/bin/zsh
# Fetches the Rocketbox avatars the venue's audience is made of (MIT, microsoft/Microsoft-Rocketbox):
# each avatar's FBX and colour textures, checked against the repository's git blob hashes, the
# textures shrunk to 1024 px PNGs. An avatar already fetched is skipped.
# usage: fetch_audience.sh <dir>
set -euo pipefail
DIR=$1
HERE=${0:A:h}
REPO=microsoft/Microsoft-Rocketbox
mkdir -p $DIR
cd $DIR
AVATARS=($(sed -n '/^AVATARS = \[/,/^\]/p' $HERE/audience.py | grep -oE '"[A-Za-z0-9_]+"' | tr -d '"'))
for n in $AVATARS; do
  [ -s $n/done ] && continue
  base=Assets/Avatars/Adults/$n
  mkdir -p $n/Export $n/Textures
  { gh api "repos/$REPO/contents/$base/Export" --jq '.[]|"Export/\(.name) \(.sha)"'
    gh api "repos/$REPO/contents/$base/Textures" --jq '.[]|"Textures/\(.name) \(.sha)"'; } > $n/list.txt
  grep -E "^Export/$n\.fbx |_color\.tga " $n/list.txt | while read p sha; do
    curl -sL --fail --retry 3 -o $n/$p "https://raw.githubusercontent.com/$REPO/master/$base/$p"
    got=$(git hash-object $n/$p)
    if [ "$got" != "$sha" ]; then echo "hash mismatch $n/$p $got $sha"; exit 1; fi
    case $p in *.tga) ffmpeg -y -loglevel error -i $n/$p -vf scale=1024:1024 $n/${p%.tga}.png && rm $n/$p;; esac
  done
  echo ok > $n/done
  echo "fetched $n"
done
echo "audience: ${#AVATARS} avatars in $DIR"
