#!/usr/bin/env bash
# Fails (exit 3) when a production deploy can run from anything but a published vX.Y.Z release tag on main, when the
# production workflow names the staging environment or project, runs a script from the tag's tree, signs in before its
# gate, skips a gate, check, deploy or read-back step with its own if: or continue-on-error:, promotes digests staging did
# not record or leaves out the web rollout and its read-back, deploys without the changes job's verdict or skips without a
# named skipped job, or when another workflow names the Production project or any environment but Sandbox, with one
# exception: the two store workflows may run in the Store environment, which holds the signing and store credentials, only
# on a published release tag (see store_workflows); and mobile-journey.yml alone names MobileJourney, the staging sign-in.
# Exit 1 means it read nothing.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

prod=${PRODUCTION_WORKFLOW:-.github/workflows/release-production.yml}
staging=${STAGING_WORKFLOW:-.github/workflows/release.yml}
gate=.github/scripts/assert-production-release.sh
images=.github/scripts/production-release-images.sh
target=.github/scripts/assert-production-target.sh
web=.github/scripts/app-hosting-release.sh
for file in "$prod" "$staging" "$gate" "$images" "$target" "$web"; do
  [ -f "$file" ] || { echo "missing $file" >&2; exit 1; }
done

bad=0
problem() { bad=$((bad + 1)); echo "$prod: $*"; }
problem_in() { bad=$((bad + 1)); echo "$1: $2"; }

# The on: block is the release event alone, published releases only.
on_block=$(awk '/^on:/ { inside = 1; next } inside && /^[^[:space:]#]/ { exit } inside { print }' "$prod")
[ -n "$on_block" ] || problem "has no on: block"
triggers=$(sed -nE 's/^  ([a-z_]+):.*/\1/p' <<<"$on_block" | sort -u | tr '\n' ' ')
[ "$triggers" = "release " ] || problem "triggers on '${triggers% }', not the release event alone"
grep -qE '^    types: \[released\]$' <<<"$on_block" || problem "release trigger is not types: [released]"

# Every job carries exactly one if:, the release-tag guard: the guard and changes jobs alone, the skipped job with the changes job's
# no-change verdict, every other job with its change verdict. Only the deploy job holds credentials, in Production.
# shellcheck disable=SC2016 # literal text the workflow must hold
tag_guard='github.event_name == '"'release'"' && startsWith(github.ref, '"'refs/tags/v'"')'
guard_for() { # job name, the changes output a verdict reads (the workflow's part)
  case $1 in
    changes | guard) echo "    if: \${{ ${tag_guard} }}" ;;
    skipped) echo "    if: \${{ ${tag_guard} && needs.changes.outputs.$2 != 'true' }}" ;;
    *) echo "    if: \${{ ${tag_guard} && needs.changes.outputs.$2 == 'true' }}" ;;
  esac
}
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
    problem "job $job has $job_ifs job-level if: lines, $job_exact of them its exact release-tag guard: $(guard_for "$job" deploy)"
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
    [ "$line" = "$(guard_for "$job" deploy)" ] && job_exact=$((job_exact + 1))
  fi
done < <(awk '/^jobs:/ { inside = 1; next } inside' "$prod")
close_job
[ "$jobs" -gt 0 ] || problem "has no jobs"
[ "$guarded" -eq "$jobs" ] || problem "$guarded of $jobs jobs carry the release-tag if: guard"

# The org release guard (cuesoftinc/.github release-guard.yml) runs first: it refuses a release whose commit CI did not pass or
# that is not on main, and the changes job, which every other job needs, waits for it.
release_guard_ok() { # file
  awk '/^  guard:$/ { inside = 1; next } inside && /^  [a-z][a-z0-9_-]*:$/ { exit } inside { print }' "$1" |
    grep -qxE '    uses: cuesoftinc/\.github/\.github/workflows/release-guard\.yml@(main|v[0-9]+(\.[0-9]+){0,2})' &&
    awk '/^  changes:$/ { inside = 1; next } inside && /^  [a-z][a-z0-9_-]*:$/ { exit } inside { print }' "$1" | grep -qxF '    needs: guard'
}
release_guard_ok "$prod" || problem "does not run the org release guard first, with the changes job needing it"
{ grep -qE '^  changes:$' "$prod" && grep -qE '^  skipped:$' "$prod"; } ||
  problem "has no changes job deciding the deploy and no skipped job showing a deploy it skipped"
