#!/usr/bin/env bash
# Usage: record-release-digests.sh   (prints the lines record-staging-digests.sh prints)
# The staging release's read-back: every service's Ready revision runs the digest this release built. Env (set by release.yml's deploy job):
# GCP_PROJECT_ID, REGION, GITHUB_SHA, DEPLOYED_FILE, COMMON, MODERATION, UPLOADS, SEGMENTATION, COMMERCE, REALTIME, TRYON, LIVE_PROVIDER.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
optional=()
while read -r service image; do optional+=("$service" "$image"); done < "$DEPLOYED_FILE"
for pair in "apparule-api-realtime $REALTIME" "apparule-api-tryon $TRYON" "apparule-api-live-provider $LIVE_PROVIDER"; do
  read -r service image <<<"$pair"
  grep -q "^${service} " "$DEPLOYED_FILE" || optional+=("built:${service}" "$image")
done
"$here/record-staging-digests.sh" "$GCP_PROJECT_ID" "$REGION" "$GITHUB_SHA" apparule-api-common "$COMMON" apparule-api-moderation "$MODERATION" apparule-api-uploads "$UPLOADS" apparule-api-segmentation "$SEGMENTATION" apparule-api-commerce "$COMMERCE" "${optional[@]}"
