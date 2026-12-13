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

// A story reply arrives as a message, so the Messages switch silences it.
func TestMessagesSwitchGatesStoryReplies(t *testing.T) {
	p := model.DefaultNotificationPrefs()
	if !prefFor("story_reply", p) {
		t.Fatal("a story reply is silenced with every switch on")
	}
	p.Messages = false
	if prefFor("story_reply", p) {
		t.Fatal("a story reply still goes out with Messages off")
	}
	if !prefFor("like", p) || !prefFor("status_change", p) {
		t.Fatal("Messages off silenced another kind")
	}
}

// A direct message and a message request answer to the Messages switch.
func TestMessagesSwitchGatesDirectMessages(t *testing.T) {
	p := model.DefaultNotificationPrefs()
	for _, kind := range []string{"message", "message_request"} {
		if !prefFor(kind, p) {
			t.Fatalf("%s is silenced with every switch on", kind)
		}
	}
	p.Messages = false
	for _, kind := range []string{"message", "message_request"} {
		if prefFor(kind, p) {
			t.Errorf("%s still goes out with Messages off", kind)
		}
	}
	if !prefFor("status_change", p) || !prefFor("follow", p) {
		t.Fatal("Messages off silenced an order update or a follow")
	}
}

// New Requests off drops a designer's new request and keeps every later
// order update.
func TestNewRequestsSwitchGatesOnlyTheNewRequest(t *testing.T) {
	p := model.DefaultNotificationPrefs()
	request := note{Kind: "status_change", NewRequest: true}
	update := note{Kind: "status_change"}
	if !delivers(request, p) || !delivers(update, p) {
		t.Fatal("silenced with every switch on")
	}
	p.NewRequests = false
	if delivers(request, p) {
		t.Fatal("a new request still goes out with New Requests off")
	}
	if !delivers(update, p) {
		t.Fatal("New Requests off silenced an order update")
	}
}
