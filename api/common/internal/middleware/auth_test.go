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
)

const (
	testWeb       = "https://app.apparule.test"
	testWebListed = "https://staging.apparule.test"
	testCORSOnly  = "https://partner.example.com"
	accountID     = "0b1c2d3e-0000-4000-8000-000000000001"
)

func testConfig() *config.Config {
	return &config.Config{WebURL: testWeb, WebOrigins: []string{testWebListed}, CORSOrigins: []string{testCORSOnly}, Auth: config.Auth{JWTSecret: "secret", SessionCookieName: "sess"}}
}

func cookieRequest(headers map[string]string) *http.Request {
	r := httptest.NewRequest(http.MethodPost, "/api/v1/me/sessions", nil)
	for k, v := range headers {
		r.Header.Set(k, v)
	}
	return r
}

// A cookie-authenticated request is allowed only when the Origin is the web
// app exactly and Fetch Metadata says same-origin or same-site; with no Origin
// only same-origin vouches (flows/auth.md §6 acceptance: CookieRequestAllowed).
func TestCookieRequestAllowed(t *testing.T) {
	cases := []struct {
		name    string
		headers map[string]string
		want    bool
	}{
		{"web origin", map[string]string{"Origin": testWeb}, true},
		{"web origin with a trailing slash", map[string]string{"Origin": testWeb + "/"}, true},
		{"web origin, same-origin fetch", map[string]string{"Origin": testWeb, "Sec-Fetch-Site": "same-origin"}, true},
		{"web origin, same-site fetch", map[string]string{"Origin": testWeb, "Sec-Fetch-Site": "same-site"}, true},
		{"web origin, fetch metadata in another case", map[string]string{"Origin": testWeb, "Sec-Fetch-Site": " Same-Origin "}, true},
		{"no Origin, same-origin fetch", map[string]string{"Sec-Fetch-Site": "same-origin"}, true},

		{"WEB_ORIGINS entry", map[string]string{"Origin": testWebListed}, true},
		{"WEB_ORIGINS entry, same-site fetch", map[string]string{"Origin": testWebListed, "Sec-Fetch-Site": "same-site"}, true},
		{"WEB_ORIGINS entry with a trailing slash", map[string]string{"Origin": testWebListed + "/"}, true},
		{"unlisted origin", map[string]string{"Origin": "https://other.apparule.test"}, false},
		{"CORS-only origin is not first party", map[string]string{"Origin": testCORSOnly}, false},
		{"WEB_ORIGINS entry, cross-site fetch", map[string]string{"Origin": testWebListed, "Sec-Fetch-Site": "cross-site"}, false},
		{"WEB_ORIGINS entry on another scheme", map[string]string{"Origin": "http://staging.apparule.test"}, false},

		{"foreign origin", map[string]string{"Origin": "https://evil.example.com"}, false},
		{"foreign origin, same-origin fetch claim", map[string]string{"Origin": "https://evil.example.com", "Sec-Fetch-Site": "same-origin"}, false},
		{"sibling subdomain origin", map[string]string{"Origin": "https://evil.apparule.test"}, false},
		{"sibling subdomain origin, same-site fetch", map[string]string{"Origin": "https://evil.apparule.test", "Sec-Fetch-Site": "same-site"}, false},
		{"origin that only starts like the web app", map[string]string{"Origin": testWeb + ".evil.example"}, false},
		{"another scheme", map[string]string{"Origin": "http://app.apparule.test"}, false},
		{"another port", map[string]string{"Origin": testWeb + ":8443"}, false},
		{"origin null", map[string]string{"Origin": "null"}, false},
		{"web origin, cross-site fetch", map[string]string{"Origin": testWeb, "Sec-Fetch-Site": "cross-site"}, false},
		{"web origin, fetch from the address bar", map[string]string{"Origin": testWeb, "Sec-Fetch-Site": "none"}, false},

		{"no headers at all", nil, false},
		{"no Origin, same-site fetch (a sibling subdomain)", map[string]string{"Sec-Fetch-Site": "same-site"}, false},
		{"no Origin, cross-site fetch", map[string]string{"Sec-Fetch-Site": "cross-site"}, false},
		{"no Origin, fetch from the address bar", map[string]string{"Sec-Fetch-Site": "none"}, false},
		{"empty Origin and empty fetch metadata", map[string]string{"Origin": " ", "Sec-Fetch-Site": " "}, false},
	}
	cfg := testConfig()
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if got := CookieRequestAllowed(cfg, cookieRequest(c.headers)); got != c.want {
				t.Fatalf("CookieRequestAllowed = %v, want %v", got, c.want)
			}
		})
	}
}

