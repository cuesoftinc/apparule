package service

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// Every path that queues a post's garment job goes through queueGarment3D or requeueGarment3D, and those ask GarmentEligiblePost first: a
// hidden post, one whose pictures are not ready or one that is not a photo post never gets a job. A new caller of the repository writes
// that skips the question fails here.
func TestEveryPathThatQueuesAGarmentJobAsksWhetherThePostMayHaveOne(t *testing.T) {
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
		lines := strings.Split(string(raw), "\n")
		for i, line := range lines {
			if !strings.Contains(line, "repository.QueueGarment3D(") && !strings.Contains(line, "repository.RequeueGarment3D(") {
				continue
			}
			seen++
			if f != "garment3d.go" {
				t.Errorf("%s:%d queues a garment job outside garment3d.go: use queueGarment3D or requeueGarment3D", f, i+1)
				continue
			}
			from := max(0, i-20)
			if !strings.Contains(strings.Join(lines[from:i], "\n"), "repository.GarmentEligiblePost(") {
				t.Errorf("%s:%d queues a garment job without asking repository.GarmentEligiblePost first", f, i+1)
			}
		}
	}
	if seen != 2 {
		t.Errorf("expected the two repository queue calls, found %d", seen)
	}
}
