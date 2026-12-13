package service

import "testing"

// A profile country reads the same whether it was saved as a code, a retired
// alias, an alpha-3 code or an English name.
func TestCountryReadsEveryWayAProfileNamesIt(t *testing.T) {
	for _, name := range []string{"GB", "gb", "UK", "GBR", "United Kingdom", " united kingdom "} {
		if c, ok := country(name); !ok || c.Code != "GB" || c.Currency != "GBP" {
			t.Errorf("country(%q) = %+v %v, want GB in GBP", name, c, ok)
		}
	}
	if c, ok := country("DD"); !ok || c.Code != "DE" || c.Currency != "EUR" {
		t.Errorf("country(DD) = %+v %v, want DE in EUR", c, ok)
	}
	for _, none := range []string{"", "ZZ", "Atlantis"} {
		if c, ok := country(none); ok {
			t.Errorf("country(%q) = %+v, want none", none, c)
		}
	}
}
