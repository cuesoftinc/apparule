package service_test

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func TestCountriesAreCountriesOnly(t *testing.T) {
	codes := map[string]bool{}
	for _, c := range service.Countries() {
		codes[c.Code] = true
	}
	for _, code := range []string{"US", "UG", "VI", "NG"} {
		if !codes[code] {
			t.Errorf("%s is missing from the country list", code)
		}
	}
	for _, code := range []string{"UN", "EU", "EZ", "AC", "IC"} {
		if codes[code] {
			t.Errorf("%s is not a country but is listed", code)
		}
	}
}