# shellcheck disable=SC2016 # literal text the workflow must hold
grep -qF 'release-changes.sh "$RELEASE_TAG" release-production.yml api/ web/ docs/api/openapi.yaml .github/scripts/ .github/workflows/release-production.yml' "$prod" ||
  problem "the changes job does not compare api/, web/, docs/api/openapi.yaml, the deploy scripts and this workflow with the last release"
environments=$(grep -cE '^    environment:' "$prod")
grep -qE '^    environment: Production$' "$prod" || problem "no job runs in the Production environment"
[ "$environments" -eq "$(grep -cE '^    environment: Production$' "$prod")" ] || problem "a job names an environment other than Production"
id_tokens=$(grep -cE '^      id-token: write' "$prod")
[ "$id_tokens" -eq "$environments" ] || problem "$id_tokens jobs mint a cloud token, $environments run in Production"
# The one staging name allowed is the project whose registry the images are copied from, pinned in the workflow's env.
grep -qiE 'sandbox|sandbox-e306a' < <(grep -vxF '  STAGING_IMAGES_PROJECT: sandbox-e306a' "$prod") && problem "names the staging environment or project: $(grep -vxF '  STAGING_IMAGES_PROJECT: sandbox-e306a' "$prod" | grep -niE 'sandbox' | head -n 1)"
grep -qxF '  STAGING_IMAGES_PROJECT: sandbox-e306a' "$prod" || problem "does not pin STAGING_IMAGES_PROJECT to sandbox-e306a, the registry the tested images are copied from"
grep -qE 'SOURCE_PREFIX: \$\{\{ vars\.GCP_REGION \}\}-docker\.pkg\.dev/\$\{\{ env\.STAGING_IMAGES_PROJECT \}\}/cuesoft$' "$prod" ||
  problem "does not copy the tested images from the staging project's Artifact Registry"
grep -qxF '          COPY_VIA: cloud-build' "$prod" ||
  problem "does not copy the tested images with COPY_VIA: cloud-build; a copy through the runner streams every layer out of the staging registry over the internet (billed egress)"
grep -qxF '          CLOUD_BUILD_SERVICE_ACCOUNT: apparule-image-copy@${{ vars.GCP_PROJECT_ID }}.iam.gserviceaccount.com' "$prod" ||
  problem "the Cloud Build copy does not run as apparule-image-copy, the account that holds only the two registries and logs (never the deploy, default Cloud Build or compute account)"
grep -qiE 'docker\.io|DOCKER_USERNAME|DOCKER_PASSWORD' "$prod" && problem "reaches Docker Hub, which is rate limited; production copies from the staging project's Artifact Registry"

grep -qE '^  PRODUCTION_PROJECT: apparule-website$' "$prod" || problem "does not pin PRODUCTION_PROJECT to apparule-website"
# shellcheck disable=SC2016 # literal text the workflow and script must hold
grep -qF 'assert-production-target.sh "$VERSION" "$PROJECT" "$PRODUCTION_PROJECT" "$WEB_PROJECT" "$WEB_BACKEND"' "$prod" ||
  problem "the deploy job does not assert its ref, project and web variables"
# shellcheck disable=SC2016 # literal text the workflow and script must hold
grep -qF 'assert-production-release.sh "$RELEASE_TAG"' "$prod" || problem "the promote job does not gate the release tag"
# shellcheck disable=SC2016 # literal text the workflow and script must hold
grep -qF 'production-release-images.sh "$RELEASE_TAG"' "$prod" || problem "does not read the digests staging recorded"
grep -qF '^v[0-9]+\.[0-9]+\.[0-9]+$' "$gate" || problem "$gate does not hold the vX.Y.Z tag pattern"
# shellcheck disable=SC2016 # literal text the script must hold
grep -qF 'merge-base --is-ancestor "$commit" refs/remotes/origin/main' "$gate" || problem "$gate does not require the tag on main"
grep -qF '^v[0-9]+\.[0-9]+\.[0-9]+$' "$target" || problem "$target does not hold the vX.Y.Z tag pattern"
grep -qF -- '--name staging-digests' "$images" || problem "$images does not take the digests staging recorded"
{ grep -qF 'developerconnect.gitRepositoryLinks.fetchReadToken' "$web" && grep -qF 'developerconnect.gitRepositoryLinks.get' "$web"; } ||
  problem "$web's preflight does not test the Developer Connect repository link and read token the rollout uses"
