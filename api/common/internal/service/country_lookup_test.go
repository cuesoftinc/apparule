package service

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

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

// A profile location without a country is refused, never given one; a name is
// stored as its ISO code.
func TestProfileLocationNeedsAKnownCountry(t *testing.T) {
	for _, loc := range []model.Location{{}, {City: "Ibadan"}, {State: "Oyo", Country: "  "}, {Country: "Atlantis"}} {
		if _, err := cleanProfileLocation(loc); err == nil {
			t.Errorf("cleanProfileLocation(%+v) accepted a location with no known country", loc)
		}
	}
	got, err := cleanProfileLocation(model.Location{City: " Ibadan ", Country: "nigeria"})
	if err != nil || got.Country != "NG" || got.City != "Ibadan" {
		t.Errorf("cleanProfileLocation = %+v, %v; want NG, Ibadan", got, err)
	}
}
