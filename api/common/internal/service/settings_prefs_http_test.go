package service_test

import "testing"

func TestSettingsSwitchesAreSavedOnTheAccount(t *testing.T) {
	e := srSetup(t)
	kiki, amara := e.user(t, "kiki"), e.designer(t, "amara")

	me := e.call(t, kiki, "GET", "/api/v1/me", nil).json(t)
	prefs := me["notification_prefs"].(map[string]any)
	if prefs["new_followers"] != true || prefs["email_digest"] != false || prefs["fresh_outfits"] != true {
		t.Fatalf("defaults of an account that never opened Settings: %v", prefs)
	}
	if priv := me["privacy_prefs"].(map[string]any); priv["nearby_recommendations"] != true || priv["model_training"] != false || priv["share_links"] != false || priv["ai_processing"] != nil {
		t.Fatalf("privacy defaults: %v", priv)
	}

	r := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{
		"notification_prefs": map[string]bool{"new_followers": false, "email_digest": true, "new_requests": false, "fresh_outfits": false, "freshness_reminders": false},
		"privacy_prefs":      map[string]bool{"nearby_recommendations": false},
	})
	if r.Status != 200 {
		t.Fatalf("patch: %d %s", r.Status, r.Raw)
	}
	again := e.call(t, kiki, "GET", "/api/v1/me", nil).json(t)
	prefs = again["notification_prefs"].(map[string]any)
	for k, want := range map[string]bool{"new_followers": false, "email_digest": true, "new_requests": false, "fresh_outfits": false, "freshness_reminders": false, "social": true, "quotes": true} {
		if prefs[k] != want {
			t.Fatalf("%s reads %v after a save: %v", k, prefs[k], prefs)
		}
	}
	if priv := again["privacy_prefs"].(map[string]any); priv["nearby_recommendations"] != false || priv["ai_processing"] != nil {
		t.Fatalf("privacy after a save: %v", priv)
	}
	if bad := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{"privacy_prefs": map[string]bool{"sell_data": true}}); bad.Status != 422 {
		t.Fatalf("an unknown privacy switch: %d", bad.Status)
	}
	// The retired photo-processing switch is still accepted from older app builds and stores nothing.
	if old := e.call(t, kiki, "PATCH", "/api/v1/me", map[string]any{"privacy_prefs": map[string]bool{"ai_processing": false}}); old.Status != 200 {
		t.Fatalf("a legacy ai_processing key: %d %s", old.Status, old.Raw)
	} else if priv := old.json(t)["privacy_prefs"].(map[string]any); priv["ai_processing"] != nil || priv["nearby_recommendations"] != false {
		t.Fatalf("privacy after a legacy key: %v", priv)
	}
	if n := e.scalar(t, `SELECT count(*) FROM account WHERE privacy_prefs ? 'ai_processing'`); n != 0 {
		t.Fatalf("%d accounts store ai_processing", n)
	}

	count := func() int {
		return e.scalar(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'follow'`, amara.AccountID)
	}
	e.call(t, amara, "PATCH", "/api/v1/me", map[string]any{"notification_prefs": map[string]bool{"new_followers": false}})
	e.follow(t, kiki, amara)
	if n := count(); n != 0 {
		t.Fatalf("a follower notification with the switch off: %d", n)
	}
	e.call(t, amara, "PATCH", "/api/v1/me", map[string]any{"notification_prefs": map[string]bool{"new_followers": true}})
	bob := e.user(t, "bob")
	e.follow(t, bob, amara)
	if n := count(); n != 1 {
		t.Fatalf("a follower notification with the switch on: %d", n)
	}
}
