package repository

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

var suspendedFilter = regexp.MustCompile(`\b([a-z]+)\.suspended_at IS (NOT )?NULL`)

// selfChecks read the caller's own account, never someone else's, so a held
// account there is refused by the route hold, not hidden.
var selfChecks = map[string]bool{
	"ads.go: age_band, profile_location, suspended_at IS NOT NULL": true,
	"live.go: a.suspended_at IS NOT NULL, a.is_staff":              true,
}

// Every query that hides a suspended account from others hides a held one
// (13 to 17, no parent's approval) with it: nothing of a held account is
// shown to anyone. A new filter that forgets parent_held fails here.
func TestEveryVisibilityFilterHidesHeldAccounts(t *testing.T) {
	files, err := filepath.Glob("*.go")
	if err != nil {
		t.Fatal(err)
	}
	seen := 0
	for _, f := range files {
		if strings.HasSuffix(f, "_test.go") {
			continue
		}
		raw, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		src := string(raw)
		for _, m := range suspendedFilter.FindAllStringSubmatchIndex(src, -1) {
			alias, not := src[m[2]:m[3]], m[4] >= 0
			rest := src[m[1]:min(len(src), m[1]+40)]
			before := src[max(0, m[0]-40):m[0]]
			line := strings.Count(src[:m[0]], "\n") + 1
			if self(f, src, m[0], m[1]) {
				continue
			}
			seen++
			switch {
			case !not && !strings.HasPrefix(rest, " AND "+alias+".parent_held IS NOT TRUE"):
				t.Errorf("%s:%d hides a suspended account but not a held one: %q", f, line, src[m[0]:m[1]]+rest)
			case not && !strings.HasPrefix(rest, " OR "+alias+".parent_held IS TRUE"):
				t.Errorf("%s:%d flags a suspended account but not a held one: %q", f, line, before+src[m[0]:m[1]]+rest)
			}
		}
	}
	if seen < 30 {
		t.Fatalf("only %d visibility filters were read", seen)
	}
}

func self(file, src string, start, end int) bool {
	for k := range selfChecks {
		f, frag, _ := strings.Cut(k, ": ")
		if f != file {
			continue
		}
		lo, hi := max(0, start-60), min(len(src), end+60)
		if strings.Contains(src[lo:hi], frag) {
			return true
		}
	}
	return false
}
