#!/usr/bin/env bash
# Usage: deploy-with-retry.sh <command...>; retries only when the region is out of CPU quota.
# An image Cloud Run cannot pull is never retried: each attempt mints a failed revision, and release.yml deploys
# from the project's Artifact Registry, where the digest exists before the deploy starts.
set -uo pipefail
attempts=0
log=$(mktemp)
# Retry CPU quota errors for up to 20 minutes after the first attempt; idle instances free their CPU within 15.
deadline=$((SECONDS + 1200))
while :; do
  attempts=$((attempts + 1))
  "$@" 2>&1 | tee "$log"
  status=${PIPESTATUS[0]}
  [ "$status" -eq 0 ] && exit 0
  grep -qE 'Quota exceeded for total allowable CPU' "$log" || exit "$status"
  [ "$SECONDS" -lt "$deadline" ] || exit "$status"
  echo "The region is out of CPU quota, retrying in 60s (attempt ${attempts}, up to 20 minutes)"
  sleep 60
done
