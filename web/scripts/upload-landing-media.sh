#!/bin/sh
# Uploads landing media files to an R2 bucket under events/<file name>, through Cloudflare's REST API (CLOUDFLARE_API_TOKEN in the environment, never printed).
# Usage: CLOUDFLARE_API_TOKEN=... upload-landing-media.sh <bucket> <file>...   (bucket: apparule-media-staging or apparule-media)
# The media edge keeps a file for 30 days by its URL, so every upload rewrites EVENTS_REV in src/components/landing/media.ts:
# commit it with the upload, or the site keeps asking for the old URL and is served the old file.
set -eu
media_ts="$(dirname "$0")/../src/components/landing/media.ts"
uploaded=0
bucket=${1:?bucket}
shift
account=${CLOUDFLARE_ACCOUNT_ID:-3b397fbe3032553a92ce46c52e963b80}
: "${CLOUDFLARE_API_TOKEN:?CLOUDFLARE_API_TOKEN is not set}"
for f in "$@"; do
  name=$(basename "$f")
  case "$name" in
    *.mp4) type=video/mp4 ;;
    *.webm) type=video/webm ;;
    *.avif) type=image/avif ;;
    *) echo "skipping $name" >&2; continue ;;
  esac
  if ! printf 'header = "Authorization: Bearer %s"\n' "$CLOUDFLARE_API_TOKEN" | curl -sS --fail -m 600 --config - -o /dev/null -X PUT -H "Content-Type: $type" --data-binary @"$f" "https://api.cloudflare.com/client/v4/accounts/$account/r2/buckets/$bucket/objects/events/$name"; then
    echo "$name: upload failed" >&2
    exit 1
  fi
  echo "$name"
  uploaded=$((uploaded + 1))
done
if [ "$uploaded" -gt 0 ]; then
  rev=$(date -u +%Y%m%d%H%M%S)
  sed -i.bak "s/^export const EVENTS_REV = \".*\";$/export const EVENTS_REV = \"$rev\";/" "$media_ts" && rm -f "$media_ts.bak"
  grep -q "EVENTS_REV = \"$rev\"" "$media_ts" || { echo "could not set EVENTS_REV in $media_ts" >&2; exit 1; }
  echo "EVENTS_REV is now $rev: commit src/components/landing/media.ts with this upload"
fi
