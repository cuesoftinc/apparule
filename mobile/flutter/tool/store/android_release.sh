#!/usr/bin/env bash
# android_release.sh bundle|upload: the upload-key-signed prod app bundle, then its release to a Google Play track.
# bundle needs APPARULE_ANDROID_KEYSTORE_PATH (or _BASE64), _PASSWORD, APPARULE_ANDROID_KEY_ALIAS and APPARULE_ANDROID_KEY_PASSWORD.
# upload needs ACCESS_TOKEN, or PLAY_SERVICE_ACCOUNT and GCLOUD_ACCOUNT to mint one; TRACK (internal) and RELEASE_STATUS (draft).
# shellcheck source=common.sh
. "$(dirname "$0")/common.sh"
step=${1:?bundle or upload}
AAB=build/app/outputs/bundle/prodRelease/app-prod-release.aab
TRACK=${TRACK:-internal}
# A Play app that has never been published accepts only draft releases.
RELEASE_STATUS=${RELEASE_STATUS:-draft}

case "$step" in
  bundle)
    tool/store/preflight.sh
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    if [ -z "${APPARULE_ANDROID_KEYSTORE_PATH:-}" ] && [ -n "${APPARULE_ANDROID_KEYSTORE_BASE64:-}" ]; then
      printf '%s' "$APPARULE_ANDROID_KEYSTORE_BASE64" | base64 --decode > "$tmp/upload.keystore"
      export APPARULE_ANDROID_KEYSTORE_PATH="$tmp/upload.keystore"
    fi
    require_env APPARULE_ANDROID_KEYSTORE_PATH APPARULE_ANDROID_KEYSTORE_PASSWORD APPARULE_ANDROID_KEY_ALIAS APPARULE_ANDROID_KEY_PASSWORD
    [ -s "$APPARULE_ANDROID_KEYSTORE_PATH" ] || { echo "the upload keystore is empty" >&2; exit 1; }
    rm -f "$AAB"
    "$FLUTTER" build appbundle "${BUILD_ARGS[@]}"
    signer=$(keytool -printcert -jarfile "$AAB")
    if grep -q 'CN=Android Debug' <<<"$signer" || ! grep -q 'SHA256:' <<<"$signer"; then
      echo "the bundle is not signed with the upload key" >&2
      exit 1
    fi
    echo "built $BUILD_NAME ($BUILD_NUMBER) at $AAB, upload key $(grep -m1 'SHA256:' <<<"$signer" | sed 's/^[[:space:]]*//')"
    ;;
  upload)
    [ -s "$AAB" ] || { echo "no bundle at $AAB: make mobile-android-bundle" >&2; exit 1; }
    if [ -z "${ACCESS_TOKEN:-}" ]; then
      require_env PLAY_SERVICE_ACCOUNT GCLOUD_ACCOUNT
      gcloud_token=$(gcloud auth print-access-token --account="$GCLOUD_ACCOUNT") \
        || { echo "gcloud could not print an access token for $GCLOUD_ACCOUNT" >&2; exit 1; }
      ACCESS_TOKEN=$(bearer_config "$gcloud_token" | curl --silent --show-error --fail --config - \
        --header 'Content-Type: application/json' \
        --data '{"scope":["https://www.googleapis.com/auth/androidpublisher"],"lifetime":"900s"}' \
        "https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/${PLAY_SERVICE_ACCOUNT}:generateAccessToken" | jq -er '.accessToken') \
        || { echo "could not mint a Play token as $PLAY_SERVICE_ACCOUNT" >&2; exit 1; }
      unset gcloud_token
    fi
    # shellcheck source=play_api.sh
    . tool/store/play_api.sh
    trap discard_edit EXIT
    open_edit
    max=$(play_max_version_code)
    [ "$BUILD_NUMBER" -gt "$max" ] || { echo "versionCode $BUILD_NUMBER is not above Play's $max: set BUILD_NUMBER and rebuild" >&2; exit 1; }
    code=$(call --request POST --header 'Content-Type: application/octet-stream' \
      --data-binary "@${AAB}" "${upload}/edits/${edit_id}/bundles?uploadType=media" | jq -er '.versionCode') \
      || { echo "the bundle upload returned no versionCode" >&2; exit 1; }
    [ "$code" = "$BUILD_NUMBER" ] || { echo "Play read versionCode $code, this checkout is $BUILD_NUMBER: rebuild the bundle" >&2; exit 1; }
    call --request PUT --header 'Content-Type: application/json' \
      --data "$(jq -n --arg track "$TRACK" --arg name "$BUILD_NAME ($code)" --arg status "$RELEASE_STATUS" --arg code "$code" \
        '{track: $track, releases: [{name: $name, status: $status, versionCodes: [$code]}]}')" \
      "${api}/edits/${edit_id}/tracks/${TRACK}" >/dev/null
    call --request POST "${api}/edits/${edit_id}:commit" >/dev/null
    edit_id=""
    echo "released $BUILD_NAME ($code) to the $TRACK track as $RELEASE_STATUS"
    ;;
  *) echo "usage: android_release.sh bundle|upload" >&2; exit 1 ;;
esac
