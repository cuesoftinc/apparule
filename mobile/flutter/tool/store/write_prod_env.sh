#!/usr/bin/env bash
# Writes env/prod.json for a store build (names in env/README.md); no value is a secret.
# shellcheck source=common.sh
. "$(dirname "$0")/common.sh"
mkdir -p "$(dirname "$ENV_FILE")"
umask 077
# The Datadog RUM application id and client token (both public by design) join the file only when both are set; RUM stays off without them.
# Unset, each is read by name from the Doppler project apparule-mobile, which holds public values only. Never `doppler secrets download`
# or `doppler run`, and never a config that holds server secrets: preflight.sh fails on both.
for key in DD_APPLICATION_ID DD_CLIENT_TOKEN; do
  if [ -z "${!key:-}" ] && command -v doppler >/dev/null 2>&1; then
    value=$(doppler secrets get "$key" --project apparule-mobile --config "${APPARULE_MOBILE_DOPPLER_CONFIG:-prd}" --plain 2>/dev/null) || value=""
    export "$key=$value"
  fi
done
datadog=""
if [ -n "${DD_APPLICATION_ID:-}" ] && [ -n "${DD_CLIENT_TOKEN:-}" ]; then
  datadog=$(printf ',\n  "DD_APPLICATION_ID": "%s",\n  "DD_CLIENT_TOKEN": "%s"' "$DD_APPLICATION_ID" "$DD_CLIENT_TOKEN")
fi
printf '{\n  "API_URL": "%s",\n  "APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER": "%s"%s\n}\n' \
  "$STORE_API_URL" "${APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER:-761227574628}" "$datadog" > "$ENV_FILE"
echo "wrote $ENV_FILE for $STORE_API_URL"
