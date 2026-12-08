#!/usr/bin/env bash
# Fails (exit 3) when a production deploy can run from anything but a published vX.Y.Z release tag on main, when the
# production workflow names the staging environment or project, or when another workflow names the Production
# project or any environment but Sandbox. Exit 1 means it read nothing.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

prod=${PRODUCTION_WORKFLOW:-.github/workflows/release-production.yml}
images=.github/scripts/production-release-images.sh
target=.github/scripts/assert-production-target.sh
[ -f "$prod" ] && [ -f "$images" ] && [ -f "$target" ] || { echo "missing $prod or its scripts" >&2; exit 1; }

bad=0
problem() { bad=$((bad + 1)); echo "$prod: $*"; }

# The on: block is the release event alone, published releases only.
on_block=$(awk '/^on:/ { inside = 1; next } inside && /^[^[:space:]#]/ { exit } inside { print }' "$prod")
[ -n "$on_block" ] || problem "has no on: block"
triggers=$(sed -nE 's/^  ([a-z_]+):.*/\1/p' <<<"$on_block" | sort -u | tr '\n' ' ')
[ "$triggers" = "release " ] || problem "triggers on '${triggers% }', not the release event alone"
grep -qE '^    types: \[released\]$' <<<"$on_block" || problem "release trigger is not types: [released]"

# Every job carries exactly the ref guard as its if:, and no other; only the deploy job holds credentials, in Production.
# shellcheck disable=SC2016 # literal text the workflow must hold
guard='    if: ${{ github.event_name == '"'release'"' && startsWith(github.ref, '"'refs/tags/v'"') }}'
jobs=0
guarded=0
job=''
job_ifs=0
job_exact=0
close_job() {
  [ -n "$job" ] || return 0
  if [ "$job_ifs" -eq 1 ] && [ "$job_exact" -eq 1 ]; then
    guarded=$((guarded + 1))
  else
    problem "job $job has $job_ifs job-level if: lines, $job_exact of them the exact release-tag guard"
  fi
}
while IFS= read -r line; do
  if [[ "$line" =~ ^\ \ ([a-z][a-z0-9_-]*):$ ]]; then
    close_job
    jobs=$((jobs + 1))
    job=${BASH_REMATCH[1]}
    job_ifs=0
    job_exact=0
  elif [[ "$line" =~ ^\ \ \ \ if: ]]; then
    job_ifs=$((job_ifs + 1))
    [ "$line" = "$guard" ] && job_exact=$((job_exact + 1))
  fi
done < <(awk '/^jobs:/ { inside = 1; next } inside' "$prod")
close_job
[ "$jobs" -gt 0 ] || problem "has no jobs"
[ "$guarded" -eq "$jobs" ] || problem "$guarded of $jobs jobs carry the release-tag if: guard"
environments=$(grep -cE '^    environment:' "$prod")
grep -qE '^    environment: Production$' "$prod" || problem "no job runs in the Production environment"
[ "$environments" -eq "$(grep -cE '^    environment: Production$' "$prod")" ] || problem "a job names an environment other than Production"
id_tokens=$(grep -cE '^      id-token: write' "$prod")
[ "$id_tokens" -eq "$environments" ] || problem "$id_tokens jobs mint a cloud token, $environments run in Production"
grep -qiE 'sandbox|sandbox-e306a' "$prod" && problem "names the staging environment or project: $(grep -niE 'sandbox' "$prod" | head -n 1)"
grep -qE '^  PRODUCTION_PROJECT: apparule-website$' "$prod" || problem "does not pin PRODUCTION_PROJECT to apparule-website"
# shellcheck disable=SC2016 # literal text the workflow and script must hold
grep -qF 'assert-production-target.sh "$VERSION" "$PROJECT" "$PRODUCTION_PROJECT"' "$prod" ||
  problem "the deploy job does not assert its ref and project"
first_auth=$(grep -n 'google-github-actions/auth' "$prod" | head -n 1 | cut -d: -f1)
first_assert=$(grep -n 'assert-production-target.sh' "$prod" | head -n 1 | cut -d: -f1)
[ -n "$first_auth" ] && [ -n "$first_assert" ] && [ "$first_assert" -lt "$first_auth" ] ||
  problem "authenticates to Google Cloud before asserting the release target"
# shellcheck disable=SC2016 # literal text the workflow and script must hold
grep -qF 'production-release-images.sh "$RELEASE_TAG"' "$prod" || problem "does not resolve the staging-tested digests"
grep -qF '^v[0-9]+\.[0-9]+\.[0-9]+$' "$images" || problem "$images does not hold the vX.Y.Z tag pattern"
# shellcheck disable=SC2016 # literal text the workflow and script must hold
grep -qF 'merge-base --is-ancestor "$commit" refs/remotes/origin/main' "$images" || problem "$images does not require the tag on main"
grep -qF '^v[0-9]+\.[0-9]+\.[0-9]+$' "$target" || problem "$target does not hold the vX.Y.Z tag pattern"

# Prints line:value for every environment a workflow declares, in scalar, flow or block form; a block with no name prints "".
environments_of() {
  awk '
    function clean(v) {
      sub(/[[:space:]]+#.*$/, "", v)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
      if (v ~ /^".*"$/ || v ~ /^\x27.*\x27$/) v = substr(v, 2, length(v) - 2)
      return v
    }
    function indent(s) { match(s, /^[[:space:]]*/); return RLENGTH }
    /^[[:space:]]*#/ { next }
    block && /^[[:space:]]*$/ { next }
    block && indent($0) <= block_indent { print block_line ":"; block = 0 }
    block && /^[[:space:]]*name:/ { v = $0; sub(/^[[:space:]]*name:/, "", v); print block_line ":" clean(v); block = 0; next }
    /^[[:space:]]*environment:/ {
      v = $0
      sub(/^[[:space:]]*environment:/, "", v)
      v = clean(v)
      if (v == "") { block = 1; block_indent = indent($0); block_line = FNR; next }
      if (v ~ /^\{/) {
        name = v
        if (match(name, /name:[[:space:]]*[^,}]+/)) { name = substr(name, RSTART + 5, RLENGTH - 5); print FNR ":" clean(name) }
        else print FNR ":" v
        next
      }
      print FNR ":" v
    }
    END { if (block) print block_line ":" }
  ' "$1"
}

# No other workflow reaches production: every environment it declares is the literal Sandbox, never an expression.
shopt -s nullglob
others=0
other_environments=0
for file in .github/workflows/*.yml .github/workflows/*.yaml; do
  [ "$file" = "$prod" ] && continue
  others=$((others + 1))
  if grep -nE 'environment:[[:space:]]*Production|name:[[:space:]]*Production|apparule-website' "$file" >/dev/null; then
    bad=$((bad + 1))
    echo "$file: names the Production environment or project: $(grep -nE 'environment:[[:space:]]*Production|name:[[:space:]]*Production|apparule-website' "$file" | head -n 1)"
  fi
  while IFS=: read -r number value; do
    other_environments=$((other_environments + 1))
    if [ "$value" != Sandbox ]; then
      bad=$((bad + 1))
      echo "$file:$number: environment '$value' is not the literal Sandbox"
    fi
  done < <(environments_of "$file")
done

echo "checked $prod ($jobs jobs, $guarded guarded, $environments in Production) and $others other workflows ($other_environments environments), $bad problems"
[ "$jobs" -gt 0 ] && [ "$others" -gt 0 ] || { echo "read no production jobs or no other workflows" >&2; exit 1; }
[ "$bad" -eq 0 ] || exit 3
