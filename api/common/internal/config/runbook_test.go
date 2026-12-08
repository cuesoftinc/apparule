package config

import (
	"os"
	"regexp"
	"strings"
	"testing"
)

func readRunbook(t *testing.T) (whole, settings string) {
	t.Helper()
	raw, err := os.ReadFile("../../../../docs/deploy-runbook.md")
	if err != nil {
		t.Fatal(err)
	}
	whole = string(raw)
	i := strings.Index(whole, "\n## 6. Configuration")
	j := strings.Index(whole, "\n## 7. ")
	if i < 0 || j < i {
		t.Fatal("docs/deploy-runbook.md lost its §6 Configuration section")
	}
	return whole, whole[i:j]
}

var settingName = regexp.MustCompile("`([A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+)(?:=[^`]*)?`")

// Every setting a runbook step sends to §6 is a row of the §6 table.
func TestRunbookPointersToSection6Land(t *testing.T) {
	whole, settings := readRunbook(t)
	block := regexp.MustCompile(`(?m)^\s*$|^\s*(?:\d+\.|-) `)
	starts := append(block.FindAllStringIndex(whole, -1), []int{len(whole), len(whole)})
	pointers := 0
	for k := 0; k+1 < len(starts); k++ {
		text := whole[starts[k][0]:starts[k+1][0]]
		if !strings.Contains(text, "§6") || strings.Contains(settings, text) {
			continue
		}
		for _, m := range settingName.FindAllStringSubmatch(text, -1) {
			pointers++
			if !strings.Contains(settings, "`"+m[1]) {
				t.Errorf("a runbook step sends %s to §6, which does not list it: %q", m[1], strings.TrimSpace(text))
			}
		}
	}
	if pointers == 0 {
		t.Fatal("no setting was found in a step that points at §6")
	}
}

// Every Apple setting common reads in a deployment is a §6 row.
func TestRunbookListsEveryAppleSetting(t *testing.T) {
	_, settings := readRunbook(t)
	src, err := os.ReadFile("config.go")
	if err != nil {
		t.Fatal(err)
	}
	read := regexp.MustCompile(`Getenv\("(APPLE_[A-Z_]+)"\)`).FindAllStringSubmatch(string(src), -1)
	n := 0
	for _, m := range read {
		if m[1] == "APPLE_AUTH_BASE_URL" { // the local test Apple only (setup.md, make apple-issuer)
			continue
		}
		n++
		if !strings.Contains(settings, "`"+m[1]+"`") {
			t.Errorf("common reads %s, but the runbook's §6 table does not list it", m[1])
		}
	}
	if n < 6 {
		t.Fatalf("read %d Apple settings from config.go, want the six a deployment sets", n)
	}
}
