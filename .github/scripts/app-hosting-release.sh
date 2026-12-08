#!/usr/bin/env bash
# Usage: app-hosting-release.sh preflight <project> <production project> <backend>
#        app-hosting-release.sh rollout <project> <production project> <backend> <commit>
#        app-hosting-release.sh verify <project> <backend> <commit>
# preflight: the variables are set, the project is production, the deployer holds every permission the rollout and its
# read-back use (the backend's Developer Connect repository link and read token included), the backend exists and the
# deployer may act as the account it runs as. rollout: starts the App Hosting rollout of <commit>. verify: the newest
# rollout of <commit> SUCCEEDED, its build takes all traffic and the backend's address answers.
set -euo pipefail
mode=${1:-}
shift || true
fail() { echo "::error::$*" >&2; exit 1; }
api_root=${APPHOSTING_API:-https://firebaseapphosting.googleapis.com/v1beta}
crm_root=${RESOURCE_MANAGER_API:-https://cloudresourcemanager.googleapis.com/v1}
iam_root=${IAM_API:-https://iam.googleapis.com/v1}
firebase_tools=firebase-tools@15.32.1
needed='["firebaseapphosting.backends.list","firebaseapphosting.rollouts.create","firebaseapphosting.rollouts.list","firebaseapphosting.builds.get","firebaseapphosting.traffic.get","serviceusage.services.get","developerconnect.gitRepositoryLinks.get","developerconnect.gitRepositoryLinks.fetchReadToken"]'

names() {
  [ -n "$1" ] || fail "the Production environment has no FIREBASE_PROJECT_ID variable (cuesoft-iac apparule stack)"
  [ -n "$3" ] || fail "the Production environment has no FIREBASE_APPHOSTING_BACKEND_ID variable (cuesoft-iac apparule stack)"
  [ -n "$2" ] || fail "no production project named"
  [ "$1" = "$2" ] || fail "FIREBASE_PROJECT_ID '$1' is not the production project '$2'"
}
call() {
  local token
  token=$(timeout 30 gcloud auth print-access-token) || fail "cannot mint an access token"
  printf 'header = "Authorization: Bearer %s"\nheader = "content-type: application/json"\n' "$token" |
    curl --silent --show-error --fail-with-body --retry 3 --retry-all-errors --max-time 30 --config - "$@"
}
backend_of() {
  local list
  list=$(call "$api_root/projects/$1/locations/-/backends") || fail "cannot list the App Hosting backends of $1"
  jq -c --arg b "$2" '[.backends[]? | select(.name | endswith("/backends/" + $b))] | if length == 1 then .[0] else empty end' <<<"$list"
}

case "$mode" in
  preflight)
    [ "$#" -eq 3 ] || fail "usage: app-hosting-release.sh preflight <project> <production project> <backend>"
    names "$1" "$2" "$3"
    granted=$(call --request POST --data "{\"permissions\":$needed}" "$crm_root/projects/$1:testIamPermissions") ||
      fail "cannot test the deployer's permissions on $1"
    missing=$(jq -r --argjson want "$needed" '$want - (.permissions // []) | join(", ")' <<<"$granted")
    [ -z "$missing" ] || fail "the deployer lacks $missing on $1 (cuesoft-iac apparule stack)"
    backend=$(backend_of "$1" "$3")
    [ -n "$backend" ] || fail "$1 has no App Hosting backend $3"
    runtime=$(jq -r '.serviceAccount // empty' <<<"$backend")
    [ -n "$runtime" ] || fail "the App Hosting backend $3 names no account it runs as"
    acts=$(call --request POST --data '{"permissions":["iam.serviceAccounts.actAs"]}' "$iam_root/projects/-/serviceAccounts/$runtime:testIamPermissions") ||
      fail "cannot test the deployer's permissions on $runtime"
    jq -e '(.permissions // []) | index("iam.serviceAccounts.actAs")' >/dev/null <<<"$acts" ||
      fail "the deployer lacks iam.serviceAccounts.actAs on $runtime, the account $3 runs as (cuesoft-iac apparule stack)"
    echo "web: $(jq -r .name <<<"$backend") at https://$(jq -r .uri <<<"$backend"), the deployer may roll it out as $runtime"
    ;;
  rollout)
    [ "$#" -eq 4 ] || fail "usage: app-hosting-release.sh rollout <project> <production project> <backend> <commit>"
    names "$1" "$2" "$3"
    [[ "$4" =~ ^[0-9a-f]{40}$ ]] || fail "commit '$4' is not a full sha"
    set +e
    timeout 1800 npx --yes "$firebase_tools" apphosting:rollouts:create "$3" --project "$1" --git-commit "$4" --force 2>&1 |
      tee rollout.log
    rc=${PIPESTATUS[0]}
    set -e
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
      {
        echo "### Firebase App Hosting rollout"
        echo ""
        if [ "$rc" -eq 0 ]; then echo "- Status: **Succeeded**"; else echo "- Status: **Failed (exit $rc)**"; fi
        echo "- Backend: \`$3\` in \`$1\`"
        echo "- Commit: \`$4\`"
        echo ""
        echo '```'
        tail -n 30 rollout.log
        echo '```'
      } >>"$GITHUB_STEP_SUMMARY"
    fi
    [ "$rc" -eq 0 ] || fail "the App Hosting rollout of $4 on $3 failed (exit $rc)"
    ;;
  verify)
    [ "$#" -eq 3 ] || fail "usage: app-hosting-release.sh verify <project> <backend> <commit>"
    [[ "$3" =~ ^[0-9a-f]{40}$ ]] || fail "commit '$3' is not a full sha"
    backend=$(backend_of "$1" "$2")
    [ -n "$backend" ] || fail "$1 has no App Hosting backend $2"
    name=$(jq -r .name <<<"$backend")
    uri=$(jq -r '.uri // empty' <<<"$backend")
    [ -n "$uri" ] || fail "$name has no address"
    rollouts='{"rollouts":[]}'
    page=""
    for _ in $(seq 1 20); do
      listed=$(call "$api_root/$name/rollouts?pageSize=100${page:+&pageToken=$page}") || fail "cannot list the rollouts of $name"
      rollouts=$(jq -c --argjson more "$listed" '.rollouts += ($more.rollouts // [])' <<<"$rollouts")
      page=$(jq -r '.nextPageToken // empty' <<<"$listed")
      [ -n "$page" ] || break
    done
    rollout=""
    build=""
    while IFS=$'\t' read -r candidate candidate_build; do
      [ -n "$candidate" ] || continue
      hash=$(call "$api_root/$candidate_build" | jq -r '.source.codebase.hash // empty') || fail "cannot read $candidate_build"
      [ "$hash" = "$3" ] || continue
      rollout=$candidate
      build=$candidate_build
      break
    done < <(jq -r '[.rollouts[]?] | sort_by(.createTime) | reverse | .[:10][] | [.name, .build] | @tsv' <<<"$rollouts")
    [ -n "$rollout" ] || fail "no recent rollout of $name builds $3"
    state=$(jq -r --arg r "$rollout" '.rollouts[] | select(.name == $r) | .state' <<<"$rollouts")
    [ "$state" = SUCCEEDED ] || fail "$rollout of $3 is $state, not SUCCEEDED"
    traffic=$(call "$api_root/$name/traffic") || fail "cannot read the traffic of $name"
    serving=$(jq -r --arg b "/builds/${build##*/}" '[.current.splits[]? | select(.build | endswith($b)) | .percent // 0] | add // 0' <<<"$traffic")
    [ "$serving" = 100 ] || fail "$build takes ${serving}% of $name's traffic, not 100%"
    code=$(curl --silent --show-error --fail --location --retry 5 --retry-all-errors --max-time 30 --output /dev/null \
      --write-out '%{http_code}' "https://$uri/") || fail "https://$uri/ does not answer"
    echo "web: $rollout SUCCEEDED on $3, ${build##*/} takes 100% of traffic, https://$uri/ answers $code"
    ;;
  *) fail "usage: app-hosting-release.sh <preflight|rollout|verify> ..." ;;
esac
