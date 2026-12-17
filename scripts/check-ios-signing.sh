#!/usr/bin/env bash
# Fails (exit 3) when the iOS store release can sign through Xcode's cloud-managed signing again.
# -allowProvisioningUpdates and automatic signing mint a new Apple Development certificate on every ephemeral CI runner until the
# team reaches Apple's certificate cap, and every iOS release then fails ("maximum number of certificates").
# The store scripts and workflow must sign with the stored distribution certificate and profile (mobile/flutter/tool/store/ios_signing.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
files=(mobile/flutter/tool/store/ios_release.sh mobile/flutter/tool/store/ios_signing.sh mobile/flutter/tool/store/ios_export_options.plist .github/workflows/mobile-ios-store.yml Makefile)
bad=0
for f in "${files[@]}"; do
  [ -f "$f" ] || { echo "check-ios-signing: $f is missing" >&2; exit 1; }
  # comments may name what is forbidden
  if grep -vE '^[[:space:]]*(#|//)' "$f" | grep -nE 'allowProvisioningUpdates|CODE_SIGN_STYLE=Automatic|<string>automatic</string>'; then
    echo "check-ios-signing: $f signs through cloud-managed (automatic) signing; use the stored certificate and profile" >&2
    bad=1
  fi
done
grep -q 'ios_signing.sh install' .github/workflows/mobile-ios-store.yml || { echo "check-ios-signing: the iOS store workflow does not install the stored signing material" >&2; bad=1; }
grep -q 'Manual' mobile/flutter/tool/store/ios_release.sh || { echo "check-ios-signing: ios_release.sh does not sign manually" >&2; bad=1; }
[ "$bad" = 0 ] || exit 3
echo "check-ios-signing: the iOS store release signs with the stored certificate and profile"
