package service_test

import "testing"

// A country alone is a location: it is what payouts ask for, and a city or
// state still needs one.
func TestProfileLocationCountryAlone(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	g.s.Config.Paystack.SecretKey, g.s.Config.Paystack.APIKey = "", ""
	g.s.Config.OnCloudRun = false
	g.exec(t, `UPDATE account SET profile_location = NULL WHERE id = $1`, ada.AccountID) // no country yet

	if st, page := g.call(t, ada, "GET", "/designer/banks", nil); st != 200 || page["available"] != false || page["country"] != "" {
		t.Fatalf("no country yet: %d %v", st, page)
	}
	if st, out := g.call(t, ada, "PATCH", "/me", map[string]any{"profile_location": map[string]any{"city": "Ikeja", "state": "Lagos", "country": ""}}); st != 422 {
		t.Fatalf("a city with no country: %d %v", st, out)
	}
	st, out := g.call(t, ada, "PATCH", "/me", map[string]any{"profile_location": map[string]any{"city": "", "state": "", "country": "NG"}})
	if st != 200 {
		t.Fatalf("country alone: %d %v", st, out)
	}
	if loc, _ := out["profile_location"].(map[string]any); loc["country"] != "NG" || loc["city"] != "" {
		t.Fatalf("stored location: %v", out["profile_location"])
	}
	if st, page := g.call(t, ada, "GET", "/designer/banks", nil); st != 200 || page["available"] != true || page["country"] != "NG" || len(glueItems(t, page)) == 0 {
		t.Fatalf("payouts after the country: %d %v", st, page)
	}
}
