package currency

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/contract"
)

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
