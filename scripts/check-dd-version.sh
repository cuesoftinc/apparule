#!/usr/bin/env bash
# Fails when a Cloud Run deploy statement in .github/workflows or .github/scripts does not set DD_VERSION.
set -uo pipefail
cd "$(dirname "$0")/.."

shopt -s nullglob
files=(.github/workflows/*.yml .github/workflows/*.yaml .github/scripts/*.sh)
checked=0
bad=0
for file in "${files[@]}"; do
  # The rollback puts a service back on a digest it ran before; it must hold the same three rules the statement checks enforce.
  if [ "$file" = .github/scripts/rollback-cloud-run.sh ]; then
    for needle in '-docker.pkg.dev/' '@sha256:' 'DD_VERSION='; do
      grep -qF -- "$needle" "$file" || { bad=$((bad + 1)); echo "$file: does not hold $needle"; }
    done
    continue
  fi
  # Join backslash-continued lines into one logical statement per line.
  joined=$(sed -e ':a' -e '/\\$/{N;s/\\\n[[:space:]]*/ /;ba' -e '}' "$file") || { echo "cannot read $file" >&2; exit 1; }
  while IFS= read -r line; do
    [[ "$line" =~ gcloud[[:space:]]+run[[:space:]]+(deploy|services[[:space:]]+update|jobs[[:space:]]+update|jobs[[:space:]]+deploy)([[:space:]]|$) ]] || continue
    checked=$((checked + 1))
    if [[ "$line" != *"DD_VERSION="* ]]; then
      bad=$((bad + 1))
      echo "$file: statement $checked does not set DD_VERSION: ${line:0:140}"
    fi
  done <<<"$joined"
done

echo "checked $checked statements, $bad without DD_VERSION"
[ "$checked" -gt 0 ] || { echo "read zero Cloud Run deploy statements" >&2; exit 1; }
[ "$bad" -eq 0 ] || exit 3
