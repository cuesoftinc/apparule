package middleware

import (
	"net/http/httptest"
	"testing"
)

func TestAnonymousReadIsOnlyThePublicPages(t *testing.T) {
	for _, c := range []struct {
		method, path string
		want         bool
	}{
		{"GET", "/api/v1/events/0b1c2d3e-0000-4000-8000-000000000001", true},
		{"GET", "/api/v1/events/0b1c2d3e-0000-4000-8000-000000000001.ics", true},
		{"GET", "/api/v1/fashion-weeks", true},
		{"GET", "/api/v1/fashion-weeks/lagos-fashion-week", true},
		{"GET", "/api/v1/posts/0b1c2d3e-0000-4000-8000-000000000001", true},
		{"GET", "/api/v1/posts/0b1c2d3e-0000-4000-8000-000000000001/comments", true},
		{"GET", "/api/v1/profiles/ada.eze", true},
		{"GET", "/api/v1/profiles/ada.eze/posts", true},
		{"GET", "/api/v1/profiles/", false},
		{"GET", "/api/v1/profiles//posts", false},
		{"GET", "/api/v1/profiles/ada.eze/posts/", false},
		{"GET", "/api/v1/profiles/ada.eze/posts/x", false},
		{"GET", "/api/v1/profiles/ada.eze/followers", false},
		{"GET", "/api/v1/profiles/ada.eze/following", false},
		{"GET", "/api/v1/profiles/ada.eze/reels", false},
		{"GET", "/api/v1/profiles/ada.eze/reposts", false},
		{"GET", "/api/v1/profiles/ada.eze/tagged", false},
		{"GET", "/api/v1/profiles/ada.eze/stories", false},
		{"GET", "/api/v1/profiles/ada.eze/reviews", false},
		{"GET", "/api/v1/profiles/ada.eze/shop", false},
		{"POST", "/api/v1/profiles/ada.eze", false},
		{"DELETE", "/api/v1/profiles/ada.eze/posts", false},
		{"GET", "/api/v1/posts/", false},
		{"GET", "/api/v1/posts//comments", false},
		{"GET", "/api/v1/posts/x/comments/", false},
		{"GET", "/api/v1/posts/x/comments/y", false},
		{"GET", "/api/v1/posts/x/views", false},
		{"GET", "/api/v1/posts/x/share", false},
		{"GET", "/api/v1/posts/x/requests", false},
		{"POST", "/api/v1/posts/x", false},
		{"POST", "/api/v1/posts/x/comments", false},
		{"POST", "/api/v1/posts/x/like", false},
		{"DELETE", "/api/v1/posts/x", false},
		{"GET", "/api/v1/posts", false},
		{"GET", "/api/v1/feed", false},
		{"GET", "/api/v1/comments/x/like", false},
		{"GET", "/api/v1/events", false},
		{"GET", "/api/v1/events/", false},
		{"GET", "/api/v1/events/x/attendees", false},
		{"GET", "/api/v1/events/x/rsvp", false},
		{"POST", "/api/v1/events/x", false},
		{"PATCH", "/api/v1/events/x", false},
		{"DELETE", "/api/v1/events/x", false},
		{"GET", "/api/v1/fashion-weeks/x/y", false},
		{"POST", "/api/v1/fashion-weeks", false},
		{"GET", "/api/v1/staff/fashion-weeks", false},
		{"GET", "/api/v1/live", false},
		{"GET", "/api/v1/live/x", false},
		{"GET", "/api/v1/me", false},
		{"GET", "/events/x", false},
	} {
		r := httptest.NewRequest(c.method, c.path, nil)
		if got := AnonymousRead(r); got != c.want {
			t.Errorf("%s %s: %v, want %v", c.method, c.path, got, c.want)
		}
	}
}
