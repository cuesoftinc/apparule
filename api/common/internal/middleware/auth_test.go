package middleware

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"

	"github.com/google/uuid"
)

const testWebURL = "https://app.example.com"

func testConfig() *config.Config {
	return &config.Config{WebURL: testWebURL, Auth: config.Auth{JWTSecret: "secret", SessionCookieName: "sess"}}
}

// fakeSessions resolves every token to the same principal.
type fakeSessions struct {
	p   *repository.Principal
	err error
}

func (f *fakeSessions) ResolveSession(_ context.Context, _ *auth.Claims) (*repository.Principal, error) {
	return f.p, f.err
}

// TestAuthenticateRejectsMissingToken verifies that a request with no bearer
// token and no session cookie is rejected with 401 unauthenticated.
func TestAuthenticateRejectsMissingToken(t *testing.T) {
	cfg := testConfig()
	next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	})
	h := Authenticate(cfg, &fakeSessions{})(next)

	req := httptest.NewRequest(http.MethodGet, "/api/v1/me", nil)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)

	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", rec.Code, http.StatusUnauthorized)
	}
	body := rec.Body.String()
	if !strings.Contains(body, `"code":"unauthenticated"`) {
		t.Fatalf("body = %q, want unauthenticated code", body)
	}
}

// TestAuthenticateRejectsExpiredToken verifies that an expired bearer token is
// rejected with 401 token_expired.
func TestAuthenticateRejectsExpiredToken(t *testing.T) {
	cfg := testConfig()
	next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	})
	h := Authenticate(cfg, &fakeSessions{})(next)

	token, err := auth.IssueToken("secret", -time.Hour, uuid.NewString(), "a@example.com", 0, time.Now())
	if err != nil {
		t.Fatalf("issue token: %v", err)
	}

	req := httptest.NewRequest(http.MethodGet, "/api/v1/me", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)

	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", rec.Code, http.StatusUnauthorized)
	}
	body := rec.Body.String()
	if !strings.Contains(body, `"code":"token_expired"`) {
		t.Fatalf("body = %q, want token_expired code", body)
	}
}

// TestAuthenticateRejectsDisabledAccount verifies that a suspended principal is
// rejected with 403 account_disabled.
func TestAuthenticateRejectsDisabledAccount(t *testing.T) {
	cfg := testConfig()
	next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	})
	accID := uuid.NewString()
	h := Authenticate(cfg, &fakeSessions{p: &repository.Principal{AccountID: accID, Suspended: true}})(next)

	token, err := auth.IssueToken("secret", time.Hour, accID, "a@example.com", 0, time.Now())
	if err != nil {
		t.Fatalf("issue token: %v", err)
	}

	req := httptest.NewRequest(http.MethodGet, "/api/v1/me", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)

	if rec.Code != http.StatusForbidden {
		t.Fatalf("status = %d, want %d", rec.Code, http.StatusForbidden)
	}
	body := rec.Body.String()
	if !strings.Contains(body, `"code":"account_disabled"`) {
		t.Fatalf("body = %q, want account_disabled code", body)
	}
}
