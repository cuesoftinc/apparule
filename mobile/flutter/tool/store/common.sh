#!/usr/bin/env bash
# Shared settings for the store scripts, sourced from mobile/flutter.
set -euo pipefail
set +x

FLUTTER=${FLUTTER:-flutter}
DART=${DART:-dart}
ENV_FILE=${ENV_FILE:-env/prod.json}
STORE_API_URL=${STORE_API_URL:-https://staging-api.apparule.com}
APPLE_TEAM_ID=${APPLE_TEAM_ID:-NRV8VYHXC8}
# shellcheck disable=SC2034
PACKAGE_NAME=io.cuesoft.apparule

[ -f pubspec.yaml ] && [ -d tool/store ] || { echo "run the store scripts from mobile/flutter" >&2; exit 1; }

pubspec_version=$(sed -nE 's/^version:[[:space:]]*([^[:space:]]+).*/\1/p' pubspec.yaml)
BUILD_NAME=${BUILD_NAME:-${pubspec_version%%+*}}
# One rising number for both stores: the commit count of the checkout being shipped.
BUILD_NUMBER=${BUILD_NUMBER:-$(git rev-list --count HEAD)}
[[ "$BUILD_NAME" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "version '$BUILD_NAME' is not MAJOR.MINOR.PATCH" >&2; exit 1; }
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || { echo "build number '$BUILD_NUMBER' is not a number" >&2; exit 1; }

# Fails unless every named variable is set; prints only the names.
require_env() {
  local missing=()
  for name in "$@"; do [ -n "${!name:-}" ] || missing+=("$name"); done
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "missing from the environment: ${missing[*]}" >&2
    exit 1
  fi
}

# Prints the curl config line that carries a bearer token; feed it to `curl --config -` so the token never sits in a command's arguments.
bearer_config() {
  [[ "${1:-}" =~ ^[A-Za-z0-9._~+/=-]+$ ]] || { echo "the access token is empty or carries characters a bearer token never has" >&2; return 1; }
  printf 'header = "Authorization: Bearer %s"\n' "$1"
}

# shellcheck disable=SC2034
BUILD_ARGS=(--release --flavor prod --dart-define-from-file="$ENV_FILE" --build-name "$BUILD_NAME" --build-number "$BUILD_NUMBER")
