#!/usr/bin/env bash
# androidpublisher v3 helpers (the Cueprise mobile scripts' pattern), sourced by android_release.sh. Needs ACCESS_TOKEN and PACKAGE_NAME.
set +x
: "${ACCESS_TOKEN:?}" "${PACKAGE_NAME:?}"
bearer_config "$ACCESS_TOKEN" >/dev/null || exit 1

api="https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PACKAGE_NAME}"
# shellcheck disable=SC2034
upload="https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications/${PACKAGE_NAME}"
edit_id=""

redact() { sed -E 's/(ya29|eyJ)[A-Za-z0-9._-]*/[redacted]/g'; }

# Prints the response body; on an HTTP error prints the API's status and message (never the token) and fails.
call() {
  local body http detail
  body=$(mktemp)
  if ! http=$(bearer_config "$ACCESS_TOKEN" | curl --silent --show-error --config - \
    --output "$body" --write-out '%{http_code}' "$@" 2>"${body}.err"); then
    redact <"${body}.err" >&2
    rm -f "$body" "${body}.err"
    echo "Play API request failed before a response: ${*: -1}" >&2
    return 1
  fi
  rm -f "${body}.err"
  if [ "$http" -ge 400 ]; then
    detail=$(jq -r '[.error.status // "UNKNOWN", (.error.errors[0].reason // empty), (.error.message // "no message")] | join(" | ")' "$body" 2>/dev/null) \
      || detail=$(head -c 500 "$body" | redact)
    echo "Play API error: HTTP ${http} ${detail} (${*: -1})" | redact >&2
    rm -f "$body"
    return 1
  fi
  cat "$body"
  rm -f "$body"
}

open_edit() {
  edit_id=$(call --request POST --header 'Content-Type: application/json' --data '{}' "${api}/edits" | jq -er '.id') \
    || { echo "Play API did not return an edit id" >&2; exit 1; }
}

# An uncommitted edit is discarded on exit so it never lingers.
discard_edit() {
  if [ -n "$edit_id" ]; then
    call --request DELETE "${api}/edits/${edit_id}" >/dev/null || true
    edit_id=""
  fi
}

# The highest versionCode on any track, bundle or APK of the app.
play_max_version_code() {
  local tracks bundles apks
  tracks=$(call "${api}/edits/${edit_id}/tracks")
  bundles=$(call "${api}/edits/${edit_id}/bundles")
  apks=$(call "${api}/edits/${edit_id}/apks")
  jq -n --argjson tracks "$tracks" --argjson bundles "$bundles" --argjson apks "$apks" '
    [ ($tracks.tracks // [])[].releases[]?.versionCodes[]?,
      ($bundles.bundles // [])[].versionCode,
      ($apks.apks // [])[].versionCode ] | map(tonumber) | max // 0'
}
