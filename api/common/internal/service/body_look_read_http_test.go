package service_test

import "testing"

// GET /me/body/look reads the look alone: the account's own, resolved as GET /me/body resolves it, with no body build
// started and none of the body's per-minute reads spent, however often a picker asks.
func TestTheLookIsReadWithoutStartingABuild(t *testing.T) {
	e := srSetup(t)
	ada, bo := e.user(t, "looker"), e.user(t, "other")
	e.vaultSession(t, ada, "")
	if r := e.call(t, ada, "PUT", "/api/v1/me/body/look", map[string]any{"skin_tone": "ebony", "hair": "afro"}); r.Status != 200 {
		t.Fatalf("save: %d %s", r.Status, r.Raw)
	}
	// More reads than the body allows a minute.
	for range 40 {
		r := e.call(t, ada, "GET", "/api/v1/me/body/look", nil)
		look := r.json(t)
		if r.Status != 200 || look["skin_tone"] != "ebony" || look["hair"] != "afro" || look["skin_tone_chosen"] != true || look["skin_tone_source"] != "chosen" {
			t.Fatalf("look: %d %s", r.Status, r.Raw)
		}
	}
	if n := e.scalar(t, `SELECT count(*) FROM outbox WHERE event = 'apparule.body.mesh_requested'`); n != 0 {
		t.Fatalf("reading the look queued %d builds", n)
	}
	// The look agrees with the one GET /me/body answers (the session's template sets the default hair of the sex).
	body := e.getBody(t, ada)["look"].(map[string]any)
	if got := e.call(t, ada, "GET", "/api/v1/me/body/look", nil).json(t); got["hair"] != body["hair"] || got["skin_tone"] != body["skin_tone"] || got["hair_colour"] != body["hair_colour"] {
		t.Fatalf("look %v, body look %v", got, body)
	}
	// Each account reads its own: another's defaults, not ada's choice.
	if r := e.call(t, bo, "GET", "/api/v1/me/body/look", nil); r.Status != 200 || r.json(t)["skin_tone"] != "medium" || r.json(t)["skin_tone_chosen"] != false {
		t.Fatalf("other account: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, nil, "GET", "/api/v1/me/body/look", nil); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
}
