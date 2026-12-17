#!/usr/bin/env bash
# ios_signing.sh install|remove: the stored Apple Distribution certificate and App Store profile, in a throwaway keychain.
# CI signs with these, never with Xcode's cloud-managed signing: that mints a new Apple Development certificate on every
# ephemeral runner until the team hits Apple's certificate cap and every iOS release fails.
# install needs IOS_DISTRIBUTION_P12_BASE64, IOS_DISTRIBUTION_P12_PASSWORD (both from the environment) and IOS_APP_STORE_PROFILE_BASE64;
# it appends IOS_KEYCHAIN and IOS_PROFILE_NAME to $GITHUB_ENV when that is set. remove deletes the keychain and the profile.
set -euo pipefail
set +x

step=${1:?install or remove}
keychain=${IOS_KEYCHAIN:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/apparule-dist.keychain-db}
profiles="$HOME/Library/MobileDevice/Provisioning Profiles"
xprofiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"

case "$step" in
  install)
    for name in IOS_DISTRIBUTION_P12_BASE64 IOS_DISTRIBUTION_P12_PASSWORD IOS_APP_STORE_PROFILE_BASE64; do
      [ -n "${!name:-}" ] || { echo "missing from the environment: $name (the stored signing material; see docs/mobile-release.md)" >&2; exit 1; }
    done
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    printf '%s' "$IOS_DISTRIBUTION_P12_BASE64" | base64 -D > "$work/dist.p12"
    # Repack the certificate under a throwaway word (macOS LibreSSL: Homebrew OpenSSL 3+ writes a p12 that security rejects), so the stored password is read from the environment and never travels as an argument.
    export REPACK_WORD
    REPACK_WORD=$(uuidgen)
    /usr/bin/openssl pkcs12 -in "$work/dist.p12" -passin env:IOS_DISTRIBUTION_P12_PASSWORD -nodes -out "$work/dist.pem"
    /usr/bin/openssl pkcs12 -export -in "$work/dist.pem" -passout env:REPACK_WORD -out "$work/plain.p12"
    security delete-keychain "$keychain" 2>/dev/null || true
    security create-keychain -p "" "$keychain"
    security set-keychain-settings -lut 3600 "$keychain"
    security unlock-keychain -p "" "$keychain"
    security import "$work/plain.p12" -k "$keychain" -P "$REPACK_WORD" -T /usr/bin/codesign -T /usr/bin/security > /dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "" "$keychain" > /dev/null
    security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')
    security find-identity -v -p codesigning "$keychain" | grep -q 'Apple Distribution' || { echo "no Apple Distribution identity in the stored certificate" >&2; exit 1; }
    printf '%s' "$IOS_APP_STORE_PROFILE_BASE64" | base64 -D > "$work/app.mobileprovision"
    security cms -D -i "$work/app.mobileprovision" > "$work/profile.plist"
    uuid=$(plutil -extract UUID raw -o - "$work/profile.plist")
    pname=$(plutil -extract Name raw -o - "$work/profile.plist")
    expires=$(plutil -extract ExpirationDate raw -o - "$work/profile.plist")
    appid=$(plutil -extract Entitlements.application-identifier raw -o - "$work/profile.plist")
    case "$appid" in *.io.cuesoft.apparule) ;; *) echo "the profile is for $appid, not io.cuesoft.apparule" >&2; exit 1 ;; esac
    mkdir -p "$profiles" "$xprofiles"
    cp "$work/app.mobileprovision" "$profiles/$uuid.mobileprovision"
    cp "$work/app.mobileprovision" "$xprofiles/$uuid.mobileprovision"
    echo "installed profile '$pname' for $appid, expires $expires"
    if [ -n "${GITHUB_ENV:-}" ]; then
      echo "IOS_KEYCHAIN=$keychain" >> "$GITHUB_ENV"
      echo "IOS_PROFILE_NAME=$pname" >> "$GITHUB_ENV"
      echo "IOS_PROFILE_UUID=$uuid" >> "$GITHUB_ENV"
    fi
    ;;
  remove)
    [ -z "${IOS_PROFILE_UUID:-}" ] || rm -f "$profiles/$IOS_PROFILE_UUID.mobileprovision" "$xprofiles/$IOS_PROFILE_UUID.mobileprovision"
    security delete-keychain "$keychain" 2>/dev/null || true
    ;;
  *) echo "usage: ios_signing.sh install|remove" >&2; exit 1 ;;
esac
