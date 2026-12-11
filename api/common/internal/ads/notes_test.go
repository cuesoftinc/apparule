package ads

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestStoreTextDropsThePayPromptAndTheAmount(t *testing.T) {
	for _, tt := range []struct{ kind, text, want string }{
		{"ad_review", ApprovedUnpaid("Adire shirt"), "Adire shirt was approved"},
		{"ad_ended", Refunded("₦8,400", "Ivory Mermaid Promotion"), "Unspent budget was refunded for Ivory Mermaid Promotion"},
		{"ad_ended", Refunded("$12.50", "Spring 2026 of unspent budget was refunded for Lace"), "Unspent budget was refunded for Spring 2026 of unspent budget was refunded for Lace"},
	} {
		got := StoreText(tt.kind, tt.text)
		if got != tt.want {
			t.Fatalf("%s %q = %q, want %q", tt.kind, tt.text, got, tt.want)
		}
		if strings.ContainsAny(got, "₦$") || strings.Contains(got, "Pay") {
			t.Fatalf("%s still names a purchase: %q", tt.kind, got)
		}
	}
	for _, keep := range []struct{ kind, text string }{
		{"ad_review", "Your edit to Adire shirt was approved"},
		{"ad_review", "Adire shirt wasn't approved: it makes a claim that isn't true"},
		{"ad_ended", "Adire shirt ended. Your unspent budget is refunded within 1 business day"},
		{"ad_budget_used", "Adire shirt has used its whole budget"},
		{"quote", "A quote" + PayToStart},
		{"payout", Refunded("₦8,400", "an order")},
	} {
		if got := StoreText(keep.kind, keep.text); got != keep.text {
			t.Fatalf("%s %q became %q", keep.kind, keep.text, got)
		}
	}
}

// promotionSources is every non-test Go file that writes notifications.
func promotionSources(t *testing.T) map[string]string {
	t.Helper()
	out := map[string]string{}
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
			out[f] = string(src)
		}
	}
	if len(out) < 10 {
		t.Fatalf("read %d source files", len(out))
	}
	return out
}
