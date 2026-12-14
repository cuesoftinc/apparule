package service_test

import "testing"

// A rename to an app page's name is refused like a taken name.
func TestRenameToAnAppPageIsRefused(t *testing.T) {
	e := srSetup(t)
	kiki := e.user(t, "kiki")
	for _, name := range []string{"settings", "notifications", "orders", "explore"} {
		r := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{"username": name})
		errBody, _ := r.json(t)["error"].(map[string]any)
		if r.Status != 409 || errBody["code"] != "name_taken" {
			t.Fatalf("rename to %s: %d %s", name, r.Status, r.Raw)
		}
	}
	if r := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{"username": "settings.kiki"}); r.Status != 200 {
		t.Fatalf("a name that only starts with a page name: %d %s", r.Status, r.Raw)
	}
}

// "Use My City for Nearby Recommendations" off: near me keeps the newest
// first instead of ranking by the person's city.
func TestNearbySwitchOffStopsRankingByCity(t *testing.T) {
	g := glueSetup(t)
	viewer := g.person(t, "viewer")
	if st, out := g.call(t, viewer, "PATCH", "/me", map[string]any{"profile_location": map[string]any{"city": "Abuja", "state": "FCT", "country": "NG"}}); st != 200 {
		t.Fatalf("home: %d %v", st, out)
	}
	rank := func() []string {
		st, out := g.call(t, viewer, "GET", "/explore?near_me=true", nil)
		if st != 200 {
			t.Fatalf("explore: %d %v", st, out)
		}
		return glueIDs(glueItems(t, out))
	}
	abuja, ibadan := g.maker(t, "abuja"), g.maker(t, "ibadan")
	g.exec(t, `UPDATE account SET profile_location = jsonb_build_object('city', 'Abuja', 'state', 'FCT', 'country', 'NG') WHERE id = $1`, abuja.AccountID)
	g.exec(t, `UPDATE account SET profile_location = jsonb_build_object('city', 'Ibadan', 'state', 'Oyo', 'country', 'NG') WHERE id = $1`, ibadan.AccountID)
	pAbuja, pIbadan := g.post(t, abuja, "a", 3), g.post(t, ibadan, "b", 1)

	if got := rank(); len(got) < 2 || got[0] != pAbuja {
		t.Fatalf("switch on: %v, want Abuja first", got)
	}
	if st, out := g.call(t, viewer, "PATCH", "/me", map[string]any{"privacy_prefs": map[string]bool{"nearby_recommendations": false}}); st != 200 {
		t.Fatalf("switch off: %d %v", st, out)
	}
	if got := rank(); len(got) < 2 || got[0] != pIbadan {
		t.Fatalf("switch off: %v, want the newest (Ibadan) first", got)
	}
}
