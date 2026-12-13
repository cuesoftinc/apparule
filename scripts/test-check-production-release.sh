#!/usr/bin/env bash
# Runs check-production-release.sh against scratch copies of the workflows: the real tree passes, the Android store
# workflow may use Production only as a manual run of main, and no other workflow may.
# Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
play=.github/workflows/mobile-android-store.yml
passed=0
failed=0

fresh() {
  rm -rf "$work/t" && mkdir -p "$work/t/scripts" || exit 1
  cp -R "$root/.github" "$work/t/.github" && cp "$root/scripts/check-production-release.sh" "$work/t/scripts/" || exit 1
}
run() { (cd "$work/t" && scripts/check-production-release.sh >"$work/out" 2>&1); }
case_() {
  local name=$1 want=$2 text=$3 status
  run; status=$?
  if [ "$status" -eq "$want" ] && grep -qF -- "$text" "$work/out"; then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name: exit $status (want $want), output:"; sed 's/^/     /' "$work/out"
  fi
}
# Rewrites a line of the scratch copy of a workflow; fails the harness when the line is not there.
edit() { # file, text, replacement
  local text
  text=$(<"$work/t/$1") || exit 1
  case $text in *"$2"*) ;; *) echo "harness: '$2' is not in $1" >&2; exit 1 ;; esac
  printf '%s\n' "${text/"$2"/$3}" >"$work/t/$1"
}

fresh; case_ "the repository's own workflows pass" 0 "0 problems"
fresh; edit $play "  workflow_dispatch:" "  push:"
case_ "the Android store workflow triggered by anything but workflow_dispatch fails" 3 "not workflow_dispatch alone"
fresh; edit $play "  workflow_dispatch:" "  workflow_dispatch:"$'\n  pull_request:'
case_ "the Android store workflow with a second trigger fails" 3 "not workflow_dispatch alone"
fresh; edit $play "    if: github.ref == 'refs/heads/main'" "    if: github.ref != 'refs/heads/dev'"
case_ "the Android store job without the main guard fails" 3 "refs/heads/main if: guard"
fresh; sed -i.bak "/^    if: github.ref == 'refs\/heads\/main'\$/d" "$work/t/$play" && rm "$work/t/$play.bak"
case_ "the Android store job with no guard fails" 3 "refs/heads/main if: guard"
fresh; edit $play "          ref: main" "          ref: \${{ github.sha }}"
case_ "the Android store checkout not from main fails" 3 "checkouts take main"
fresh; edit $play "    environment: Production" "    environment: Production"$'\n    continue-on-error: true'
case_ "the Android store workflow with continue-on-error fails" 3 "carries continue-on-error"
fresh; edit $play "    environment: Production" "    environment: \${{ inputs.track }}"
case_ "the Android store job in a computed environment fails" 3 "is not the literal Production"
fresh; edit $play "    environment: Production" "    environment: Staging"
case_ "the Android store job in another environment fails" 3 "is not the literal Production"
# Every other workflow stays held to Sandbox.
fresh; other=""
for f in "$work"/t/.github/workflows/*.yml; do
  case ${f##*/} in release-production.yml | mobile-android-store.yml) ;; *) other=.github/workflows/${f##*/}; break ;; esac
done
[ -n "$other" ] || { echo "harness: no other workflow" >&2; exit 1; }
printf '\n  extra:\n    environment: Production\n' >>"$work/t/$other"
case_ "another workflow in Production fails" 3 "$other"
fresh; edit .github/workflows/release-production.yml "    environment: Production" "    environment: Sandbox"
case_ "the production workflow in Sandbox still fails" 3 "no job runs in the Production environment"

fresh; edit .github/workflows/release-production.yml "      - name: Read back api-tryon" "      - name: Read back api-tryon later"
case_ "production without a tryon read-back before common fails" 3 "prove it ready before it deploys api-common"
fresh
# Moves staging's api-common step (with its comment-free body) above the tryon steps.
python3 - "$work/t/.github/workflows/release.yml" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
i = s.index("      - name: Deploy api-tryon\n"); j = s.index("      - name: Wait for api-tryon to be ready\n")
k = s.index("      - name: Deploy api-common\n"); end = s.index("      - name: Deploy api-moderation\n")
common = s[k:end]
s = s[:k] + s[end:]
s = s[:i] + common + s[i:]
open(p, "w").write(s)
PY
case_ "staging that deploys api-common before api-tryon fails" 3 "prove it ready before it deploys api-common"

total=$((passed + failed))
echo "ran $total production release check cases, $failed failed"
[ "$total" -gt 0 ] || exit 1
[ "$failed" -eq 0 ] || exit 3