grep -qE 'docker (buildx|pull|manifest)|imagetools' "$images" && problem "$images reads a registry; the digests come from the staging record only"

# One line per step: job, position, flags, name. C checkout, M ref: main, S registry or cloud sign-in (an action or an
# inline docker login or gcloud auth), G gate, X another repository script, P web preflight, R web rollout, V web
# read-back, U a Cloud Run deploy, A the release read-back, B a service read-back, K a git command that moves the tree,
# I the step's own if: or continue-on-error:, W a gate whose run line is not the bare script call.
steps_of() {
  awk '
    function flush() {
      if (!step) return
      f = ""
      if (text ~ /uses: actions\/checkout@/) f = f "C"
      if (text ~ /\n          ref: main\n/) f = f "M"
      if (text ~ /uses: (docker\/login-action|google-github-actions\/auth)@/ || text ~ /docker[[:space:]]+login/ || text ~ /gcloud[^\n]*[[:space:]]auth[[:space:]]+(login|activate-service-account|print-access-token)/) f = f "S"
      if (text ~ /\.github\/scripts\/assert-production-(release|target)\.sh/) {
        f = f "G"
        if (run !~ /^        run: \.github\/scripts\/assert-production-(release|target)\.sh( "\$[A-Z_]+")*$/) f = f "W"
      }
      else if (text ~ /\.github\/scripts\/[a-z-]+\.sh/ && text !~ /deploy-lock\.sh/) f = f "X"
      if (text ~ /app-hosting-release\.sh preflight/) f = f "P"
      if (text ~ /app-hosting-release\.sh rollout/) f = f "R"
      if (text ~ /app-hosting-release\.sh verify/) f = f "V"
      if (text ~ /gcloud run services update/) f = f "U"
      if (text ~ /\/ready/) f = f "A"
      if (text ~ /\.github\/scripts\/verify-cloud-run-release\.sh/) f = f "B"
      if (text ~ /git (checkout|switch|restore|worktree|reset)/) f = f "K"
      if (text ~ /\n(        |      - )(if|continue-on-error):/) f = f "I"
      print job "\t" step "\t" (f == "" ? "-" : f) "\t" name
      step = 0
    }
    /^jobs:/ { inside = 1; next }
    !inside { next }
    /^  [a-z][a-z0-9_-]*:$/ { flush(); job = $1; sub(/:$/, "", job); count = 0; next }
    /^      - / { flush(); count++; step = count; name = $0; sub(/^      - (name: )?/, "", name); text = "\n" $0 "\n"; run = ""; next }
    step { text = text $0 "\n"; if ($0 ~ /^        run:/) run = $0 }
    END { flush() }
  ' "$1"
}
steps=$(steps_of "$prod")
[ -n "$steps" ] || problem "has no steps"
checkouts=$(awk -F'\t' '$3 ~ /C/' <<<"$steps" | wc -l | tr -d ' ')
from_main=$(awk -F'\t' '$3 ~ /C/ && $3 ~ /M/' <<<"$steps" | wc -l | tr -d ' ')
[ "$checkouts" -gt 0 ] && [ "$checkouts" -eq "$from_main" ] ||
  problem "$from_main of $checkouts checkouts take main; a step would run a script from the tag's tree"
while IFS=$'\t' read -r job position _ name; do
  problem "job $job step $position ($name) moves the checked-out tree with git"
done < <(awk -F'\t' '$3 ~ /K/' <<<"$steps")
while IFS=$'\t' read -r job position _ name; do
  problem "job $job step $position ($name) carries its own if: or continue-on-error:, so it can be skipped or ignored"
