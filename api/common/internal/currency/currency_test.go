package currency

import (
	"math"
	"testing"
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
		{5, "USD", nil, "$0.05"}, {0, "GBP", nil, "£0"}, {-8_500, "GBP", nil, "-£85"},
		{185_000, "XOF", nil, "CFA 185,000"}, {420_000, "JPY", nil, "¥420,000"}, {950_000, "KRW", nil, "₩950,000"},
		{65_000, "GHS", nil, "GH₵650"}, {1_200_000, "KES", nil, "KSh 12,000"}, {45_000, "AED", nil, "AED 450"},
		{450_000, "ZAR", nil, "R 4,500"}, {8_500, "usd", nil, "$85"},
		{8_500, "USD", []Option{Disambiguated()}, "US$85"}, {8_500, "CAD", []Option{Disambiguated()}, "CA$85"},
		{8_500, "AUD", []Option{Disambiguated()}, "A$85"}, {8_500, "CAD", nil, "$85"}, {420_000, "JPY", []Option{Disambiguated()}, "JP¥420,000"},
		{8_500, "GBP", []Option{Disambiguated()}, "£85"}, {math.MinInt64, "NGN", nil, "-₦92,233,720,368,547,758.08"},
		{8_500, "XYZ", nil, "XYZ 85"},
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

func TestTable(t *testing.T) {
	codes := Codes()
	if len(codes) != 13 {
		t.Fatalf("%d currencies in the table, want 13", len(codes))
	}
	for _, c := range codes {
		if Symbol(c) == "" || Symbol(c, Disambiguated()) == "" || Exponent(c) < 0 || Exponent(c) > 2 {
			t.Errorf("%s has no symbol or a bad exponent", c)
		}
	}
	if Symbol("USD") != "$" || Symbol("NGN") != "₦" {
		t.Error("a dollar is $ alone and the naira is ₦")
	}
}
