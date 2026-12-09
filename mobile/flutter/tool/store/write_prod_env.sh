#!/usr/bin/env bash
# Writes env/prod.json for a store build (names in env/README.md); no value is a secret.
# shellcheck source=common.sh
. "$(dirname "$0")/common.sh"
mkdir -p "$(dirname "$ENV_FILE")"
umask 077
# The Datadog RUM application id and client token (both public by design) join the file only when both are set; RUM stays off without them.
datadog=""
if [ -n "${DD_APPLICATION_ID:-}" ] && [ -n "${DD_CLIENT_TOKEN:-}" ]; then
  datadog=$(printf ',\n  "DD_APPLICATION_ID": "%s",\n  "DD_CLIENT_TOKEN": "%s"' "$DD_APPLICATION_ID" "$DD_CLIENT_TOKEN")
fi
printf '{\n  "API_URL": "%s",\n  "APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER": "%s"%s\n}\n' \
  "$STORE_API_URL" "${APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER:-761227574628}" "$datadog" > "$ENV_FILE"
echo "wrote $ENV_FILE for $STORE_API_URL"