done < <(awk -F'\t' '$3 ~ /I/ && $3 ~ /[GPRVUABSX]/' <<<"$steps")
while IFS=$'\t' read -r job position _ name; do
  problem "job $job step $position ($name) calls its gate with more than the bare script"
done < <(awk -F'\t' '$3 ~ /W/' <<<"$steps")
job_tolerant=$(grep -cE '^    continue-on-error:' "$prod")
[ "$job_tolerant" -eq 0 ] || problem "$job_tolerant jobs carry continue-on-error:"
critical=$(awk -F'\t' '$3 ~ /[GPRVUABSX]/' <<<"$steps" | wc -l | tr -d ' ')
while IFS= read -r job; do
  gate_at=$(awk -F'\t' -v j="$job" '$1 == j && $3 ~ /G/ { print $2; exit }' <<<"$steps")
  # The skipped job only writes its reason: no checkout, sign-in or script, so it needs no gate.
  if [ "$job" = skipped ]; then
    [ -z "$(awk -F'\t' '$1 == "skipped" && $3 != "-"' <<<"$steps")" ] || problem "the skipped job does more than write its reason"
    continue
  fi
  if [ -z "$gate_at" ]; then
    problem "job $job runs no gate script"
    continue
  fi
  while IFS=$'\t' read -r _ position _ name; do
    problem "job $job step $position ($name) signs in or runs a script before the gate at step $gate_at"
  done < <(awk -F'\t' -v j="$job" -v g="$gate_at" '$1 == j && $2 < g && ($3 ~ /S/ || $3 ~ /X/)' <<<"$steps")
done < <(cut -f1 <<<"$steps" | sort -u)
# The web: preflight before the first service deploy, rollout after the release read-back, its read-back after it.
at() { awk -F'\t' -v f="$1" '$1 == "deploy" && $3 ~ f { print $2; exit }' <<<"$steps"; }
preflight_at=$(at P)
deploy_at=$(at U)
readback_at=$(at A)
rollout_at=$(at R)
web_verify_at=$(at V)
[ -n "$preflight_at" ] && [ -n "$deploy_at" ] && [ "$preflight_at" -lt "$deploy_at" ] ||
  problem "the deploy job does not check the web rollout before its first service deploy"
[ -n "$rollout_at" ] && [ -n "$readback_at" ] && [ "$rollout_at" -gt "$readback_at" ] ||
  problem "the deploy job does not roll the web out after the API release read-back"
[ -n "$web_verify_at" ] && [ -n "$rollout_at" ] && [ "$web_verify_at" -gt "$rollout_at" ] ||
  problem "the deploy job does not read the web rollout back after starting it"
# shellcheck disable=SC2016 # literal text the workflow must hold
{ grep -qF '${{ vars.FIREBASE_APPHOSTING_BACKEND_ID }}' "$prod" && grep -qF '${{ vars.FIREBASE_PROJECT_ID }}' "$prod"; } ||
  problem "does not take FIREBASE_APPHOSTING_BACKEND_ID and FIREBASE_PROJECT_ID from the Production environment"

# Staging records what production promotes: the read-back digests, uploaded as staging-digests after the revisions are Ready.
staging_steps=$(steps_of "$staging")
record_at=$(awk -F'\t' '$1 == "deploy" && $4 ~ /^Record the digests staging runs$/ { print $2; exit }' <<<"$staging_steps")
upload_at=$(awk -F'\t' '$1 == "deploy" && $4 ~ /^Upload the digests staging runs$/ { print $2; exit }' <<<"$staging_steps")
ready_at=$(awk -F'\t' '$1 == "deploy" && $3 ~ /A/ { print $2; exit }' <<<"$staging_steps")
[ -n "$record_at" ] && [ -n "$upload_at" ] && [ -n "$ready_at" ] && [ "$ready_at" -lt "$record_at" ] && [ "$record_at" -lt "$upload_at" ] ||
  problem_in "$staging" "does not record and upload the digests it runs after its revisions are Ready"
{ grep -qE 'record-(staging|release)-digests.sh' "$staging" && grep -qE '^          name: staging-digests$' "$staging"; } ||
  problem_in "$staging" "does not upload record-staging-digests.sh's lines as the artifact staging-digests"

