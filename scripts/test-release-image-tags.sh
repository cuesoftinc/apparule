#!/usr/bin/env bash
# Runs .github/scripts/tag-release-images.sh against a stub docker holding a fake registry.
# Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
tagger="$root/.github/scripts/tag-release-images.sh"
[ -x "$tagger" ] || { echo "missing $tagger" >&2; exit 1; }
command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
D1=sha256:$(printf 'a%.0s' {1..64})
D2=sha256:$(printf 'b%.0s' {1..64})
export STATE="$work/state"
mkdir -p "$work/bin" "$STATE"
# docker: a registry held in $STATE/registry as "<ref> <digest>" lines; create adds the tag with the source's digest.
cat >"$work/bin/docker" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STATE/docker.calls"
[ "$1 $2" = "buildx imagetools" ] || exit 2
op=$3
shift 3
case "$op" in
  create)
    [ ! -f "$STATE/create.fails" ] || { echo "push failed" >&2; exit 1; }
    printf '%s %s\n' "$2" "${3#*@}" >>"$STATE/registry"
    ;;
  inspect)
    digest=$(awk -v r="$1" '$1 == r { d = $2 } END { print d }' "$STATE/registry" 2>/dev/null)
    [ -n "$digest" ] || { echo "$1: not found" >&2; exit 1; }
    printf '{"digest":"%s"}\n' "$digest"
    ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$work/bin/docker"
export PATH="$work/bin:$PATH"

passed=0
failed=0
reset() { rm -f "$STATE"/*; : >"$STATE/registry"; }
run() { "$tagger" "$@" >"$STATE/out" 2>&1; echo $?; }
check() { # name, want, got
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); echo "ok   $1"; else failed=$((failed + 1)); echo "FAIL $1 (want $2, got $3): $(tr '\n' ' ' <"$STATE/out")"; fi
}
holds() { grep -q "^$1 $2\$" "$STATE/registry"; }

reset
check "a service digest is tagged with the version" 0 "$(run v1.2.3 common=$D1)"
holds docker.io/cuesoft/apparule-api-common:1.2.3 "$D1" && check "the tag holds the digest" 0 0 || check "the tag holds the digest" 0 1

reset
check "web is tagged on the web image" 0 "$(run v1.2.3 web=$D1)"
holds docker.io/cuesoft/apparule-web:1.2.3 "$D1" && check "the web tag holds the digest" 0 0 || check "the web tag holds the digest" 0 1

reset
check "live-provider alone has nothing to tag" 1 "$(run v1.2.3 live-provider=$D1)"
reset
run v1.2.3 common=$D1 live-provider=$D1 >/dev/null
check "live-provider gets no tag of its own" 0 "$(grep -c live-provider "$STATE/registry")"

reset
echo "docker.io/cuesoft/apparule-api-common:1.2.3 $D1" >>"$STATE/registry"
check "a tag already holding the digest is left alone" 0 "$(run v1.2.3 common=$D1)"
check "no copy ran for it" 0 "$(grep -c ' create ' "$STATE/docker.calls")"

reset
echo "docker.io/cuesoft/apparule-api-common:1.2.3 $D2" >>"$STATE/registry"
check "a tag holding another digest refuses" 1 "$(run v1.2.3 common=$D1)"

reset
: >"$STATE/create.fails"
check "a failed copy refuses" 1 "$(run v1.2.3 common=$D1)"

reset
check "a tag that is not vX.Y.Z refuses" 1 "$(run 1.2.3 common=$D1)"
check "a prerelease tag refuses" 1 "$(run v1.2.3-rc1 common=$D1)"
check "a malformed digest refuses" 1 "$(run v1.2.3 common=sha256:abc)"
check "no digests refuses" 1 "$(run v1.2.3)"

echo "ran $((passed + failed)) release image tag cases, $failed failed"
[ "$failed" -eq 0 ] || exit 3
