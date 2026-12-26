#!/usr/bin/env bash
# Runs check-production-release.sh against scratch copies of the workflows: the real tree passes, the two store workflows
# may use the Store environment only on a published release tag, the production deploy follows the changes verdict, and no
# other workflow may name Production or Store.
# Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
android=.github/workflows/mobile-android-store.yml
ios=.github/workflows/mobile-ios-store.yml
prod=.github/workflows/release-production.yml
guard="\${{ github.event_name == 'release' && startsWith(github.ref, 'refs/tags/v')"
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
# The try-on jobs roll only through deploy-tryon-jobs.sh: the job loop that looked the drape job up in the services' region fails.
# shellcheck disable=SC2016 # literal workflow text
loop='        run: |'$'\n''          for job in apparule-tryon-drape apparule-tryon-body; do'$'\n''            gcloud run jobs update "$job" --region "$REGION" --image "$TRYON" --quiet'$'\n''          done'
for wf in $prod .github/workflows/release.yml; do
  fresh; edit "$wf" "        run: .github/scripts/deploy-tryon-jobs.sh \"\$TRYON\" " "$loop"$'\n''#'
  case_ "${wf##*/} rolling the try-on jobs in a loop fails" 3 "does not roll the try-on jobs through deploy-tryon-jobs.sh"
  # shellcheck disable=SC2016 # literal workflow text
  extra='      - name: Deploy one job'$'\n''        run: gcloud run jobs update apparule-tryon-body --image "$TRYON"'$'\n''      - name: Deploy api-tryon jobs'
  fresh; edit "$wf" "      - name: Deploy api-tryon jobs" "$extra"
  case_ "${wf##*/} rolling a job outside the script fails" 3 "rolls a Cloud Run job outside deploy-tryon-jobs.sh"