# A staging run that built nothing must still deploy and record: the deploy job runs whenever the images job succeeded (a skipped
# build job would otherwise skip it, and the run would pass with no staging-digests), and a final job fails the run if it did not.
deploy_if=$(awk '/^  deploy:$/ { inside = 1; next } inside && /^  [a-z-]+:$/ { exit } inside && /^    if:/ { print }' "$staging")
# shellcheck disable=SC2016 # literal text the workflow must hold
[ "$deploy_if" = '    if: ${{ needs.guard.result == '"'success'"' && !cancelled() && needs.images.result == '"'success'"' }}' ] ||
  problem_in "$staging" "deploy job's if: is not needs.guard.result == 'success' && !cancelled() && needs.images.result == 'success', so a run that built nothing would skip it and record no staging-digests, or an untested commit would deploy"
recorded_job=$(awk '/^  recorded:$/ { inside = 1; next } inside && /^  [a-z-]+:$/ { exit } inside { print }' "$staging")
{ grep -qE '^    needs: \[images, deploy\]$' <<<"$recorded_job" && grep -qE "^    if: \\$\{\{ always\(\) && needs.images.result == 'success' \}\}$" <<<"$recorded_job" &&
  grep -qF 'DEPLOY_RESULT: ${{ needs.deploy.result }}' <<<"$recorded_job" && grep -qF '[ "$DEPLOY_RESULT" = success ]' <<<"$recorded_job"; } ||
  problem_in "$staging" "has no recorded job that fails the run unless the deploy job succeeded"

# Staging runs media (the Transcoder), so its deploy fails when the stack lacks the service rather than recording it as unstaged.
media_step=$(awk '/^      - name: Deploy api-media$/ { inside = 1; next } inside && /^      - name:/ { exit } inside { print }' "$staging")
grep -qE '^          REQUIRE_DECLARED: "1"$' <<<"$media_step" ||
  problem_in "$staging" "does not require apparule-api-media to be declared (REQUIRE_DECLARED), so staging could skip video"

# Every service staging builds is deployed to production: none is left out, skipped for a missing digest, or optional.
# live-provider is the common image's second binary, so staging builds no image of its own for it.
built=$(grep -oE '"service":"[a-z-]+"' "$staging" | cut -d'"' -f4 | grep -vx web)
[ -n "$built" ] || problem_in "$staging" "lists no services in SERVICES"
services_checked=0
for svc in $built live-provider; do
  services_checked=$((services_checked + 1))
  grep -qE "gcloud run services update apparule-api-${svc}( |\$)" "$prod" || problem "does not deploy apparule-api-${svc}, which staging builds"
  # shellcheck disable=SC2016 # literal text of the script's default list
  grep -qE "(^|[[:space:]])${svc}( |\$)" <(sed -n 's/^services=\${SERVICES:-\(.*\)}$/\1/p' "$images") || problem_in "$images" "does not require a recorded digest for ${svc}"
done
grep -qE 'optional=\$\{OPTIONAL_SERVICES' "$images" && problem_in "$images" "still treats a service as optional, so a missing digest would skip it"
grep -nE '\[ -z "\$[A-Z_]+_DIGEST" \]|!= \*@ \]\]' "$prod" > /dev/null && problem "skips a service that has no digest: $(grep -nE '\[ -z "\$[A-Z_]+_DIGEST" \]|!= \*@ \]\]' "$prod" | head -n 1)"
grep -qE '^      REQUIRE_DECLARED: "1"$' "$prod" || problem "does not set REQUIRE_DECLARED, so a service the stack does not declare would be skipped"
for svc in media realtime tryon live-provider; do
  grep -qE "deploy-if-exists\.sh apparule-api-${svc} " "$prod" || problem "does not deploy apparule-api-${svc} through deploy-if-exists.sh, which fails a service with no digest"
done

