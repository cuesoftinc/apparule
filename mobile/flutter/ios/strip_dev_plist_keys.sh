#!/bin/sh
# Drops the dev flavor's local-network Info.plist keys from a configuration that sets APPARULE_STRIP_DEV_PLIST_KEYS.
set -eu
[ "${APPARULE_STRIP_DEV_PLIST_KEYS:-NO}" = YES ] || exit 0
plist="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
buddy=/usr/libexec/PlistBuddy
"$buddy" -c "Delete :NSLocalNetworkUsageDescription" "$plist" 2>/dev/null || true
"$buddy" -c "Delete :NSAppTransportSecurity:NSAllowsLocalNetworking" "$plist" 2>/dev/null || true
if [ "$("$buddy" -c "Print :NSAppTransportSecurity" "$plist" 2>/dev/null | grep -c ' = ' || true)" = 0 ]; then
  "$buddy" -c "Delete :NSAppTransportSecurity" "$plist" 2>/dev/null || true
fi
for key in NSLocalNetworkUsageDescription NSAppTransportSecurity:NSAllowsLocalNetworking; do
  if "$buddy" -c "Print :$key" "$plist" >/dev/null 2>&1; then
    echo "error: $key is still in $plist" >&2
    exit 1
  fi
done
