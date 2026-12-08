package service_test

import (
	"strings"
	"testing"
	"unicode/utf8"
)

// Edit Profile saves what the person's profile, posts and search show: a
// designer's name and bio live on the designer profile.
func TestEditProfileReachesTheDesignerProfile(t *testing.T) {
	e := srSetup(t)
	amara, kiki := e.designer(t, "amara"), e.user(t, "kiki")

	me := e.call(t, amara, "GET", "/api/v1/me", nil).json(t)
	if me["display_name"] != "amara Atelier" {
		t.Fatalf("a designer's form opens on %q, not the name their profile shows", me["display_name"])
	}

	name := "Àmàrà Ọláyínká Adébáyọ̀ Atelier, Ìbàdàn Studio"
	if n := utf8.RuneCountInString(name); n > 60 || len(name) <= 60 {
		t.Fatalf("the name must be at most 60 characters and over 60 bytes: %d characters, %d bytes", n, len(name))
	}
	bio := "Bridal and aṣọ-òkè, cut to your measurements."
	if r := e.call(t, amara, "PATCH", "/api/v1/me", map[string]any{"display_name": name, "bio": bio}); r.Status != 200 {
		t.Fatalf("save: %d %s", r.Status, r.Raw)
	}
	me = e.call(t, amara, "GET", "/api/v1/me", nil).json(t)
	if me["display_name"] != name || me["bio"] != bio {
		t.Fatalf("the form reads back %q / %q", me["display_name"], me["bio"])
	}
	designer := func(username string) map[string]any {
		t.Helper()
		r := e.call(t, kiki, "GET", "/api/v1/profiles/"+username, nil)
		if r.Status != 200 {
			t.Fatalf("profile %s: %d %s", username, r.Status, r.Raw)
		}
		d, _ := r.json(t)["designer"].(map[string]any)
		if d == nil {
			t.Fatalf("profile %s is not a designer's: %s", username, r.Raw)
		}
		return d
	}
	if d := designer("amara"); d["display_name"] != name || d["bio"] != bio {
		t.Fatalf("the profile still shows %q / %q", d["display_name"], d["bio"])
	}

	// A rename keeps the session and the designer name, and the old name is free of the profile.
	if r := e.call(t, amara, "PATCH", "/api/v1/me", map[string]any{"display_name": name, "username": "amara.studio"}); r.Status != 200 {
		t.Fatalf("rename: %d %s", r.Status, r.Raw)
	}
	if me := e.call(t, amara, "GET", "/api/v1/me", nil); me.Status != 200 || me.json(t)["username"] != "amara.studio" {
		t.Fatalf("after a rename /me reads %d %s", me.Status, me.Raw)
	}
	if d := designer("amara.studio"); d["display_name"] != name {
		t.Fatalf("after a rename the profile shows %q", d["display_name"])
	}
	if r := e.call(t, kiki, "GET", "/api/v1/profiles/amara", nil); r.Status != 404 {
		t.Fatalf("the old username still answers: %d", r.Status)
	}

	// A regular account keeps its name and bio on the account.
	if r := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{"display_name": "Kiki A.", "bio": "Lagos to London."}); r.Status != 200 {
		t.Fatalf("regular save: %d %s", r.Status, r.Raw)
	}
	acc, _ := e.call(t, amara, "GET", "/api/v1/profiles/kiki", nil).json(t)["account"].(map[string]any)
	if acc == nil || acc["display_name"] != "Kiki A." || acc["bio"] != "Lagos to London." {
		t.Fatalf("a regular profile shows %v", acc)
	}
	if long := strings.Repeat("é", 61); e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{"display_name": long}).Status != 422 {
		t.Fatal("a 61-character name was accepted")
	}
}
