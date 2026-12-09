package service_test

import "testing"

func TestTheBodyLookIsSavedOnTheProfileAndReadBack(t *testing.T) {
	s := socialSetup(t)
	ada := s.shopper(t, "bodylook")
	read := func() map[string]any {
		t.Helper()
		r := s.call(t, ada, "GET", "/me/body", nil)
		if r.Status != 200 {
			t.Fatalf("body %d %s", r.Status, r.Body)
		}
		return r.json(t)
	}
	if got := read(); got["sex"] != "neutral" || got["look"].(map[string]any)["hair"] != "crop" {
		t.Fatalf("a customer with no template gets the neutral body: %v", got)
	}
	if r := s.call(t, ada, "PATCH", "/me", map[string]any{"measurement_template": "men"}); r.Status != 200 {
		t.Fatalf("template %d %s", r.Status, r.Body)
	}
	got := read()
	look := got["look"].(map[string]any)
	if got["sex"] != "men" || look["hair"] != "low_cut" || look["skin_tone_chosen"] != false {
		t.Fatalf("a man gets a man's body and a low cut: %v", got)
	}
	if r := s.call(t, ada, "PUT", "/me/body/look", map[string]any{"hair": "fade", "hair_colour": "dark_brown", "skin_tone": "deep"}); r.Status != 200 {
		t.Fatalf("put %d %s", r.Status, r.Body)
	}
	look = read()["look"].(map[string]any)
	if look["hair"] != "fade" || look["hair_colour"] != "dark_brown" || look["skin_tone"] != "deep" || look["skin_tone_chosen"] != true {
		t.Fatalf("the choices were not kept: %v", look)
	}
	if r := s.call(t, ada, "PUT", "/me/body/look", map[string]any{"hair": "hijab"}); r.Status != 200 {
		t.Fatalf("wrap %d %s", r.Status, r.Body)
	}
	look = read()["look"].(map[string]any)
	if look["hair"] != "hijab" || look["hair_colour"] != "ivory" || look["skin_tone"] != "deep" {
		t.Fatalf("a wrap takes its own fabric and the tone stays: %v", look)
	}
	for _, bad := range []map[string]any{{"hair": "mohawk"}, {"skin_tone": "orange"}, {"hair_colour": "green"}} {
		if r := s.call(t, ada, "PUT", "/me/body/look", bad); r.Status != 422 {
			t.Fatalf("%v: %d %s", bad, r.Status, r.Body)
		}
	}
	if got := s.text(t, `SELECT body_hair || '/' || body_skin_tone FROM customer WHERE account_id = $1 AND kind = 'self'`, ada.AccountID); got != "hijab/deep" {
		t.Fatalf("row %q", got)
	}
}