# The try-on jobs are rolled only by deploy-tryon-jobs.sh, which finds each in the region the worker starts it in and reads its image back.
# A loop over job names in the services' region skipped production's europe-west4 drape job on every release until 15 Dec 2026.
for wf in "$staging" "$prod"; do
  # shellcheck disable=SC2016 # literal text the workflow must hold
  grep -qE '^        run: \.github/scripts/deploy-tryon-jobs\.sh "\$TRYON" ' "$wf" || problem_in "$wf" "does not roll the try-on jobs through deploy-tryon-jobs.sh"
  grep -nE 'gcloud run jobs (update|deploy)|DEPLOY_KIND' "$wf" > /dev/null &&
    problem_in "$wf" "rolls a Cloud Run job outside deploy-tryon-jobs.sh, which could miss its region: $(grep -nE 'gcloud run jobs (update|deploy)|DEPLOY_KIND' "$wf" | head -n 1)"
done

# tryon rolls out, and is proven serving, before common: common names the worker's stock clothing in each portrait it asks for, so the
# worker that draws that clothing must already be live, or a portrait in the old clothing is kept as current.
for wf in "$staging" "$prod"; do
  names=$(grep -nE '^      - name: ' "$wf")
  tryon_at=$(awk -F: '/- name: Deploy api-tryon$/ { print $1; exit }' <<<"$names")
  gate_at=$(awk -F: '/- name: (Wait for api-tryon to be ready|Read back api-tryon)$/ { print $1; exit }' <<<"$names")
  common_at=$(awk -F: '/- name: Deploy api-common$/ { print $1; exit }' <<<"$names")
  [ -n "$tryon_at" ] && [ -n "$gate_at" ] && [ -n "$common_at" ] && [ "$tryon_at" -lt "$gate_at" ] && [ "$gate_at" -lt "$common_at" ] ||
    problem_in "$wf" "does not deploy api-tryon and prove it ready before it deploys api-common"
done

# commerce rolls out, and production proves it serving, before common: from #976 common refuses money events on the results route, so
# the commerce that still sent them there must be gone first. Until common is live they wait on its payments subscription.
for wf in "$staging" "$prod"; do
  names=$(grep -nE '^      - name: ' "$wf")
  commerce_at=$(awk -F: '/- name: Deploy api-commerce$/ { print $1; exit }' <<<"$names")
  common_at=$(awk -F: '/- name: Deploy api-common$/ { print $1; exit }' <<<"$names")
  [ -n "$commerce_at" ] && [ -n "$common_at" ] && [ "$commerce_at" -lt "$common_at" ] ||
    problem_in "$wf" "does not deploy api-commerce before it deploys api-common"
done
names=$(grep -nE '^      - name: ' "$prod")
readback_at=$(awk -F: '/- name: Read back api-commerce$/ { print $1; exit }' <<<"$names")
common_at=$(awk -F: '/- name: Deploy api-common$/ { print $1; exit }' <<<"$names")
[ -n "$readback_at" ] && [ -n "$common_at" ] && [ "$readback_at" -lt "$common_at" ] ||
  problem_in "$prod" "does not read api-commerce back before it deploys api-common"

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