type fakeSessions struct {
	resolved []string
	p        *repository.Principal
	err      error
}

func (f *fakeSessions) ResolveSession(_ context.Context, claims *auth.Claims) (*repository.Principal, error) {
	f.resolved = append(f.resolved, claims.Subject)
	return f.p, f.err
}

func sessionToken(t *testing.T, cfg *config.Config) string {
	t.Helper()
	token, err := auth.IssueToken(cfg.Auth.JWTSecret, time.Hour, accountID, "ada@example.com", 0, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	return token
}

// Authenticate holds the same line on the session cookie: a foreign origin, a
// sibling subdomain and a request with no origin evidence are refused before
// the session is looked up; the web app's own request, and a bearer token
// whatever its origin, are let through.
func TestAuthenticateGuardsTheSessionCookie(t *testing.T) {
	cfg := testConfig()
	token := sessionToken(t, cfg)
	cases := []struct {
		name    string
		path    string
		headers map[string]string
		cookie  bool
		bearer  bool
		want    int
		code    string
		resolve bool
	}{
		{"web origin", "/api/v1/me/sessions", map[string]string{"Origin": testWeb}, true, false, http.StatusOK, "", true},
		{"foreign origin", "/api/v1/me/sessions", map[string]string{"Origin": "https://evil.example.com"}, true, false, http.StatusForbidden, "csrf_rejected", false},
		{"sibling subdomain", "/api/v1/me/sessions", map[string]string{"Origin": "https://evil.apparule.test", "Sec-Fetch-Site": "same-site"}, true, false, http.StatusForbidden, "csrf_rejected", false},
		{"no Origin or fetch metadata", "/api/v1/me/sessions", nil, true, false, http.StatusForbidden, "csrf_rejected", false},
		{"no Origin, same-site fetch", "/api/v1/me/sessions", map[string]string{"Sec-Fetch-Site": "same-site"}, true, false, http.StatusForbidden, "csrf_rejected", false},
		{"no Origin, same-origin fetch", "/api/v1/me/sessions", map[string]string{"Sec-Fetch-Site": "same-origin"}, true, false, http.StatusOK, "", true},
		{"bearer from a foreign origin", "/api/v1/me/sessions", map[string]string{"Origin": "https://evil.example.com"}, false, true, http.StatusOK, "", true},
		{"no credential", "/api/v1/me/sessions", nil, false, false, http.StatusUnauthorized, "unauthenticated", false},
		{"no credential on a public page", "/api/v1/fashion-weeks", nil, false, false, http.StatusOK, "", false},
		{"foreign origin on a public page with a cookie", "/api/v1/fashion-weeks", map[string]string{"Origin": "https://evil.example.com"}, true, false, http.StatusForbidden, "csrf_rejected", false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			sessions := &fakeSessions{p: &repository.Principal{AccountID: accountID}}
			reached := false
			h := Authenticate(cfg, sessions)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
				reached = true
				w.WriteHeader(http.StatusOK)
			}))
			method := http.MethodPost
			if strings.HasPrefix(c.path, "/api/v1/fashion-weeks") {
				method = http.MethodGet
			}
			r := httptest.NewRequest(method, c.path, nil)
			for k, v := range c.headers {
				r.Header.Set(k, v)
			}
			if c.cookie {
				r.AddCookie(&http.Cookie{Name: cfg.Auth.SessionCookieName, Value: token})
			}
			if c.bearer {
				r.Header.Set("Authorization", "Bearer "+token)
			}
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, r)
			if rec.Code != c.want {
				t.Fatalf("status = %d, want %d: %s", rec.Code, c.want, rec.Body)
			}
			if c.code != "" && !strings.Contains(rec.Body.String(), `"code":"`+c.code+`"`) {
				t.Fatalf("body = %s, want code %s", rec.Body, c.code)
			}
			if reached != (c.want == http.StatusOK) {
				t.Fatalf("handler reached = %v for status %d", reached, rec.Code)
			}
			if resolved := len(sessions.resolved) > 0; resolved != c.resolve {
				t.Fatalf("session looked up = %v, want %v", resolved, c.resolve)
			}
		})
	}
}