done
# Both store workflows run only on a published release tag, in Store.
for store in $android $ios; do
  fresh; edit "$store" "  release:"$'\n'"    types: [released]" "  workflow_dispatch:"
  case_ "${store##*/} on a manual trigger fails" 3 "not the release event alone"
  fresh; edit "$store" "  release:"$'\n'"    types: [released]" "  release:"$'\n'"    types: [released]"$'\n'"  workflow_dispatch:"
  case_ "${store##*/} with a manual trigger beside the release fails" 3 "keeps a manual trigger"
  fresh; edit "$store" "    types: [released]" "    types: [published]"
  case_ "${store##*/} on prereleases fails" 3 "not types: [released]"
  rel="    needs: [guard, changes, journeys]"$'\n'"    if: "
  fresh; edit "$store" "$rel$guard && needs.changes.outputs.mobile == 'true' }}" "${rel}needs.changes.outputs.mobile == 'true' }}"
  case_ "${store##*/} release job without the tag guard fails" 3 "job release's if: is not its exact release-tag guard"
  fresh; edit "$store" "$rel$guard && needs.changes.outputs.mobile == 'true' }}" "$rel$guard }}"
  case_ "${store##*/} release job that ignores the changes verdict fails" 3 "job release's if: is not its exact release-tag guard"
  fresh; edit "$store" "$guard && needs.changes.outputs.mobile == 'true' }}" "$guard }}"
  case_ "${store##*/} journeys job that ignores the changes verdict fails" 3 "job journeys's if: is not its exact release-tag guard"
  # Nothing reaches a store without both phones' 13-step journey on the release's app (v1.2.34, 23 Dec 2026).
  fresh; edit "$store" "    needs: [guard, changes, journeys]" "    needs: [guard, changes]"
  case_ "${store##*/} release job that does not need the journeys fails" 3 "does not need the journeys job running release-journeys.sh"
  fresh; edit "$store" "run: .github/scripts/release-journeys.sh \"\$RELEASE_TAG\"" "run: echo skipped"
  case_ "${store##*/} journeys job that does not run the gate fails" 3 "does not need the journeys job running release-journeys.sh"
  fresh; edit "$store" "run: .github/scripts/release-journeys.sh \"\$RELEASE_TAG\"" "run: .github/scripts/release-journeys.sh \"\$RELEASE_TAG\" || true"
  case_ "${store##*/} journeys gate whose failure is swallowed fails" 3 "does not need the journeys job running release-journeys.sh"
  fresh; edit "$store" "run: .github/scripts/release-journeys.sh \"\$RELEASE_TAG\"" "run: .github/scripts/release-journeys.sh \"\$RELEASE_TAG\" | tee -a out"
  case_ "${store##*/} journeys gate piped into tee fails" 3 "does not need the journeys job running release-journeys.sh"
  fresh; edit "$store" "      - name: Require a 13-step PASS from both phones on this app" "      - name: Require a 13-step PASS from both phones on this app"$'\n'"        if: \${{ false }}"
  case_ "${store##*/} journeys gate step with an if: fails" 3 "carries a step-level if:"
  fresh; edit "$store" "        run: .github/scripts/release-journeys.sh" "        shell: cat {0}"$'\n'"        run: .github/scripts/release-journeys.sh"
  case_ "${store##*/} journeys gate step with a shell override fails" 3 "overrides the shell"
  fresh; edit "$store" "  journeys:"$'\n' "  journeys:"$'\n'"    defaults:"$'\n'"      run:"$'\n'"        shell: cat {0}"$'\n'
  case_ "${store##*/} journeys job with shell defaults fails" 3 "overrides the shell"
  fresh; edit "$store" "jobs:"$'\n' "defaults:"$'\n'"  run:"$'\n'"    shell: cat {0}"$'\n'"jobs:"$'\n'
  case_ "${store##*/} with workflow shell defaults fails" 3 "sets workflow defaults:"
  # A release is server only unless its notes say Apps: ship (v1.2.35, 24 Dec 2026).
  fresh; edit "$store" "        run: .github/scripts/release-apps.sh >> \"\$GITHUB_OUTPUT\"" "        run: echo ship=true >> \"\$GITHUB_OUTPUT\""
  case_ "${store##*/} that does not read the Apps: ship marker fails" 3 "does not build only on the release's Apps: ship marker"
  fresh; edit "$store" "      mobile: \${{ steps.apps.outputs.ship == 'true' && steps.changes.outputs.changed == 'true' }}" "      mobile: \${{ steps.changes.outputs.changed }}"
  case_ "${store##*/} that builds on a changed app alone fails" 3 "does not build only on the release's Apps: ship marker"
  fresh; edit "$store" "          SHIPPED_JOB: " "          OTHER_JOB: "
  case_ "${store##*/} that compares with releases that uploaded nothing fails" 3 "does not build only on the release's Apps: ship marker"
  fresh; edit "$store" "          SHIPPED_JOB: \"mobile · " "          SHIPPED_JOB: \"not the upload · "
  case_ "${store##*/} whose base job is not its upload job fails" 3 "does not build only on the release's Apps: ship marker"
  fresh; edit "$store" "        id: apps"$'\n' "        id: other"$'\n'
  case_ "${store##*/} whose marker step is not the one read fails" 3 "does not build only on the release's Apps: ship marker"
  fresh; edit "$store" "        id: apps"$'\n' "        id: apps"$'\n'"        if: \${{ false }}"$'\n'
  case_ "${store##*/} Apps: ship step with an if: fails" 3 "the Apps: ship step carries an if:"
  fresh; edit "$store" "  journeys:" "  phones:"
  case_ "${store##*/} without a journeys job fails" 3 "not guard, changes, skipped, journeys and release"
  fresh; edit "$store" "$guard && needs.changes.outputs.mobile != 'true' }}" "$guard }}"
  case_ "${store##*/} skipped job that ignores the changes verdict fails" 3 "job skipped's if: is not its exact release-tag guard"
  fresh; edit "$store" "    environment: Store" "    environment: Production"
  case_ "${store##*/} in Production fails" 3 "is not the literal Store"
  fresh; edit "$store" "    environment: Store" "    environment: \${{ github.ref_name }}"
  case_ "${store##*/} in a computed environment fails" 3 "is not the literal Store"
  fresh; edit "$store" "    environment: Store" "    environment: Store"$'\n'"    continue-on-error: true"
  case_ "${store##*/} with continue-on-error fails" 3 "carries continue-on-error"
  fresh; edit "$store" "          ref: \${{ github.sha }}" "          ref: main"
  case_ "${store##*/} checkout of anything but the gated commit fails" 3 "checkouts take the gated release commit"
  fresh; edit "$store" "        run: .github/scripts/assert-production-release.sh \"\$RELEASE_TAG\"" "        run: echo gated"
  case_ "${store##*/} without the release gate fails" 3 "does not gate the release tag"
  fresh; edit "$store" "          REASON: \${{ needs.changes.outputs.reason }}" "          REASON: \${{ secrets.ASC_KEY_P8 }}"
  case_ "${store##*/} reading a secret outside the release job fails" 3 "reads a secret outside the release job"
