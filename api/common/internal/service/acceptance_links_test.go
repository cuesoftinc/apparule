package service

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// Every acceptance box in the vault, request and designer flows names a test
// or an issue, and each test it names exists.
func TestEveryAcceptanceBoxLinksATestOrAnIssue(t *testing.T) {
	boxStart := regexp.MustCompile(`(?m)^- \[[ x]\] `)
	link := regexp.MustCompile("\\[`?([^\\]`]+)`?\\]\\(([^)]+)\\)")
	boxes := 0
	for _, name := range []string{"vault.md", "request.md", "designer.md"} {
		path := filepath.Join(repoRoot, "docs", "flows", name)
		raw, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		doc := string(raw)
		// The checklist is the last run of boxes: from the first box under the
		// acceptance heading to the next heading.
		head := strings.Index(doc, "Acceptance")
		if head < 0 {
			head = strings.Index(doc, "acceptance")
		}
		if head < 0 {
			t.Fatalf("%s: no acceptance section", name)
		}
		section := doc[head:]
		if next := regexp.MustCompile(`(?m)^## `).FindStringIndex(section[1:]); next != nil {
			section = section[:next[0]+1]
		}
		starts := boxStart.FindAllStringIndex(section, -1)
		for n, s := range starts {
			end := len(section)
			if n+1 < len(starts) {
				end = starts[n+1][0]
			}
			box := section[s[0]:end]
			boxes++
			hasTarget := false
			for _, m := range link.FindAllStringSubmatch(box, -1) {
				target := m[2]
				switch {
				case strings.HasPrefix(target, "https://github.com/cuesoftinc/apparule/issues/"):
					hasTarget = true
				case strings.HasSuffix(target, "_test.go"):
					hasTarget = true
					file := filepath.Join(repoRoot, "docs", "flows", target)
					src, err := os.ReadFile(file)
					if err != nil {
						t.Errorf("%s: %q links %s: %v", name, firstLine(box), target, err)
						continue
					}
					if !strings.Contains(string(src), "func "+m[1]+"(") {
						t.Errorf("%s: %q names %s, which %s does not define", name, firstLine(box), m[1], target)
					}
				}
			}
			if !hasTarget {
				t.Errorf("%s: box %q links no test and no issue", name, firstLine(box))
			}
		}
	}
	if boxes != 16 {
		t.Fatalf("read %d acceptance boxes, want 16 (6 vault, 5 request, 5 designer)", boxes)
	}
}

func firstLine(s string) string {
	line, _, _ := strings.Cut(s, "\n")
	return line
}
