package service_test

import "testing"

func TestTheBodyChoiceIsSavedOnTheAccountAndTheBodyFollowsIt(t *testing.T) {
	s := socialSetup(t)
	ada := s.shopper(t, "bodychoice")
	me := func() map[string]any {
		t.Helper()
		r := s.call(t, ada, "GET", "/me", nil)
		if r.Status != 200 {
			t.Fatalf("me %d %s", r.Status, r.Body)
		}
		return r.json(t)
	}
	body := func() map[string]any {
		t.Helper()
		r := s.call(t, ada, "GET", "/me/body", nil)
		if r.Status != 200 {
			t.Fatalf("body %d %s", r.Status, r.Body)
		}
		return r.json(t)
	}
	if got := me(); got["body_choice"] != "neutral" || got["measurement_template"] != nil || got["body_chosen"] != false {
		t.Fatalf("an account that never chose has the unisex body: %v", got)
	}
	if r := s.call(t, ada, "PATCH", "/me", map[string]any{"body_choice": "men"}); r.Status != 200 || r.json(t)["body_choice"] != "men" {
		t.Fatalf("choose a man %d %s", r.Status, r.Body)
	}
	got := me()
	if got["body_choice"] != "men" || got["measurement_template"] != "men" || got["body_chosen"] != true {
		t.Fatalf("the choice is kept and starts the measurement set: %v", got)
	}
	if b := body(); b["sex"] != "men" || b["look"].(map[string]any)["hair"] != "low_cut" {
		t.Fatalf("the body is a man's with a man's default hair: %v", b)
	}
	// The choice wins over the measurement set, which stays as it was.
	if r := s.call(t, ada, "PATCH", "/me", map[string]any{"measurement_template": "women"}); r.Status != 200 {
		t.Fatalf("template %d %s", r.Status, r.Body)
	}
	if b := body(); b["sex"] != "men" {
		t.Fatalf("the template changed the chosen body: %v", b)
	}
	if r := s.call(t, ada, "PATCH", "/me", map[string]any{"body_choice": "women"}); r.Status != 200 {
		t.Fatalf("choose a woman %d %s", r.Status, r.Body)
	}
	if got := me(); got["measurement_template"] != "women" {
		t.Fatalf("a measurement set already set is not replaced: %v", got)
	}
	if b := body(); b["sex"] != "women" || b["look"].(map[string]any)["hair"] != "bob" {
		t.Fatalf("the body is a woman's with her default hair: %v", b)
	}
	if r := s.call(t, ada, "PATCH", "/me", map[string]any{"body_choice": "neutral"}); r.Status != 200 {
		t.Fatalf("choose unisex %d %s", r.Status, r.Body)
	}
	if b := body(); b["sex"] != "neutral" || b["look"].(map[string]any)["hair"] != "crop" {
		t.Fatalf("an explicit unisex choice beats the measurement set: %v", b)
	}
	if got := s.text(t, `SELECT body_choice FROM account WHERE id = $1`, ada.AccountID); got != "neutral" {
		t.Fatalf("row %q", got)
	}
	for _, bad := range []any{"other", "", "Women", 3} {
		if r := s.call(t, ada, "PATCH", "/me", map[string]any{"body_choice": bad}); r.Status != 422 {
			t.Fatalf("%v: %d %s", bad, r.Status, r.Body)
		}
	}
	if r := s.call(t, ada, "PATCH", "/me", map[string]any{"body_choice": nil, "bio": "hi"}); r.Status != 200 || me()["body_choice"] != "neutral" {
		t.Fatalf("a null choice changes nothing: %d %s", r.Status, r.Body)
	}
}

func TestAnAccountThatNeverChoseReadsTheBodyOfItsMeasurementSet(t *testing.T) {
	s := socialSetup(t)
	bola := s.shopper(t, "bodytemplate")
	if r := s.call(t, bola, "PATCH", "/me", map[string]any{"measurement_template": "men"}); r.Status != 200 {
		t.Fatalf("template %d %s", r.Status, r.Body)
	}
	r := s.call(t, bola, "GET", "/me", nil)
	if got := r.json(t); got["body_choice"] != "men" || got["body_chosen"] != false {
		t.Fatalf("what the account reads as its choice, and that it never chose: %v", got)
	}
	if got := s.text(t, `SELECT coalesce(body_choice, 'none') FROM account WHERE id = $1`, bola.AccountID); got != "none" {
		t.Fatalf("nothing was stored as a choice: %q", got)
	}
}

// Skipping the body step ends it without choosing a body: the step is not
// asked again, and the first portrait asks Woman or Man (body_choice_required).
func TestSkippingTheBodyStepEndsItAndLeavesTheBodyUnchosen(t *testing.T) {
	s := socialSetup(t)
	cara := s.shopper(t, "bodyskip")
	me := func() map[string]any {
		t.Helper()
		r := s.call(t, cara, "GET", "/me", nil)
		if r.Status != 200 {
			t.Fatalf("me %d %s", r.Status, r.Body)
		}
		return r.json(t)
	}
	if got := me(); got["body_step_done"] != false || got["body_chosen"] != false {
		t.Fatalf("before the step: %v", got)
	}
	for _, bad := range []any{false, "yes"} {
		if r := s.call(t, cara, "PATCH", "/me", map[string]any{"body_step_skipped": bad}); r.Status != 422 {
			t.Fatalf("%v: %d %s", bad, r.Status, r.Body)
		}
	}
	if r := s.call(t, cara, "PATCH", "/me", map[string]any{"body_step_skipped": nil}); r.Status != 200 || r.json(t)["body_step_done"] != false {
		t.Fatalf("a null skip changes nothing: %d %s", r.Status, r.Body)
	}
	if r := s.call(t, cara, "PATCH", "/me", map[string]any{"body_step_skipped": true}); r.Status != 200 || r.json(t)["body_step_done"] != true {
		t.Fatalf("skip %d %s", r.Status, r.Body)
	}
	if got := me(); got["body_step_done"] != true || got["body_chosen"] != false || got["body_choice"] != "neutral" {
		t.Fatalf("a skipped step chose nothing: %v", got)
	}
	if got := s.text(t, `SELECT coalesce(body_choice, 'none') FROM account WHERE id = $1`, cara.AccountID); got != "none" {
		t.Fatalf("skipping stored a choice: %q", got)
	}
	if r := s.call(t, cara, "PATCH", "/me", map[string]any{"body_choice": "men"}); r.Status != 200 {
		t.Fatalf("choose later %d %s", r.Status, r.Body)
	}
	if got := me(); got["body_step_done"] != true || got["body_chosen"] != true {
		t.Fatalf("chosen after the skip: %v", got)
	}
	// An account that chose in the step has ended it too.
	dami := s.shopper(t, "bodychose")
	if r := s.call(t, dami, "PATCH", "/me", map[string]any{"body_choice": "women"}); r.Status != 200 || r.json(t)["body_step_done"] != true {
		t.Fatalf("chose %d %s", r.Status, r.Body)
	}
}
