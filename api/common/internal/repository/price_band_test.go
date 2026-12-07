package repository

import (
	"strings"
	"testing"
)

// A price band is read in the currency it names and compares only posts
// priced in it; a band with no currency, or one with no bands, assumes none.
func TestPriceBandReadsItsOwnCurrency(t *testing.T) {
	for _, c := range []struct {
		band, currency string
		want           []any
	}{
		{"budget", "NGN", []any{"NGN", int64(2_500_000)}},
		{"mid", "USD", []any{"USD", int64(50_000), int64(150_000)}},
		{"premium", "GBP", []any{"GBP", int64(120_000)}},
		{"budget", "EUR", []any{"EUR", int64(100_000)}},
		{"mid", "GHS", []any{"GHS", int64(150_000), int64(500_000)}},
	} {
		cond, args := priceBandCondition(c.band, c.currency)
		if !strings.HasPrefix(cond, "p.currency = ? AND ") || strings.Count(cond, "?") != len(args) {
			t.Fatalf("%s %s: %q %v", c.band, c.currency, cond, args)
		}
		if len(args) != len(c.want) {
			t.Fatalf("%s %s: args %v, want %v", c.band, c.currency, args, c.want)
		}
		for i := range args {
			if args[i] != c.want[i] {
				t.Fatalf("%s %s: args %v, want %v", c.band, c.currency, args, c.want)
			}
		}
		if strings.Contains(cond, "'") {
			t.Fatalf("%s %s: a literal in the condition: %q", c.band, c.currency, cond)
		}
	}
	for _, c := range [][2]string{{"budget", ""}, {"budget", "JPY"}, {"", "NGN"}, {"cheap", "NGN"}} {
		if cond, args := priceBandCondition(c[0], c[1]); cond != "" || args != nil {
			t.Fatalf("%v: %q %v, want no filter", c, cond, args)
		}
	}
}