# The two store workflows are the other workflows allowed an environment: Store, which admits only v* tags and holds the
# signing keys and store credentials. They run only on a published release: the release event alone, no manual trigger,
# exactly the guard, changes, skipped, journeys and release jobs (the release job needing journeys, which refuses without a 13-step
# journey PASS from both phones on the release's mobile/ tree), each with its exact release-tag guard (the release job and the skipped job
# on the changes job's verdict), the changes job gating the tag before it compares, every checkout the gated commit, only the
# release job in Store and the only one reading a secret, and nothing allowed to continue on error.
store_workflows=".github/workflows/mobile-android-store.yml .github/workflows/mobile-ios-store.yml"
check_store_workflow() {
  local file=$1 on_block triggers line job job_names='' wrong=0 environments env_readers checkouts gated
  store_problem() { bad=$((bad + 1)); echo "$file: $*"; }
  on_block=$(awk '/^on:/ { inside = 1; next } inside && /^[^[:space:]#]/ { exit } inside { print }' "$file")
  triggers=$(sed -nE 's/^  ([a-z_]+):.*/\1/p' <<<"$on_block" | sort -u | tr '\n' ' ')
  [ "$triggers" = "release " ] || store_problem "triggers on '${triggers% }', not the release event alone"
  grep -qE '^    types: \[released\]$' <<<"$on_block" || store_problem "release trigger is not types: [released]"
  grep -q 'workflow_dispatch' "$file" && store_problem "keeps a manual trigger"
  while IFS= read -r line; do
    if [[ "$line" =~ ^\ \ ([a-z][a-z0-9_-]*):$ ]]; then
      job=${BASH_REMATCH[1]}
      job_names="$job_names$job "
    elif [[ "$line" =~ ^\ \ \ \ if: ]] && [ "$line" != "$(guard_for "$job" mobile)" ]; then
      wrong=$((wrong + 1))
      store_problem "job $job's if: is not its exact release-tag guard: $(guard_for "$job" mobile)"
    fi
  done < <(awk '/^jobs:/ { inside = 1; next } inside' "$file")
  [ "$job_names" = "guard changes skipped journeys release " ] || store_problem "has jobs '${job_names% }', not guard, changes, skipped, journeys and release"
  [ "$(grep -cE '^    if:' "$file")" -eq 5 ] || store_problem "does not give each of its 5 jobs exactly one if:"
  # Nothing reaches a store unless both phones passed the 13-step journey on the release's mobile/ tree (fails closed).
  # shellcheck disable=SC2016 # literal text the workflow must hold
  { awk '/^jobs:$/ { jobs = 1 } jobs && /^  journeys:$/ { inside = 1; next } inside && /^  [a-z][a-z0-9_-]*:$/ { exit } inside { print }' "$file" |
      grep -qxF '        run: .github/scripts/release-journeys.sh "$RELEASE_TAG"' &&
      awk '/^jobs:$/ { jobs = 1 } jobs && /^  release:$/ { inside = 1; next } inside && /^  [a-z][a-z0-9_-]*:$/ { exit } inside { print }' "$file" |
      grep -qxF '    needs: [guard, changes, journeys]'; } ||
    store_problem "the release job does not need the journeys job running release-journeys.sh (both phones, 13 steps PASS)"
  awk '/^jobs:$/ { jobs = 1 } jobs && /^  journeys:$/ { inside = 1; next } inside && /^  [a-z][a-z0-9_-]*:$/ { exit } inside { print }' "$file" |
    grep -qE '^      (- )?if:|^        if:' && store_problem "the journeys job carries a step-level if:, so its gate could be skipped"
  # A shell override would run the gate as a no-op that succeeds.
  awk '/^jobs:$/ { jobs = 1 } jobs && /^  journeys:$/ { inside = 1; next } inside && /^  [a-z][a-z0-9_-]*:$/ { exit } inside { print }' "$file" |
    grep -qE '^ *(- )?(shell|defaults):' && store_problem "the journeys job overrides the shell, so its gate could run as a no-op"
  grep -qE '^defaults:' "$file" && store_problem "sets workflow defaults:, which could override the gate's shell"
  release_guard_ok "$file" || store_problem "does not run the org release guard first, with the changes job needing it"
  environments=$(environments_of "$file" | wc -l | tr -d ' ')
  [ "$environments" -eq 1 ] && grep -qxF '    environment: Store' "$file" &&
    [ "$(awk '/^  [a-z][a-z0-9_-]*:$/ { job = $1 } /^    environment: Store$/ { print job }' "$file")" = "release:" ] ||
    store_problem "does not run the release job, and it alone, in the literal Store environment"
  env_readers=$(awk '/^  [a-z][a-z0-9_-]*:$/ { job = $NF } /secrets\./ { print job }' "$file" | sort -u | tr '\n' ' ')
  [ -z "$env_readers" ] || [ "$env_readers" = "release: " ] || store_problem "reads a secret outside the release job: ${env_readers% }"
  # shellcheck disable=SC2016 # literal text the workflow must hold
  { grep -qF '.github/scripts/assert-production-release.sh "$RELEASE_TAG"' "$file" && grep -qF '.github/scripts/release-changes.sh "$RELEASE_TAG" ' "$file"; } ||
    store_problem "the changes job does not gate the release tag and compare it with the last release"
  # A release is server only unless its notes say Apps: ship (release-apps.sh, fails closed); the build needs that AND a
  # changed app since the last release whose upload job succeeded (SHIPPED_JOB). v1.2.35 nearly shipped an unchanged app, 24 Dec 2026.
  changes_job=$(awk '/^jobs:$/ { jobs = 1 } jobs && /^  changes:$/ { inside = 1; next } inside && /^  [a-z][a-z0-9_-]*:$/ { exit } inside { print }' "$file")
  upload_job=$(awk '/^jobs:$/ { jobs = 1 } jobs && /^  release:$/ { inside = 1; next } inside && /^    name: / { sub(/^    name: /, ""); print; exit }' "$file")
  # shellcheck disable=SC2016 # literal text the workflow must hold
  { [[ "$changes_job" == *$'        id: apps\n        run: .github/scripts/release-apps.sh >> "$GITHUB_OUTPUT"\n'* ]] &&
      grep -qxF "      mobile: \${{ steps.apps.outputs.ship == 'true' && steps.changes.outputs.changed == 'true' }}" <<<"$changes_job" &&
      [ -n "$upload_job" ] && grep -qxF "          SHIPPED_JOB: \"$upload_job\"" <<<"$changes_job"; } ||
    store_problem "the changes job does not build only on the release's Apps: ship marker (release-apps.sh, SHIPPED_JOB naming the upload job)"
  grep -qE '^ *(- )?(if|shell|continue-on-error):' <<<"$(awk '/^      - name: Read whether this release ships the apps$/ { inside = 1; print; next } inside && /^      - / { exit } inside { print }' "$file")" &&
    store_problem "the Apps: ship step carries an if: or a shell override, so it could be skipped"
  checkouts=$(grep -cE 'uses: actions/checkout@' "$file")
  # shellcheck disable=SC2016 # literal text the workflow must hold
  gated=$(grep -cxF '          ref: ${{ github.sha }}' "$file")
  [ "$checkouts" -gt 0 ] && [ "$checkouts" -eq "$gated" ] || store_problem "$gated of $checkouts checkouts take the gated release commit"
  grep -q 'continue-on-error' "$file" && store_problem "carries continue-on-error:"
  return 0
}

