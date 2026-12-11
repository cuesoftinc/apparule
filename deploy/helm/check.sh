#!/bin/sh
# Lints and renders the chart with values.yaml, values-local.yaml and the video sandbox overlay, and proves the uploads sandbox guards. By default the uploads pod
# asks for nothing special (clips answer 503 until the overlay is applied). With values-video-sandbox.yaml
# it renders only with its own user namespace, the Localhost seccomp profile, no
# privilege gain and every capability dropped; anything looser is refused. Run: make check-helm
set -u
here=$(cd "$(dirname "$0")" && pwd)
passed=0
failed=0

ok() { passed=$((passed + 1)); echo "ok   $1"; }
bad() { failed=$((failed + 1)); echo "FAIL $1"; }

renders() { # name, args...
  name=$1; shift
  if helm template apparule "$here" "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; helm template apparule "$here" "$@" 2>&1 | tail -3; fi
}
refuses() { # name, expected message, args...
  name=$1; want=$2; shift 2
  out=$(helm template apparule "$here" "$@" 2>&1)
  case $? in 0) bad "$name (rendered)" ;; *) case $out in *"$want"*) ok "$name" ;; *) bad "$name (wrong error: $out)" ;; esac ;; esac
}

# The chart is versioned with the release: version and appVersion are one X.Y.Z, never older than the newest CHANGELOG release.
chart_version=$(sed -n 's/^version: //p' "$here/Chart.yaml" | tr -d '"')
chart_app=$(sed -n 's/^appVersion: //p' "$here/Chart.yaml" | tr -d '"')
newest=$(sed -n 's/^## \[\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)\].*/\1/p' "$here/../../CHANGELOG.md" | head -n 1)
case $chart_version in [0-9]*.[0-9]*.[0-9]*) ok "the chart version is X.Y.Z" ;; *) bad "the chart version is X.Y.Z (got '$chart_version')" ;; esac
[ "$chart_version" = "$chart_app" ] && ok "version and appVersion agree" || bad "version and appVersion agree ($chart_version, $chart_app)"
if [ -n "$newest" ] && [ "$(printf '%s\n%s\n' "$newest" "$chart_app" | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)" = "$chart_app" ]; then
  ok "the chart is not older than the CHANGELOG release $newest"
else
  bad "the chart ($chart_app) is older than the newest CHANGELOG release '$newest'"
fi

renders "the chart renders"
renders "the chart renders with values.yaml" -f "$here/values.yaml"
renders "the chart renders with values.yaml and values-local.yaml" -f "$here/values.yaml" -f "$here/values-local.yaml"
# --strict turns a warning (an invalid object name, a deprecated field) into a failure.
lints() { # name, args...
  name=$1; shift
  if helm lint --strict "$here" "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; helm lint --strict "$here" "$@" 2>&1 | tail -5; fi
}
lints "helm lint"
lints "helm lint with values.yaml" -f "$here/values.yaml"
lints "helm lint with values.yaml and values-local.yaml" -f "$here/values.yaml" -f "$here/values-local.yaml"
lints "helm lint with the video sandbox" -f "$here/values-video-sandbox.yaml"

overlay="$here/values-video-sandbox.yaml"
renders "the chart renders with the video sandbox" -f "$overlay"

# The local overlay deploys the web app alone: every backend is deleted from the merged values, so nothing else renders.
local=$(helm template apparule "$here" -f "$here/values.yaml" -f "$here/values-local.yaml" 2>&1)
case $local in *"image: cuesoft/apparule-web:"*) ok "the local overlay renders the web app" ;; *) bad "the local overlay renders the web app" ;; esac
case $local in *"apparule-api-"*) bad "the local overlay renders no backend image" ;; *) ok "the local overlay renders no backend image" ;; esac
[ "$(printf '%s\n' "$local" | grep -c '^kind: Deployment')" = 1 ] && ok "the local overlay renders exactly one Deployment" || bad "the local overlay renders exactly one Deployment"

# The default pod: no sandbox settings at all.
pod=$(helm template apparule "$here" -s templates/deployment.yaml 2>&1)
has() { # name, text
  case $pod in *"$2"*) ok "$1" ;; *) bad "$1" ;; esac
}
lacks() {
  case $pod in *"$2"*) bad "$1" ;; *) ok "$1" ;; esac
}
lacks "by default uploads needs no user namespace" "hostUsers"
lacks "by default uploads needs no custom seccomp profile" "Localhost"
lacks "no Unconfined profile by default" "Unconfined"
lacks "no Unmasked /proc by default" "Unmasked"

# The pod with the video sandbox on.
pod=$(helm template apparule "$here" -s templates/deployment.yaml -f "$overlay" 2>&1)
has "uploads gets its own user namespace" "hostUsers: false"
has "uploads runs under the Localhost seccomp profile" "type: Localhost"
has "the profile is the one the chart documents" "localhostProfile: apparule/uploads-bwrap.json"
has "privilege gain is off" "allowPrivilegeEscalation: false"
has "every capability is dropped" "- ALL"
lacks "no Unconfined profile" "Unconfined"
lacks "no Unmasked /proc" "Unmasked"

refuses "refused when the sandbox is asked for without the settings" "needs user namespaces" --set services.uploads.needsUserNamespaces=true
refuses "refused without user namespaces (hostUsers true)" "needs user namespaces" -f "$overlay" --set services.uploads.hostUsers=true
refuses "refused without user namespaces (hostUsers unset)" "needs user namespaces" -f "$overlay" --set services.uploads.hostUsers=null
refuses "refused when privilege gain is allowed" "allowPrivilegeEscalation: false" -f "$overlay" --set services.uploads.containerSecurityContext.allowPrivilegeEscalation=true
refuses "refused when capabilities are kept" "capabilities.drop" -f "$overlay" --set services.uploads.containerSecurityContext.capabilities=null
refuses "refused with an Unconfined seccomp profile" "not allowed" -f "$overlay" --set services.uploads.containerSecurityContext.seccompProfile.type=Unconfined
refuses "refused with an Unmasked /proc" "not allowed" -f "$overlay" --set services.uploads.containerSecurityContext.procMount=Unmasked
refuses "refused with an Unconfined profile even without the sandbox" "not allowed" --set services.uploads.containerSecurityContext.seccompProfile.type=Unconfined

installer=$(helm template apparule "$here" -s templates/seccomp-profile.yaml --set seccomp.install=true 2>&1)
case $installer in *"kind: DaemonSet"*"hostPath"*) ok "the installer renders when asked" ;; *) bad "the installer renders when asked" ;; esac
case $installer in *"pivot_root"*) ok "the installer carries the profile" ;; *) bad "the installer carries the profile" ;; esac
quiet=$(helm template apparule "$here" -s templates/seccomp-profile.yaml 2>&1)
case $quiet in *"could not find template"*|"") ok "no installer by default" ;; *) bad "no installer by default" ;; esac

echo "helm checks: $passed passed, $failed failed"
[ "$((passed + failed))" -gt 0 ] || exit 1
[ "$failed" -eq 0 ] || exit 3
