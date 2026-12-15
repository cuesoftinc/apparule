package router

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// flows/auth.md §6: the stub sign-in endpoints are deleted. Sign-in is Google,
// Apple, an emailed code or a texted code; the password, sign-up, reset and
// verify-address routes of the old screens answer 404 on every method.
func TestTheRetiredAuthRoutesAreGone(t *testing.T) {
	h := router(t)
	retired := []string{
		"register", "signup", "sign-up", "login", "signin", "token", "refresh",
		"password", "password/forgot", "password/reset", "forgot-password", "reset-password",
		"verify", "verify-email", "verify-account", "sms", "sms/verify", "phone/verify-sms",
	}
	for _, name := range retired {
		for _, method := range []string{http.MethodGet, http.MethodPost, http.MethodPut} {
			w := httptest.NewRecorder()
			h.ServeHTTP(w, httptest.NewRequest(method, "/api/v1/auth/"+name, nil))
			if w.Code != http.StatusNotFound {
				t.Errorf("%s /api/v1/auth/%s answered %d; a retired route must be 404", method, name, w.Code)
			}
		}
	}
	// The table of API routes carries no sign-in at all: those live on the root mux, beside the SSO handlers.
	for _, pattern := range Routes(&handler.Handlers{}) {
		if strings.Contains(pattern, "/api/v1/auth/") {
			t.Errorf("%s: sign-in routes belong with the SSO handlers", pattern)
		}
	}
}

func router(t *testing.T) http.Handler {
	t.Helper()
	pass := func(next http.Handler) http.Handler { return next }
	return New(&handler.Handlers{}, &handler.AuthHandler{}, pass, nil, func(ctx context.Context) error { return nil }, &handler.Jobs{}, nil)
}

// flows/trust-safety.md §6: no staff endpoint reads a chat message outside an
// evidence hold. Staff read chat text only through the moderation queue's
// preview, which draws on the hold. The one staff route with "messages" in it
// is the thread of an order in dispute (StaffCanRead gates it, every read is
// audited); a new staff route that names a conversation or messages fails here
// until the rule is reviewed.
func TestNoStaffRouteReadsChatOutsideTheEvidenceHold(t *testing.T) {
	allowed := map[string]bool{
		"GET /api/v1/moderation/requests/{id}/messages":  true,
		"POST /api/v1/moderation/requests/{id}/messages": true,
	}
	for _, pattern := range Routes(&handler.Handlers{}) {
		path := strings.ToLower(pattern)
		if CapabilityOf(pattern) != Staff && !strings.Contains(path, "/moderation/") {
			continue
		}
		if (strings.Contains(path, "conversation") || strings.Contains(path, "inbox") || strings.Contains(path, "message")) && !allowed[pattern] {
			t.Errorf("%s: a staff route that reads chat must go through the evidence hold; review trust-safety.md §2 and list it here", pattern)
		}
	}
	served := map[string]bool{}
	for _, pattern := range Routes(&handler.Handlers{}) {
		served[pattern] = true
	}
	for pattern := range allowed {
		if !served[pattern] {
			t.Errorf("%s is listed but no longer served; drop it", pattern)
		}
	}
}
