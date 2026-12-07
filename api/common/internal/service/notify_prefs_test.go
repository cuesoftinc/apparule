package service

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// Each web switch silences its own kind and nothing else.
func TestWebSwitchesGateTheirKinds(t *testing.T) {
	on := model.DefaultNotificationPrefs()
	for _, kind := range []string{"like", "comment", "follow", "live_started", "event_reminder", "quote"} {
		if !prefFor(kind, on) {
			t.Fatalf("%s is silenced with every switch on", kind)
		}
	}
	cases := map[string]func(*model.NotificationPrefs){
		"like":           func(p *model.NotificationPrefs) { p.Likes = false },
		"comment":        func(p *model.NotificationPrefs) { p.Comments = false },
		"live_started":   func(p *model.NotificationPrefs) { p.LiveStarted = false },
		"event_reminder": func(p *model.NotificationPrefs) { p.EventReminders = false },
	}
	for kind, off := range cases {
		p := model.DefaultNotificationPrefs()
		off(&p)
		if prefFor(kind, p) {
			t.Errorf("%s still goes out with its switch off", kind)
		}
		for other := range cases {
			if other != kind && !prefFor(other, p) {
				t.Errorf("turning off %s silenced %s", kind, other)
			}
		}
	}
}
