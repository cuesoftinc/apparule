#!/usr/bin/env bash
# Usage: confirm-staging-digests.sh <tested commit> (<service>=<digest>)...
# Refuses when an image tag staging deployed (SOURCE_PREFIX/apparule-api-<service>:<sha12>) now resolves to another
# digest than the one staging read back from Cloud Run: the tag moved after the staging run.
set -euo pipefail
tested=${1:-}
shift || true
source_prefix=${SOURCE_PREFIX:-docker.io/cuesoft}
fail() { echo "::error::$*" >&2; exit 1; }
[[ "$tested" =~ ^[0-9a-f]{40}$ ]] || fail "tested commit '$tested' is not a full sha"
[ "$#" -gt 0 ] || fail "no service digests given"

confirmed=0
for pair in "$@"; do
  svc=${pair%%=*}
  want=${pair#*=}
  [[ "$svc" =~ ^[a-z][a-z-]*$ && "$want" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "'$pair' is not <service>=sha256:<digest>"
  # live-provider runs the common image (its own entry point), so its tag is the common one.
  image=$svc
  [ "$svc" = live-provider ] && image=common
  ref="${source_prefix}/apparule-api-${image}:${tested::12}"
  now=$(docker buildx imagetools inspect "$ref" --format '{{json .Manifest}}' 2>/dev/null | jq -r '.digest // empty' || true)
  [ -n "$now" ] || fail "$ref no longer resolves"
  [ "$now" = "$want" ] || fail "$ref now resolves to $now, not $want, the digest staging ran"
  echo "$svc: $ref still resolves to $want"
  confirmed=$((confirmed + 1))
done
echo "confirmed $confirmed tags hold the digests staging ran"