done
# The production deploy runs on the changes job's verdict and shows a skip as its own job.
fresh; edit $prod "$guard && needs.changes.outputs.deploy == 'true' }}"$'\n'"    runs-on: ubuntu-latest"$'\n'"    timeout-minutes: 10" "$guard }}"$'\n'"    runs-on: ubuntu-latest"$'\n'"    timeout-minutes: 10"
case_ "the promote job that ignores the changes verdict fails" 3 "job promote has 1 job-level if: lines, 0 of them"
fresh; edit $prod "  skipped:" "  quiet:"
case_ "the production workflow without a skipped job fails" 3 "no skipped job"
fresh; edit $prod "          echo \"::notice::Production" "          .github/scripts/deploy-with-retry.sh true; echo \"::notice::Production"
case_ "a skipped job that runs a script fails" 3 "the skipped job does more than write its reason"
fresh; edit $prod "release-production.yml api/ web/ " "release-production.yml api/ "
case_ "a changes job that does not compare the web fails" 3 "does not compare api/, web/"
# Every other workflow stays held to Sandbox.
fresh; other=""
for f in "$work"/t/.github/workflows/*.yml; do
  case ${f##*/} in release-production.yml | mobile-android-store.yml | mobile-ios-store.yml | mobile-journey.yml) ;; *) other=.github/workflows/${f##*/}; break ;; esac
done
[ -n "$other" ] || { echo "harness: no other workflow" >&2; exit 1; }
printf '\n  extra:\n    environment: Production\n' >>"$work/t/$other"
case_ "another workflow in Production fails" 3 "$other"
fresh; printf '\n  extra:\n    environment: Store\n' >>"$work/t/$other"
case_ "another workflow in Store fails" 3 "environment 'Store' is not the literal Sandbox"
fresh; printf '\n  extra:\n    environment: MobileJourney\n' >>"$work/t/$other"
case_ "another workflow reading the phone journey's sign-in fails" 3 "environment 'MobileJourney' is not the literal Sandbox"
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
fresh; edit .github/workflows/release-production.yml "      - name: Read back api-commerce" "      - name: Read back api-commerce later"
case_ "production without a commerce read-back before common fails" 3 "does not read api-commerce back before it deploys api-common"
fresh
# Moves staging's api-commerce step back below api-common.
python3 - "$work/t/.github/workflows/release.yml" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
k = s.index("      - name: Deploy api-commerce\n"); end = s.index("      # common next:")
commerce = s[k:end]
s = s[:k] + s[end:]
m = s.index("      # media is required:")
s = s[:m] + commerce + s[m:]
open(p, "w").write(s)
PY
case_ "staging that deploys api-common before api-commerce fails" 3 "does not deploy api-commerce before it deploys api-common"
# A staging run that built nothing still deploys and records its digests, and a run that did not fails.
fresh; edit .github/workflows/release.yml "    if: \${{ needs.guard.result == 'success' && !cancelled() && needs.images.result == 'success' }}"$'\n'"    runs-on: ubuntu-latest"$'\n'"    environment: Sandbox"$'\n'"    permissions:"$'\n'"      contents: read"$'\n'"      id-token: write # Workload Identity Federation: no JSON keys"$'\n'"    env:"$'\n'"      REGION:" "    runs-on: ubuntu-latest"$'\n'"    environment: Sandbox"$'\n'"    permissions:"$'\n'"      contents: read"$'\n'"      id-token: write # Workload Identity Federation: no JSON keys"$'\n'"    env:"$'\n'"      REGION:"
case_ "staging deploy job without the status check fails" 3 "so a run that built nothing would skip it and record no staging-digests"
fresh; edit .github/workflows/release.yml '[ "$DEPLOY_RESULT" = success ]' 'true'
case_ "staging without the recorded guard fails" 3 "has no recorded job that fails the run unless the deploy job succeeded"
fresh; edit .github/workflows/release-production.yml "    needs: guard"$'\n'"    if:" "    if:"
case_ "production changes job that does not wait for the release guard fails" 3 "does not run the org release guard first"
fresh; edit .github/workflows/mobile-ios-store.yml "    uses: cuesoftinc/.github/.github/workflows/release-guard.yml@v1" "    uses: ./.github/workflows/noop.yml"
case_ "store workflow without the org release guard fails" 3 "does not run the org release guard first"

total=$((passed + failed))
echo "ran $total production release check cases, $failed failed"
[ "$total" -gt 0 ] || exit 1
[ "$failed" -eq 0 ] || exit 3
