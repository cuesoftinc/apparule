package ads

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

func TestWithoutPayPromptDropsOnlyThePayPrompt(t *testing.T) {
	if got := WithoutPayPrompt("ad_review", ApprovedUnpaid("Adire shirt")); got != "Adire shirt was approved" {
		t.Fatalf("approved, unpaid = %q", got)
	}
	for _, keep := range []struct{ kind, text string }{
		{"ad_review", "Your edit to Adire shirt was approved"},
		{"ad_review", "Adire shirt wasn't approved: it makes a claim that isn't true"},
		{"ad_ended", "Adire shirt ended. Your unspent budget is refunded within 1 business day"},
		{"quote", "A quote" + PayToStart},
	} {
		if got := WithoutPayPrompt(keep.kind, keep.text); got != keep.text {
			t.Fatalf("%s %q became %q", keep.kind, keep.text, got)
		}
	}
}

// Every notification that asks to pay for promotion is built from PayToStart,
// so WithoutPayPrompt removes it for a store build; a new pay prompt written
// as its own literal fails here.
func TestNoOtherPromotionNoteAsksToPay(t *testing.T) {
	pay := regexp.MustCompile(`"[^"\n]*\b[Pp]ay (to|now|for)\b[^"\n]*"`)
	var read int
	for _, dir := range []string{"../service", "../localseed", "../sweep"} {
		files, err := filepath.Glob(filepath.Join(dir, "*.go"))
		if err != nil {
			t.Fatal(err)
		}
		for _, f := range files {
			if strings.HasSuffix(f, "_test.go") {
				continue
			}
			src, err := os.ReadFile(f)
			if err != nil {
				t.Fatal(err)
			}
			read++
			if m := pay.FindAllString(string(src), -1); len(m) > 0 {
				t.Errorf("%s asks to pay in its own words: %q", f, m)
			}
		}
	}
	if read < 10 {
		t.Fatalf("read %d source files", read)
	}
}
