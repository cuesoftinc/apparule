package service

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// An ad's "You're in" reason names any country, not only a fixed few.
func TestRegionNameNamesEveryCountry(t *testing.T) {
	for _, c := range []struct {
		region model.AdRegion
		want   string
	}{
		{model.AdRegion{Country: "BR"}, "Brazil"},
		{model.AdRegion{Country: "vn"}, "Vietnam"},
		{model.AdRegion{Country: "GB"}, "the United Kingdom"},
		{model.AdRegion{Country: "GH", City: "Accra"}, "Accra"},
		{model.AdRegion{Country: "ZZ"}, "ZZ"},
	} {
		if got := regionName(c.region); got != c.want {
			t.Errorf("regionName(%+v) = %q, want %q", c.region, got, c.want)
		}
	}
}
