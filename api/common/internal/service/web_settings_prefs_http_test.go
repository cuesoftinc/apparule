package service_test

import "testing"

// The web Settings switches are saved on the account the way the phone's are.
func TestWebSettingsSwitchesAreSavedOnTheAccount(t *testing.T) {
	e := srSetup(t)
	kiki := e.user(t, "kiki")
	// Only an account aged 18 and over can grant model training.
	adult(t, e.env, kiki)

	me := e.call(t, kiki, "GET", "/api/v1/me", nil).json(t)
	prefs := me["notification_prefs"].(map[string]any)
	for k, want := range map[string]bool{"likes": true, "comments": true, "messages": true, "live_started": true, "event_reminders": true, "ads_and_offers": false} {
		if prefs[k] != want {
			t.Fatalf("default %s = %v: %v", k, prefs[k], prefs)
		}
	}
	priv := me["privacy_prefs"].(map[string]any)
	if priv["model_training"] != false || priv["share_links"] != false {
		t.Fatalf("model training and share links must start off: %v", priv)
	}

	r := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{
		"notification_prefs": map[string]bool{"likes": false, "messages": false, "ads_and_offers": true},
		"privacy_prefs":      map[string]bool{"model_training": true},
	})
	if r.Status != 200 {
		t.Fatalf("patch: %d %s", r.Status, r.Raw)
	}
	again := e.call(t, kiki, "GET", "/api/v1/me", nil).json(t)
	prefs = again["notification_prefs"].(map[string]any)
	for k, want := range map[string]bool{"likes": false, "messages": false, "ads_and_offers": true, "comments": true, "social": true} {
		if prefs[k] != want {
			t.Fatalf("%s reads %v after a save: %v", k, prefs[k], prefs)
		}
	}
	priv = again["privacy_prefs"].(map[string]any)
	if priv["model_training"] != true || priv["share_links"] != false || priv["ai_processing"] != true {
		t.Fatalf("privacy after a save: %v", priv)
	}
	if bad := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{"notification_prefs": map[string]bool{"sms": true}}); bad.Status != 422 {
		t.Fatalf("an unknown switch: %d", bad.Status)
	}
}
