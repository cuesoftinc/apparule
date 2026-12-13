#!/bin/sh
# usage: seed-images.sh <source dir> <destination dir>
# Copies the generated seed photographs to <destination>/avatars/<username>.jpg and
# <destination>/posts/<post key>.jpg, the layout `make seed-local` reads.
set -eu
src=${1:?source directory}
dst=${2:?destination directory}
mkdir -p "$dst/avatars" "$dst/posts"
n=0
for f in "$src"/*.jpg; do
	[ -e "$f" ] || { echo "seed-images: no .jpg files in $src" >&2; exit 2; }
	name=$(basename "$f")
	case $name in
	avatar-*) cp "$f" "$dst/avatars/${name#avatar-}" ;;
	post-*) cp "$f" "$dst/posts/${name#post-}" ;;
	*) cp "$f" "$dst/posts/$name" ;;
	esac
	n=$((n + 1))
done
echo "seed-images: copied $n photographs to $dst ($(ls "$dst/avatars" | wc -l | tr -d ' ') avatars, $(ls "$dst/posts" | wc -l | tr -d ' ') posts)"