# No other workflow reaches production: every environment it declares is the literal Sandbox, never an expression.
shopt -s nullglob
others=0
other_environments=0
for file in .github/workflows/*.yml .github/workflows/*.yaml; do
  [ "$file" = "$prod" ] && continue
  others=$((others + 1))
  allowed=Sandbox
  production_names='environment:[[:space:]]*Production|name:[[:space:]]*Production|apparule-website'
  case " $store_workflows " in
    *" $file "*)
      check_store_workflow "$file"
      allowed=Store
      ;;
  esac
  # The phone journey's environment holds the staging test sign-in and nothing that deploys.
  [ "$file" = .github/workflows/mobile-journey.yml ] && allowed=MobileJourney
  if grep -nE "$production_names" "$file" >/dev/null; then
    bad=$((bad + 1))
    echo "$file: names the Production environment or project: $(grep -nE "$production_names" "$file" | head -n 1)"
  fi
  while IFS=: read -r number value; do
    other_environments=$((other_environments + 1))
    if [ "$value" != "$allowed" ]; then
      bad=$((bad + 1))
      echo "$file:$number: environment '$value' is not the literal $allowed"
    fi
  done < <(environments_of "$file")
done

echo "checked $prod ($jobs jobs, $guarded guarded, $environments in Production, $(wc -l <<<"$steps" | tr -d ' ') steps, $from_main of $checkouts checkouts from main, $critical gate, deploy and read-back steps held to no if: or continue-on-error:) and $others other workflows ($other_environments environments), $bad problems; $services_checked services held to a deploy and a required record"
[ "$jobs" -gt 0 ] && [ "$others" -gt 0 ] || { echo "read no production jobs or no other workflows" >&2; exit 1; }
[ "$bad" -eq 0 ] || exit 3
