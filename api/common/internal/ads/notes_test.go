package ads

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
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

// Every notification that asks to pay for promotion is built from PayToStart,
// so StoreText removes it for a store build; a new pay prompt written as its
// own literal fails here.
func TestNoOtherPromotionNoteAsksToPay(t *testing.T) {
	pay := regexp.MustCompile(`"[^"\n]*\b[Pp]ay (to|now|for)\b[^"\n]*"`)
	for f, src := range promotionSources(t) {
		if m := pay.FindAllString(src, -1); len(m) > 0 {
			t.Errorf("%s asks to pay in its own words: %q", f, m)
		}
	}
}

// An ad notification that names an amount is built from Refunded, so
// StoreText removes the amount for a store build; one that formats an amount
// into its own words fails here.
func TestNoOtherPromotionNoteNamesAnAmount(t *testing.T) {
	amount := regexp.MustCompile(`Kind: "ad_[a-z_]+"[^\n]*\n?[^\n]*Text: fmt\.Sprintf\(`)
	note := regexp.MustCompile(`adNote\([^\n]*"ad_[a-z_]+",\s*fmt\.Sprintf\("[^"]*%s[^"]*", [^\n]*(shown|adMoney|Amount|Minor)`)
	for f, src := range promotionSources(t) {
		if m := amount.FindAllString(src, -1); len(m) > 0 {
			t.Errorf("%s words an ad amount itself: %q", f, m)
		}
		if m := note.FindAllString(src, -1); len(m) > 0 {
			t.Errorf("%s words an ad amount itself: %q", f, m)
		}
	}
}

// A store build reads the notification in the language it was written in without the prompt to pay or the amount.
func TestStoreTextDropsThePayPromptAndTheAmountInEveryLanguage(t *testing.T) {
	for _, lang := range i18n.Languages {
		if got, want := StoreText("ad_review", ApprovedUnpaidIn(lang, "Adire shirt")), i18n.T(lang, "n.ad_approved_name", "name", "Adire shirt"); got != want {
			t.Errorf("%s approval = %q, want %q", lang, got, want)
		}
		if got, want := StoreText("ad_ended", RefundedIn(lang, "₦8,400", "Ivory")), i18n.T(lang, "n.ad_refunded_store", "name", "Ivory"); got != want {
			t.Errorf("%s refund = %q, want %q", lang, got, want)
		}
		if got := StoreText("ad_ended", RefundedIn(lang, "₦8,400", "Ivory")); strings.Contains(got, "₦") {
			t.Errorf("%s refund still names the amount: %q", lang, got)
		}
	}
}
