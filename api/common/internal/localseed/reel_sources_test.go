package localseed

import (
	"encoding/json"
	"os"
	"strings"
	"testing"
)

type reelSource struct {
	Key         string  `json:"key"`
	Origin      string  `json:"origin"`
	Title       string  `json:"title"`
	PageURL     string  `json:"page_url"`
	DownloadURL string  `json:"download_url"`
	Author      string  `json:"author"`
	Licence     string  `json:"licence"`
	LicenceURL  string  `json:"licence_url"`
	Checked     string  `json:"checked"`
	Downloaded  string  `json:"downloaded"`
	StartS      float64 `json:"start_s"`
	LengthS     float64 `json:"length_s"`
}

// Every Reel of the spec has a recorded source, and every downloaded clip a free licence that allows commercial use.
func TestReelSourcesCoverTheSpec(t *testing.T) {
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	raw, err := os.ReadFile("reel_sources.json")
	if err != nil {
		t.Fatal(err)
	}
	var m struct {
		LocalUse string       `json:"local_use"`
		Clips    []reelSource `json:"clips"`
	}
	if err := json.Unmarshal(raw, &m); err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(m.LocalUse, "LOCAL SEED ONLY, NEVER SHIPPED") {
		t.Fatalf("the manifest header must say the footage is local seed only: %q", m.LocalUse)
	}
	by := map[string]reelSource{}
	for _, c := range m.Clips {
		if by[c.Key].Key != "" {
			t.Fatalf("%s is listed twice", c.Key)
		}
		by[c.Key] = c
	}
	downloaded := 0
	for _, r := range spec.Reels {
		c, ok := by[r.Key]
		if !ok {
			t.Fatalf("reel %s has no source entry", r.Key)
		}
		delete(by, r.Key)
		if c.DownloadURL == "" {
			continue
		}
		downloaded++
		if c.Origin == "" || c.Author == "" || c.Title == "" || !strings.HasPrefix(c.PageURL, "https://") || !strings.HasPrefix(c.DownloadURL, "https://") || !strings.HasPrefix(c.LicenceURL, "https://") {
			t.Errorf("%s: source, author, title, page or licence link missing", r.Key)
		}
		if c.Checked == "" || c.Downloaded == "" {
			t.Errorf("%s: checked or download date missing", r.Key)
		}
		if c.Licence != "Mixkit Stock Video Free License" {
			t.Errorf("%s: licence %q is not one that allows commercial use without attribution", r.Key, c.Licence)
		}
		if c.LengthS <= 0 || c.LengthS > 20 {
			t.Errorf("%s: cut of %v s is outside the 20 s cap (C64)", r.Key, c.LengthS)
		}
	}
	for k := range by {
		t.Errorf("source entry %s has no Reel in the spec", k)
	}
	if downloaded < 20 {
		t.Errorf("%d stock clips, want at least 20", downloaded)
	}
}
