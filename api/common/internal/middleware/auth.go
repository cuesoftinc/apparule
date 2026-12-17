package middleware

import (
	"context"
	"errors"
	"net/http"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const principalKey ctxKey = 100

func PrincipalFrom(ctx context.Context) *repository.Principal {
	p, _ := ctx.Value(principalKey).(*repository.Principal)
	return p
}

// WithPrincipal also records the account id for the request line.
func WithPrincipal(ctx context.Context, p *repository.Principal) context.Context {
	if rt, ok := ctx.Value(routeKey).(*route); ok && p != nil {
		rt.account = p.AccountID
	}
	return context.WithValue(ctx, principalKey, p)
}

// Sessions is the slice of the account service auth needs.
type Sessions interface {
	ResolveSession(ctx context.Context, claims *auth.Claims) (*repository.Principal, error)
}

// Authenticate verifies the API's own session token (bearer header, else the
// session cookie), checks it against the account's session epoch, and
// resolves the principal once per request (engineering.md §2).
func Authenticate(cfg *config.Config, sessions Sessions) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if ParentConsentPath(r) {
				// The parent's page needs no session; one that resolves is kept
				// so the child's own session can be refused.
				next.ServeHTTP(w, r.WithContext(optionalPrincipal(cfg, sessions, r)))
				return
			}
			if ClientCopyPath(r) || ClientConsentPath(r) {
				next.ServeHTTP(w, r) // a client's link: the handler sees no principal
				return
			}
			token := bearer(r)
			if token == "" {
				cookie, err := r.Cookie(cfg.Auth.SessionCookieName)
				if (err != nil || cookie.Value == "") && AnonymousRead(r) {
					next.ServeHTTP(w, r) // a public page: the handler sees no principal
					return
				}
				if err != nil || cookie.Value == "" {
					deny(w, http.StatusUnauthorized, "unauthenticated", "Sign in to continue")
					return
				}
				if !CookieRequestAllowed(cfg, r) {
					deny(w, http.StatusForbidden, "csrf_rejected", "This request is not allowed")
					return
				}
				token = cookie.Value
			}
			claims, err := auth.ParseToken(cfg.Auth.JWTSecret, token)
			switch {
			case errors.Is(err, auth.ErrExpired):
				deny(w, http.StatusUnauthorized, "token_expired", "Your session expired; sign in again")
				return
			case err != nil:
				deny(w, http.StatusUnauthorized, "unauthenticated", "Sign in to continue")
				return
			}
			p, err := sessions.ResolveSession(r.Context(), claims)
			switch {
			case errors.Is(err, auth.ErrSessionInvalid):
				deny(w, http.StatusUnauthorized, "unauthenticated", "Sign in to continue")
				return
			case err != nil:
				deny(w, http.StatusServiceUnavailable, "session_unavailable", "Sessions are temporarily unavailable")
				return
			}
			ctx := WithPrincipal(r.Context(), p)
			if p.Suspended {
				deny(w, http.StatusForbidden, "account_disabled", "This account has been disabled")
				return
			}
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	}
}

// ParentConsentPath is the parent or guardian's approval page (POST
// /api/v1/parent-consent/open and /decision, the token in the body), open
// without signing in.
func ParentConsentPath(r *http.Request) bool {
	return r.Method == http.MethodPost &&
		(r.URL.Path == "/api/v1/parent-consent/open" || r.URL.Path == "/api/v1/parent-consent/decision")
}

// ClientCopyPath is the page a client opens from the link of their emailed or texted copy (POST
// /api/v1/client-copy/open and /opt-out, the token in the body), open without signing in.
func ClientCopyPath(r *http.Request) bool {
	return r.Method == http.MethodPost &&
		(r.URL.Path == "/api/v1/client-copy/open" || r.URL.Path == "/api/v1/client-copy/opt-out")
}

// ClientConsentPath is the page a shop customer opens from the link that asks for their consent (POST
// /api/v1/client-consent/open and /decision, the token in the body), open without signing in.
func ClientConsentPath(r *http.Request) bool {
	return r.Method == http.MethodPost &&
		(r.URL.Path == "/api/v1/client-consent/open" || r.URL.Path == "/api/v1/client-consent/decision")
}

// optionalPrincipal resolves the caller's session when there is a valid one,
// and otherwise leaves the request anonymous.
func optionalPrincipal(cfg *config.Config, sessions Sessions, r *http.Request) context.Context {
	token := bearer(r)
	if token == "" {
		cookie, err := r.Cookie(cfg.Auth.SessionCookieName)
		if err != nil || cookie.Value == "" || !CookieRequestAllowed(cfg, r) {
			return r.Context()
		}
		token = cookie.Value
	}
	claims, err := auth.ParseToken(cfg.Auth.JWTSecret, token)
	if err != nil {
		return r.Context()
	}
	p, err := sessions.ResolveSession(r.Context(), claims)
	if err != nil {
		return r.Context()
	}
	return WithPrincipal(r.Context(), p)
}

// AnonymousRead is the set of reads open without signing in (openapi security
// []): an event page and its calendar file, the fashion weeks, a post with its
// comments (the share permalink), a profile with its looks, and the sitemap index.
func AnonymousRead(r *http.Request) bool {
	if r.Method != http.MethodGet {
		return false
	}
	path, ok := strings.CutPrefix(r.URL.Path, "/api/v1/")
	if !ok {
		return false
	}
	switch {
	case path == "public/index":
		return true
	case path == "fashion-weeks":
		return true
	case strings.HasPrefix(path, "fashion-weeks/"):
		return singleSegment(strings.TrimPrefix(path, "fashion-weeks/"))
	case strings.HasPrefix(path, "events/"):
		id, rest, _ := strings.Cut(strings.TrimPrefix(path, "events/"), "/")
		return singleSegment(id) && (rest == "" || rest == "ticket-tiers")
	case strings.HasPrefix(path, "posts/"):
		id, rest, _ := strings.Cut(strings.TrimPrefix(path, "posts/"), "/")
		return singleSegment(id) && (rest == "" || rest == "comments")
	case strings.HasPrefix(path, "profiles/"):
		name, rest, _ := strings.Cut(strings.TrimPrefix(path, "profiles/"), "/")
		return singleSegment(name) && (rest == "" || rest == "posts")
	}
	return false
}

func singleSegment(s string) bool { return s != "" && !strings.Contains(s, "/") }

// CookieRequestAllowed guards cookie-authenticated requests: a present Origin
// must be the web app exactly (WEB_URL or a WEB_ORIGINS entry), and Fetch
// Metadata must be same-origin or same-site. Without an Origin only
// same-origin vouches, since same-site alone would admit sibling subdomains.
func CookieRequestAllowed(cfg *config.Config, r *http.Request) bool {
	origin := strings.TrimRight(strings.TrimSpace(r.Header.Get("Origin")), "/")
	if origin != "" && !cfg.IsFirstPartyOrigin(origin) {
		return false
	}
	switch strings.ToLower(strings.TrimSpace(r.Header.Get("Sec-Fetch-Site"))) {
	case "", "same-origin", "same-site":
	default:
		return false
	}
	return origin != "" || strings.EqualFold(strings.TrimSpace(r.Header.Get("Sec-Fetch-Site")), "same-origin")
}

func deny(w http.ResponseWriter, status int, code, message string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_, _ = w.Write([]byte(`{"error":{"code":"` + code + `","message":"` + message + `","details":{}}}`))
}
