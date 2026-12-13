#!/usr/bin/env bash
# Runs the production settings gate against fixture name lists: it passes on the fixtures and fails (exit 3) when a name
# the code reads is removed from prd, when an allowlist line has no reason or names a setting stg lost, and exits 1 on an empty config.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
gate=.github/scripts/check-prod-settings.sh
fx=scripts/fixtures-prod-settings
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

failures=0
cases=0
expect() { # <expected exit> <label> <output must contain or empty> -- env assignments
  local want=$1 label=$2 text=$3
  shift 4
  cases=$((cases + 1))
  local out got
  out=$(env STG_NAMES_FILE="$fx/stg.names" PRD_NAMES_FILE="$fx/prd.names" ALLOWLIST_FILE="$fx/allow.txt" SOURCE_DIRS="$fx/src" "$@" "$gate" 2>&1)
  got=$?
  if [ "$got" -ne "$want" ] || { [ -n "$text" ] && ! grep -qF -- "$text" <<<"$out"; }; then
    failures=$((failures + 1)); echo "FAIL $label: exit $got, wanted $want ($text)"; printf '  %s\n' "${out//$'\n'/$'\n'  }"
  fi
}

expect 0 "fixtures pass" ""  --
grep -v '^PAYSTACK_PUBLIC_KEY$' "$fx/prd.names" > "$work/prd-without-public-key"
expect 3 "a name the code reads is removed from prd" "prd lacks PAYSTACK_PUBLIC_KEY" -- PRD_NAMES_FILE="$work/prd-without-public-key"
grep -v '^PAYSTACK_SECRET_KEY$' "$fx/prd.names" > "$work/prd-without-secret"
expect 3 "the secret key is removed from prd" "prd lacks PAYSTACK_SECRET_KEY" -- PRD_NAMES_FILE="$work/prd-without-secret"
printf '# nothing is staging-only\n' > "$work/empty-allow"
expect 3 "a staging-only name loses its allowlist line" "prd lacks STAGING_ONLY_MODE" -- ALLOWLIST_FILE="$work/empty-allow"
printf 'STAGING_ONLY_MODE\n' > "$work/no-reason"
expect 3 "an allowlist line has no reason" "needs NAME # one-line reason" -- ALLOWLIST_FILE="$work/no-reason"
printf 'STAGING_ONLY_MODE # staging only\nGONE_FROM_STG # was staging only\n' > "$work/stale"
expect 3 "an allowlist line names a setting stg lost" "GONE_FROM_STG is not in" -- ALLOWLIST_FILE="$work/stale"
: > "$work/empty-names"
expect 1 "prd reads empty" "one config is empty" -- PRD_NAMES_FILE="$work/empty-names"

echo "test-check-prod-settings: $cases cases, $failures failed"
[ "$failures" -eq 0 ] || exit 3
