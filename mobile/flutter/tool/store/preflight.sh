#!/usr/bin/env bash
# Refuses a store build whose env brings dev switches in, or whose code still shows sample data on prod paths (exit 3).
# shellcheck source=common.sh
. "$(dirname "$0")/common.sh"
[ -f "$ENV_FILE" ] || { echo "$ENV_FILE is missing: make mobile-store-env" >&2; exit 1; }
status=0
"$DART" tool/store/check_prod_env.dart "$ENV_FILE" "$STORE_API_URL" || status=$?
# The store build reads its Datadog keys one by one from apparule-mobile; a download or a run of a whole config could carry server secrets.
if grep -nE 'doppler[[:space:]]+(secrets[[:space:]]+download|run)' tool/store/*.sh 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -v '^tool/store/preflight.sh'; then
  echo "a store script reads a whole Doppler config; read each key with doppler secrets get" >&2
  status=3
fi
"$DART" tool/store/check_sample_reach.dart || { rc=$?; [ "$status" -ne 0 ] || status=$rc; }
echo "version $BUILD_NAME ($BUILD_NUMBER), team $APPLE_TEAM_ID, package $PACKAGE_NAME"
exit "$status"
