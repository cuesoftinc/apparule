#!/bin/sh
# Uploads landing media files to an R2 bucket under events/<file name>, through Cloudflare's REST API (CLOUDFLARE_API_TOKEN in the environment, never printed).
# Usage: CLOUDFLARE_API_TOKEN=... upload-landing-media.sh <bucket> <file>...   (bucket: apparule-media-staging or apparule-media)
set -eu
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
  code=$(curl -sS -m 600 -o /dev/null -w "%{http_code}" -X PUT -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" -H "Content-Type: $type" --data-binary @"$f" "https://api.cloudflare.com/client/v4/accounts/$account/r2/buckets/$bucket/objects/events/$name")
  [ "$code" = 200 ] || { echo "$name: HTTP $code" >&2; exit 1; }
  echo "$name"
done
