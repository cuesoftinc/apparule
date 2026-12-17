#!/usr/bin/env bash
# Runs is-version-bump.sh against fixture diffs: a pure bump and a CHANGELOG-only change answer yes; a bump plus a lock file
# dependency change, plus a code file, plus a non-version line, an empty diff or a rename answer no.
# Exit 3 when a case fails, 1 when the harness itself cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
script="$root/scripts/is-version-bump.sh"
[ -x "$script" ] || { echo "missing $script" >&2; exit 1; }
passed=0
failed=0

# file <path> <old> <new>...: a one-hunk diff of a file, each pair of arguments a removed and an added line.
file() {
  local path=$1; shift
  printf 'diff --git a/%s b/%s\nindex 1111111..2222222 100644\n--- a/%s\n+++ b/%s\n@@ -1,3 +1,3 @@\n' "$path" "$path" "$path" "$path"
  while [ "$#" -gt 1 ]; do printf -- '-%s\n+%s\n' "$1" "$2"; shift 2; done
}
bump() {
  file api/realtime/package.json '  "version": "1.2.23",' '  "version": "1.2.24",'
  file api/realtime/package-lock.json '  "version": "1.2.23",' '  "version": "1.2.24",' '      "version": "1.2.23",' '      "version": "1.2.24",'
  file web/package.json '  "version": "1.2.23",' '  "version": "1.2.24"'
  file deploy/helm/Chart.yaml 'version: 1.2.23' 'version: 1.2.24' 'appVersion: "1.2.23"' 'appVersion: "1.2.24"'
  file mobile/flutter/pubspec.yaml 'version: 1.2.23+123' 'version: 1.2.24+124'
  file api/segmentation/pyproject.toml 'version = "1.2.23"' 'version = "1.2.24"'
  file CHANGELOG.md '## v1.2.23' '## v1.2.24'
}
case_() {
  local name=$1 want=$2 status
  "$script" <"$work" >/dev/null 2>"$work.err"; status=$?
  if [ "$status" -eq "$want" ]; then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name: exit $status (want $want)"; sed 's/^/     /' "$work.err"
  fi
}
work=$(mktemp) || exit 1
trap 'rm -f "$work" "$work.err"' EXIT

bump >"$work"; case_ "pure bump is a bump" 0
file CHANGELOG.md '## v1.2.23' '## v1.2.24' >"$work"; case_ "CHANGELOG-only change is a bump" 0
{ bump; file api/realtime/package-lock.json '      "version": "4.17.20",' '      "version": "4.17.21",' '      "integrity": "sha512-aaa",' '      "integrity": "sha512-bbb",'; } >"$work"
case_ "bump plus a lock file dependency change is not" 1
{ bump; file api/realtime/src/index.ts 'const a = 1;' 'const a = 2;'; } >"$work"; case_ "bump plus a code file is not" 1
{ bump; file api/realtime/package.json '    "express": "^4.0.0",' '    "express": "^5.0.0",'; } >"$work"; case_ "bump plus a dependency in package.json is not" 1
{ bump; file deploy/helm/Chart.yaml '  version: ^1.0.0' '  version: ^2.0.0'; } >"$work"; case_ "bump plus an indented chart dependency version is not" 1
{ bump; file web/package.json '    "test": "vitest"' '    "test": "vitest run"'; } >"$work"; case_ "bump plus a script change is not" 1
{ bump; file .github/workflows/build-and-test.yml 'a' 'b'; } >"$work"; case_ "bump plus a workflow is not" 1
file web/package.json '  "version": "1.2.23",' '  "version": "not-a-version",' >"$work"; case_ "a version line that is not a version is not" 1
printf 'diff --git a/web/package.json b/web/package.json\nBinary files a/web/package.json and b/web/package.json differ\n' >"$work"; case_ "a binary change is not" 1
printf 'diff --git a/web/old.json b/web/package.json\nsimilarity index 90%%\nrename from web/old.json\nrename to web/package.json\n' >"$work"; case_ "a rename from another file is not" 1
printf 'diff --git a/web/package.json b/web/package.json\nnew file mode 100644\n' >"$work"; case_ "a new package.json is not" 1
: >"$work"; case_ "an empty diff is not" 1

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ] || exit 3
