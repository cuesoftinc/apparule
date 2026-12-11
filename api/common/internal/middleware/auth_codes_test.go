package middleware

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// authenticateWith runs one bearer request through Authenticate.
func authenticateWith(t *testing.T, sessions *fakeSessions, ttl time.Duration) *httptest.ResponseRecorder {
	t.Helper()
	cfg := testConfig()
	token, err := auth.IssueToken(cfg.Auth.JWTSecret, ttl, accountID, "ada@example.com", 0, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	h := Authenticate(cfg, sessions)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusOK) }))
	r := httptest.NewRequest(http.MethodGet, "/api/v1/me", nil)
	r.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, r)
	return rec
}

// An expired bearer token is 401 token_expired, never a session lookup.
func TestAuthenticateRejectsAnExpiredToken(t *testing.T) {
	sessions := &fakeSessions{p: &repository.Principal{AccountID: accountID}}
	rec := authenticateWith(t, sessions, -time.Hour)
	if rec.Code != http.StatusUnauthorized || !strings.Contains(rec.Body.String(), `"code":"token_expired"`) {
		t.Fatalf("expired token = %d: %s, want 401 token_expired", rec.Code, rec.Body)
	}
	if len(sessions.resolved) != 0 {
		t.Fatalf("an expired token reached the session lookup: %v", sessions.resolved)
	}
}

// A suspended account is 403 account_disabled and never reaches the handler.
func TestAuthenticateRejectsASuspendedAccount(t *testing.T) {
	sessions := &fakeSessions{p: &repository.Principal{AccountID: accountID, Suspended: true}}
	rec := authenticateWith(t, sessions, time.Hour)
	if rec.Code != http.StatusForbidden || !strings.Contains(rec.Body.String(), `"code":"account_disabled"`) {
		t.Fatalf("suspended account = %d: %s, want 403 account_disabled", rec.Code, rec.Body)
	}
}

// A refused suspended account still names itself on the request line.
func TestSuspendedAccountKeepsItsAccountIDOnTheRequestLine(t *testing.T) {
	prev := slog.Default()
	t.Cleanup(func() { slog.SetDefault(prev) })
	var out bytes.Buffer
	slog.SetDefault(slog.New(slog.NewJSONHandler(&out, nil)))
	cfg := testConfig()
	sessions := &fakeSessions{p: &repository.Principal{AccountID: accountID, Email: "ada@example.com", Suspended: true}}
	h := Logger(Authenticate(cfg, sessions)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusOK) })))
	token, err := auth.IssueToken(cfg.Auth.JWTSecret, time.Hour, accountID, "ada@example.com", 0, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	r := httptest.NewRequest(http.MethodGet, "/api/v1/me", nil)
	r.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, r)
	var line map[string]any
	if err := json.Unmarshal(out.Bytes(), &line); err != nil {
		t.Fatalf("request line: %v: %s", err, out.String())
	}
	if rec.Code != http.StatusForbidden || line["account_id"] != accountID {
		t.Fatalf("status %d, account_id %v, want 403 and %q", rec.Code, line["account_id"], accountID)
	}
	if strings.Contains(out.String(), "ada@example.com") {
		t.Fatalf("request line carries the email: %s", out.String())
	}
}
