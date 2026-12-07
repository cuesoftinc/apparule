package currency

import (
	"encoding/json"
	"math"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/contract"
)

func TestFormat(t *testing.T) {
	for _, c := range []struct {
		minor int64
		code  string
		opts  []Option
		want  string
	}{
		{245_000_000, "NGN", nil, "₦2,450,000"}, {4_500_000, "NGN", nil, "₦45,000"}, {8_500, "USD", nil, "$85"},
		{8_500, "GBP", nil, "£85"}, {12_000, "EUR", nil, "€120"}, {4_250, "GBP", nil, "£42.50"}, {145_050, "EUR", nil, "€1,450.50"},
		{5, "USD", nil, "$0.05"}, {0, "GBP", nil, "£0"}, {-8_500, "GBP", nil, "−£85"},
		{8_550, "XOF", nil, "F CFA 8,550"}, {420_000, "JPY", nil, "¥420,000"}, {950_000, "KRW", nil, "₩950,000"},
		{65_000, "GHS", nil, "GH₵650"}, {1_200_000, "KES", nil, "Ksh 12,000"}, {45_000, "AED", nil, "AED 450"},
		{450_000, "ZAR", nil, "R 4,500"}, {8_500, "usd", nil, "$85"}, {8_500, " gbp ", nil, "£85"},
		{8_500, "USD", []Option{Disambiguated()}, "US$85"}, {8_500, "CAD", []Option{Disambiguated()}, "CA$85"},
		{8_500, "AUD", []Option{Disambiguated()}, "A$85"}, {8_500, "CAD", nil, "$85"}, {420_000, "JPY", []Option{Disambiguated()}, "JP¥420,000"},
		{8_500, "GBP", []Option{Disambiguated()}, "£85"}, {math.MinInt64, "NGN", nil, "−₦92,233,720,368,547,758.08"},
		{8_500, "XYZ", nil, "XYZ 85"}, {1_500, "KWD", nil, "KWD 1.500"},
	} {
		if got := Format(c.minor, c.code, c.opts...); got != c.want {
			t.Errorf("Format(%d, %s): %q, want %q", c.minor, c.code, got, c.want)
		}
	}
}

func TestClash(t *testing.T) {
	for _, c := range []struct {
		codes []string
		want  bool
	}{
		{[]string{"USD", "CAD"}, true}, {[]string{"USD", "USD"}, false}, {[]string{"USD", "GBP", "EUR"}, false},
		{[]string{"AUD", "usd", "NGN"}, true}, {[]string{"JPY"}, false}, {nil, false},
	} {
		if got := Clash(c.codes...); got != c.want {
			t.Errorf("Clash(%v) = %v, want %v", c.codes, got, c.want)
		}
	}
}

// canonical reads the shared table the way the other platforms' parity tests do.
func canonical(t *testing.T) []struct {
	Code, Symbol, Disambiguated, SymbolSource string
	Exponent                                  int
} {
	t.Helper()
	raw, err := contract.Currency.ReadFile("currency/currencies.json")
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Currencies []struct {
			Code, Symbol, Disambiguated, SymbolSource string
			Exponent                                  int
		} `json:"currencies"`
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	return doc.Currencies
}

// TestTableParity fails when the Go table drifts from the canonical file, and
// holds the rules the generator enforces for the other platforms.
func TestTableParity(t *testing.T) {
	rows := canonical(t)
	if len(rows) < 50 || len(rows) != len(Codes()) {
		t.Fatalf("%d rows in the canonical table, %d in the Go table", len(rows), len(Codes()))
	}
	need := strings.Fields("NGN GHS KES ZAR XOF USD CAD AUD GBP EUR AED KRW JPY CHF SAR CNY INR EGP")
	bySymbol := map[string][]string{}
	for _, r := range rows {
		if got := Symbol(r.Code); got != r.Symbol {
			t.Errorf("%s: Symbol %q, canonical %q", r.Code, got, r.Symbol)
		}
		if got := Symbol(r.Code, Disambiguated()); got != r.Disambiguated {
			t.Errorf("%s: disambiguated %q, canonical %q", r.Code, got, r.Disambiguated)
		}
		if got := Exponent(r.Code); got != r.Exponent {
			t.Errorf("%s: exponent %d, canonical %d", r.Code, got, r.Exponent)
		}
		if (r.SymbolSource == "code") != (r.Symbol == r.Code) {
			t.Errorf("%s: symbolSource %q disagrees with the symbol %q", r.Code, r.SymbolSource, r.Symbol)
		}
		bySymbol[r.Symbol] = append(bySymbol[r.Symbol], r.Disambiguated)
	}
	for symbol, forms := range bySymbol {
		seen := map[string]bool{}
		for _, f := range forms {
			if len(forms) > 1 && seen[f] {
				t.Errorf("symbol %q: disambiguated forms %v are not distinct", symbol, forms)
			}
			seen[f] = true
		}
	}
	for _, c := range need {
		if !Known(c) {
			t.Errorf("%s is not in the table", c)
		}
	}
	if Symbol("USD") != "$" || Symbol("NGN") != "₦" {
		t.Error("a dollar is $ alone and the naira is ₦")
	}
}

// TestGolden runs the cases every platform's formatter is checked against.
func TestGolden(t *testing.T) {
	raw, err := contract.Currency.ReadFile("currency/golden.json")
	if err != nil {
		t.Fatal(err)
	}
	var golden struct {
		Format []struct {
			Minor        int64  `json:"minor"`
			Currency     string `json:"currency"`
			Disambiguate bool   `json:"disambiguate"`
			Want         string `json:"want"`
		} `json:"format"`
		Clash []struct {
			Currencies []string `json:"currencies"`
			Want       bool     `json:"want"`
		} `json:"clash"`
	}
	if err := json.Unmarshal(raw, &golden); err != nil {
		t.Fatal(err)
	}
	if len(golden.Format) < 300 || len(golden.Clash) < 10 {
		t.Fatalf("read %d format and %d clash cases", len(golden.Format), len(golden.Clash))
	}
	for _, c := range golden.Format {
		var opts []Option
		if c.Disambiguate {
			opts = append(opts, Disambiguated())
		}
		if got := Format(c.Minor, c.Currency, opts...); got != c.Want {
			t.Errorf("Format(%d, %q, disambiguate=%v) = %q, want %q", c.Minor, c.Currency, c.Disambiguate, got, c.Want)
		}
	}
	for _, c := range golden.Clash {
		if got := Clash(c.Currencies...); got != c.Want {
			t.Errorf("Clash(%v) = %v, want %v", c.Currencies, got, c.Want)
		}
	}
	t.Logf("golden: %d format cases, %d clash cases", len(golden.Format), len(golden.Clash))
}
