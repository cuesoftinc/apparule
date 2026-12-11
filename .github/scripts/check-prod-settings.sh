#!/usr/bin/env bash
# Fails (exit 3) when Doppler apparule/prd lacks a setting name that apparule/stg holds and the code reads, unless
# prod-settings-staging-only.txt lists it with a reason; also when a listed name is no longer in stg or has no reason.
# Reads names only, never values. Exit 1 means it read nothing or broke. Test seam: STG_NAMES_FILE, PRD_NAMES_FILE,
# ALLOWLIST_FILE and SOURCE_DIRS replace the live configs, the list and the source folders.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1

project=${DOPPLER_PROJECT_NAME:-apparule}
allowlist=${ALLOWLIST_FILE:-.github/scripts/prod-settings-staging-only.txt}
read -r -a dirs <<<"${SOURCE_DIRS:-api web}"
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

names_of() { # <config> <override file>
  if [ -n "$2" ]; then
    sed -E 's/[[:space:]]*#.*$//; /^[[:space:]]*$/d' "$2" | sort -u
  else
    doppler secrets --only-names --json -p "$project" -c "$1" | jq -r 'keys[]' | sort -u
  fi
}
names_of stg "${STG_NAMES_FILE:-}" > "$work/stg" || { echo "could not read $project/stg names" >&2; exit 1; }
names_of prd "${PRD_NAMES_FILE:-}" > "$work/prd" || { echo "could not read $project/prd names" >&2; exit 1; }
[ -f "$allowlist" ] || { echo "missing $allowlist" >&2; exit 1; }
stg_count=$(wc -l < "$work/stg" | tr -d ' ')
prd_count=$(wc -l < "$work/prd" | tr -d ' ')
[ "$stg_count" -gt 0 ] && [ "$prd_count" -gt 0 ] || { echo "read $stg_count stg and $prd_count prd names; one config is empty" >&2; exit 1; }
for dir in "${dirs[@]}"; do [ -d "$dir" ] || { echo "source folder $dir is missing" >&2; exit 1; }; done

bad=0
: > "$work/allowed"
while IFS= read -r line; do
  [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
  name=${line%%[[:space:]#]*}
  reason=$(sed -E 's/^[^#]*#[[:space:]]*//' <<<"$line")
  if ! [[ "$name" =~ ^[A-Z][A-Z0-9_]*$ ]] || [ "$reason" = "$line" ] || [ -z "$reason" ]; then
    bad=$((bad + 1)); echo "$allowlist: '$line' needs NAME # one-line reason"; continue
  fi
  grep -qx "$name" "$work/stg" || { bad=$((bad + 1)); echo "$allowlist: $name is not in $project/stg any more; remove the line"; continue; }
  echo "$name" >> "$work/allowed"
done < "$allowlist"
sort -u -o "$work/allowed" "$work/allowed"

read_by_code() { # <name>: true when a source file outside tests, docs and examples names it
  grep -rqw --exclude-dir=node_modules --exclude-dir=.next --exclude-dir=.git --exclude-dir=dist --exclude-dir=build \
    --exclude-dir=testdata --exclude-dir=tests --exclude-dir=__tests__ --exclude-dir=docs --exclude-dir=venv --exclude-dir=.venv \
    --exclude='*_test.go' --exclude='*.test.*' --exclude='*.spec.*' --exclude='test_*.py' --exclude='conftest.py' \
    --exclude='*.md' --exclude='*.example' --exclude='*.lock' --exclude='package-lock.json' -e "$1" "${dirs[@]}"
}

missing=$(comm -23 "$work/stg" "$work/prd")
checked=0
reported=0
skipped_unread=0
while IFS= read -r name; do
  [ -n "$name" ] || continue
  checked=$((checked + 1))
  grep -qx "$name" "$work/allowed" && continue
  if read_by_code "$name"; then
    reported=$((reported + 1)); bad=$((bad + 1))
    echo "$project/prd lacks $name: staging has it and the code reads it; set it in prd, or list it in $allowlist with a reason if it is staging-only"
  else
    skipped_unread=$((skipped_unread + 1))
  fi
done <<<"$missing"
echo "check-prod-settings: $stg_count stg names, $prd_count prd names, $checked in stg only, $(wc -l < "$work/allowed" | tr -d ' ') allowed, $skipped_unread unread by code, $reported missing from prd"
[ "$bad" -eq 0 ] || exit 3
