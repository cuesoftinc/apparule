package repository

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// A query that reads posts for a viewer and checks hidden_at must also apply the replay rule
// (a host-hidden replay, a ticketed show's replay), or read only kinds that are never replays.
// This fails when a new post-visibility query skips both.
func TestEveryPostVisibilityQueryAppliesTheReplayGate(t *testing.T) {
	ok := []string{"replayAccess", "ReplayGate", "host_hidden_at", "kind = 'image'", "kind IN ('image', 'reel')", "kind <> 'replay'",
		"reelVisible", "visiblePost", "postReadable", "readableFor", "SET hidden_at"}
	// Reads of the author's own posts, which hold no viewer to hide a replay from.
	own := map[string]bool{"wholesale_orders.go": true, "press_buyers.go": true}
	files, err := filepath.Glob("*.go")
	if err != nil {
		t.Fatal(err)
	}
	for _, f := range files {
		if strings.HasSuffix(f, "_test.go") || own[f] {
			continue
		}
		raw, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		lines := strings.Split(string(raw), "\n")
		for i, l := range lines {
			if !strings.Contains(l, "hidden_at IS NULL") || !(strings.Contains(l, "p.hidden_at") || strings.Contains(l, "FROM post ")) {
				continue
			}
			end := min(i+4, len(lines))
			window := strings.Join(lines[max(i-2, 0):end], "\n")
			pass := false
			for _, tok := range ok {
				if strings.Contains(window, tok) {
					pass = true
				}
			}
			if !pass {
				t.Errorf("%s:%d reads posts with hidden_at IS NULL and no replay gate: add replayAccess(viewer)", f, i+1)
			}
		}
	}
}
