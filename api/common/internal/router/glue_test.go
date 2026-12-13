package router

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// The twelve safety-feed-glue operations of docs/social-contract.md §2 are all
// routed, all behind the session, and none collides with another pattern.
func TestSafetyFeedGlueRoutesAreRoutedBehindTheSession(t *testing.T) {
	deny := func(http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusUnauthorized) })
	}
	h := New(&handler.Handlers{}, nil, deny, nil, func(context.Context) error { return nil }, &handler.Jobs{}, nil)
	routes := []string{
		"GET /api/v1/feed", "GET /api/v1/notifications", "POST /api/v1/reports", "GET /api/v1/moderation/queue",
		"POST /api/v1/moderation/reports/r1/action", "POST /api/v1/blocks/ada", "DELETE /api/v1/blocks/ada", "GET /api/v1/blocks",
		"PUT /api/v1/me/age-band", "POST /api/v1/posts/p1/repost", "DELETE /api/v1/posts/p1/repost", "GET /api/v1/profiles/ada/reposts",
	}
	for _, route := range routes {
		method, path, _ := cutSpace(route)
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, httptest.NewRequest(method, path, nil))
		if rec.Code != http.StatusUnauthorized {
			t.Errorf("%s answered %d, want 401 from the session middleware", route, rec.Code)
		}
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodPatch, "/api/v1/posts/p1/repost", nil))
	if rec.Code == http.StatusOK {
		t.Error("an unlisted method must not be served")
	}
}

func cutSpace(s string) (string, string, bool) {
	for i := 0; i < len(s); i++ {
		if s[i] == ' ' {
			return s[:i], s[i+1:], true
		}
	}
	return s, "", false
}
