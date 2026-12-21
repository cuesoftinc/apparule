#!/usr/bin/env bash
# Fail (exit 3) when a workflow or composite action can read GH_PACKAGES_TOKEN or GH_REPOS_READ_TOKEN.
#
# apparule is public. The org-admin PAT is held here only as a Dependabot secret,
# for the dependabot.yml registries (owner decision, 20 Dec 2026; cuesoft-iac
# scripts/rotate-github-pat.ts PUBLIC_DEPENDABOT_EXCEPTIONS). Dependabot-triggered
# workflow runs can read the Dependabot store, so the exception is safe only while no
# workflow names the secret or dumps the whole secrets context.
#
#   scripts/check-dependabot-pat.sh             scan .github/workflows and .github/actions
#   scripts/check-dependabot-pat.sh --self-test plant each pattern and require a failure
set -euo pipefail

# Case-insensitive, as workflow expressions are. Any secrets[...] index is flagged (format() can build the name),
# as is passing the whole context: toJSON(secrets), a bare ${{ secrets }} and `secrets: inherit`, which hands a
# called (possibly remote, unscanned) workflow every secret of a Dependabot-triggered run.
pattern='secrets\.gh_packages_token|secrets\.gh_repos_read_token|secrets\s*\[|tojson\(\s*secrets\s*\)|\{\{\s*secrets\s*\}\}|secrets:\s*inherit'

scan() {
  local hits rc=0
  hits="$(grep -rniE "$pattern" "$@" --include='*.yml' --include='*.yaml')" || rc=$?
  if ((rc > 1)); then
    echo "check-dependabot-pat: could not read $*" >&2
    return 2
  fi
  if [[ -n "$hits" ]]; then
    printf '%s\n' "$hits" >&2
    echo "A workflow can read GH_PACKAGES_TOKEN, which apparule holds for Dependabot registries only. Use GITHUB_TOKEN or OBSERVABILITY_DEPLOY_KEY." >&2
    return 3
  fi
}

if [[ "${1:-}" == "--self-test" ]]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  for line in \
    'token: ${{ secrets.GH_PACKAGES_TOKEN }}' \
    'token: ${{ secrets.gh_packages_token }}' \
    'token: ${{ secrets.GH_REPOS_READ_TOKEN }}' \
    "token: \${{ secrets['GH_PACKAGES_TOKEN'] }}" \
    "token: \${{ secrets[format('GH_{0}', 'PACKAGES_TOKEN')] }}" \
    'all: ${{ toJSON(secrets) }}' \
    'all: ${{ toJson(secrets) }}' \
    'all: ${{ secrets }}' \
    'secrets: inherit'; do
    printf 'env:\n  X: %s\n' "$line" >"$tmp/planted.yml"
    rc=0
    scan "$tmp" 2>/dev/null || rc=$?
    if ((rc != 3)); then
      echo "self-test: the check missed (exit $rc): $line" >&2
      exit 1
    fi
  done
  printf 'env:\n  X: ${{ secrets.GITHUB_TOKEN }}\n' >"$tmp/planted.yml"
  scan "$tmp"
  echo "self-test: ok"
  exit 0
fi

# dependabot.yml is the one intended reader, so only workflows and composite actions are scanned.
scan .github/workflows .github/actions
