#!/usr/bin/env bash
# Writes env/prod.json for a store build (names in env/README.md); neither value is a secret.
# shellcheck source=common.sh
. "$(dirname "$0")/common.sh"
mkdir -p "$(dirname "$ENV_FILE")"
umask 077
printf '{\n  "API_URL": "%s",\n  "APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER": "%s"\n}\n' \
  "$STORE_API_URL" "${APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER:-761227574628}" > "$ENV_FILE"
echo "wrote $ENV_FILE for $STORE_API_URL"
