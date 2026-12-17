#!/usr/bin/env bash
# ios_release.sh archive|upload: the signed prod archive, then its upload to App Store Connect (TestFlight).
# Signs manually with the stored Apple Distribution certificate and App Store profile (tool/store/ios_signing.sh installs them in CI).
# Never cloud-managed signing: -allowProvisioningUpdates mints a new Apple Development certificate on every ephemeral runner until the
# team hits Apple's certificate cap. The upload needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 (the .p8 text) or ASC_KEY_PATH.
# shellcheck source=common.sh
. "$(dirname "$0")/common.sh"
step=${1:?archive or upload}
ARCHIVE=${ARCHIVE:-build/ios/archive/Apparule-prod.xcarchive}
EXPORT_DIR=${EXPORT_DIR:-build/ios/export}
IOS_PROFILE_NAME=${IOS_PROFILE_NAME:-Apparule iOS App Store}

case "$step" in
  archive)
    security find-identity -v -p codesigning | grep -q 'Apple Distribution' || { echo "no Apple Distribution certificate in a keychain: tool/store/ios_signing.sh install (docs/mobile-release.md)" >&2; exit 1; }
    tool/store/preflight.sh
    "$FLUTTER" build ios --config-only "${BUILD_ARGS[@]}"
    "$DART" tool/store/strip_ios_dev_plugins.dart
    rm -rf "$ARCHIVE"
    # The profile settings go to the Runner target through its xcconfig: on the command line they reach every Swift package target, which refuses a profile.
    printf 'CODE_SIGN_STYLE = Manual\nCODE_SIGN_IDENTITY = Apple Distribution\nPROVISIONING_PROFILE_SPECIFIER = %s\n' "$IOS_PROFILE_NAME" > ios/Flutter/Signing.xcconfig
    xcodebuild -workspace ios/Runner.xcworkspace -scheme prod -configuration Release-prod \
      -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
      DEVELOPMENT_TEAM="$APPLE_TEAM_ID" archive
    app="$ARCHIVE/Products/Applications/Runner.app"
    entitlements=$(codesign -d --entitlements - --xml "$app" 2>/dev/null)
    grep -q 'appattest-environment' <<<"$entitlements" || { echo "the archive lost the App Attest entitlement" >&2; exit 1; }
    grep -q 'com.apple.developer.applesignin' <<<"$entitlements" || { echo "the archive lost the Sign in with Apple entitlement" >&2; exit 1; }
    grep -q 'aps-environment' <<<"$entitlements" || { echo "the archive lost the Push Notifications entitlement" >&2; exit 1; }
    plist=$(plutil -p "$app/Info.plist")
    for dev in NSLocalNetworkUsageDescription NSAllowsLocalNetworking; do
      if grep -q "$dev" <<<"$plist"; then echo "the archive still carries $dev" >&2; exit 1; fi
    done
    tool/store/check_ios_app.sh "$app"
    echo "archived $BUILD_NAME ($BUILD_NUMBER) at $ARCHIVE"
    ;;
  upload)
    [ -d "$ARCHIVE" ] || { echo "no archive at $ARCHIVE: make mobile-ios-archive" >&2; exit 1; }
    built=$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleVersion' "$ARCHIVE/Info.plist")
    [ "$built" = "$BUILD_NUMBER" ] || { echo "the archive is build $built, this checkout is $BUILD_NUMBER: archive again" >&2; exit 1; }
    require_env ASC_KEY_ID ASC_ISSUER_ID
    keys=$(mktemp -d)
    trap 'rm -rf "$keys"' EXIT
    key="$keys/AuthKey_${ASC_KEY_ID}.p8"
    if [ -n "${ASC_KEY_PATH:-}" ]; then
      cp "$ASC_KEY_PATH" "$key"
    else
      require_env ASC_KEY_P8
      printf '%s\n' "$ASC_KEY_P8" > "$key"
    fi
    chmod 600 "$key"
    grep -q 'BEGIN PRIVATE KEY' "$key" || { echo "the App Store Connect key is not a .p8 private key" >&2; exit 1; }
    options="$keys/ExportOptions.plist"
    cp tool/store/ios_export_options.plist "$options"
    /usr/libexec/PlistBuddy -c "Add :provisioningProfiles dict" "$options"
    /usr/libexec/PlistBuddy -c "Add :provisioningProfiles:$PACKAGE_NAME string $IOS_PROFILE_NAME" "$options"
    rm -rf "$EXPORT_DIR"
    # The key only authenticates the upload to App Store Connect; there is no -allowProvisioningUpdates, so nothing is created in the account.
    xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT_DIR" -exportOptionsPlist "$options" \
      -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
    echo "uploaded $BUILD_NAME ($BUILD_NUMBER) to App Store Connect; it appears in TestFlight once processed"
    ;;
  *) echo "usage: ios_release.sh archive|upload" >&2; exit 1 ;;
esac
