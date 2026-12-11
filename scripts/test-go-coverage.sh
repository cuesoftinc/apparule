#!/usr/bin/env bash
# Builds a throwaway Go module whose tests cover half its statements, and requires check-go-coverage.sh to pass a floor under that,
# fail one over it (exit 3), and refuse a missing or empty input (exit 1). Exit 3 when a case fails, 1 when the harness cannot run.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
check="$root/scripts/check-go-coverage.sh"
[ -x "$check" ] && command -v go >/dev/null || { echo "check-go-coverage.sh and go are required" >&2; exit 1; }
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
failed=0
case_() { # name, want exit, floor
  printf '%s\n' "$3" >"$work/floor.txt"
  "$check" "$work/profile.out" "$work/floor.txt" >"$work/out.txt" 2>&1
  got=$?
  if [ "$got" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1 (exit $got, want $2): $(cat "$work/out.txt")"; failed=$((failed + 1)); fi
}

mkdir -p "$work/m" && cd "$work/m" || exit 1
printf 'module example.com/m\n\ngo 1.22\n' >go.mod
cat >m.go <<'GO'
package m

func Hit() int {
	a := 1
	return a
}

func Miss() int {
	b := 2
	return b
}
GO
cat >m_test.go <<'GO'
package m

import "testing"

func TestHit(t *testing.T) {
	if Hit() != 1 {
		t.Fatal("Hit")
	}
}
GO
go test -coverprofile="$work/profile.out" ./... >/dev/null 2>&1 || { echo "the throwaway module's tests failed" >&2; exit 1; }
# The check runs where the module is, as it does in api/common.
cd "$work/m" || exit 1
case_ "a floor under the coverage passes" 0 40
case_ "a floor over the coverage fails" 3 60
case_ "a comment before the floor is skipped" 0 $'# the floor\n40'
case_ "a floor file with no number is refused" 1 "# only a comment"
: >"$work/empty.out"
printf '40\n' >"$work/floor.txt"
"$check" "$work/empty.out" "$work/floor.txt" >/dev/null 2>&1
[ $? = 1 ] && echo "ok   a profile with no statement is refused" || { echo "FAIL a profile with no statement is refused"; failed=$((failed + 1)); }
"$check" "$work/missing.out" "$work/floor.txt" >/dev/null 2>&1
[ $? = 1 ] && echo "ok   a missing profile is refused" || { echo "FAIL a missing profile is refused"; failed=$((failed + 1)); }
[ "$failed" -eq 0 ] || exit 3
echo "go coverage check: all cases behave"
