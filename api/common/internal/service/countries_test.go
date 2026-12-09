package service_test

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// GET /countries names each country once, under its current code: a retired
// alias (UK, DD, BU) would be a second, currency-less entry under the same
// name, and a profile naming the country would read as having no currency.
func TestCountriesListEachCountryOnceUnderItsCurrentCode(t *testing.T) {
	list := service.Countries()
	if len(list) < 200 {
		t.Fatalf("%d countries", len(list))
	}
	names, codes := map[string]string{}, map[string]bool{}
	for _, c := range list {
		if prev, ok := names[c.Name]; ok {
			t.Errorf("%s is listed as %s and %s", c.Name, prev, c.Code)
		}
		names[c.Name], codes[c.Code] = c.Code, true
	}
	for _, retired := range []string{"UK", "DD", "BU", "ZR", "FX", "YD"} {
		if codes[retired] {
			t.Errorf("retired code %s is listed", retired)
		}
	}
	for code, want := range map[string]string{"GB": "GBP", "DE": "EUR", "FR": "EUR", "VN": "VND", "MM": "MMK", "JP": "JPY", "NG": "NGN"} {
		found := false
		for _, c := range list {
			if c.Code == code {
				found = c.Currency == want
			}
		}
		if !found {
			t.Errorf("%s is not listed with %s", code, want)
		}
	}
}
