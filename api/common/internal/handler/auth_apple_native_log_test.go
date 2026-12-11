package handler

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/auth/appletest"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

// takeWatch records whether a Take handed a state over.
type takeWatch struct {
	ratelimit.SSOStore
	taken *bool
}

func (w takeWatch) Take(ctx context.Context, key string, dst any) error {
	err := w.SSOStore.Take(ctx, key, dst)
	if err == nil {
		*w.taken = true
	}
	return err
}

// faultStore fails the one store call a case names.
type faultStore struct {
	ratelimit.SSOStore
	set, take, allow error
}

func (f faultStore) Set(ctx context.Context, key string, v any, ttl time.Duration) error {
	if f.set != nil {
		return f.set
	}
	return f.SSOStore.Set(ctx, key, v, ttl)
}

func (f faultStore) Take(ctx context.Context, key string, dst any) error {
	if f.take != nil {
		return f.take
	}
	return f.SSOStore.Take(ctx, key, dst)
}

func (f faultStore) AllowSSOStart(ctx context.Context, sourceHash, id string, now time.Time, l ratelimit.SSOStartLimits) (bool, error) {
	if f.allow != nil {
		return false, f.allow
	}
	return f.SSOStore.AllowSSOStart(ctx, sourceHash, id, now, l)
}

type nativeLogCase struct {
	name   string
	bundle bool // APPLE_BUNDLE_IDS set
	run    func(t *testing.T, e *nativeEnv) *httptest.ResponseRecorder
	status int
	code   string
	logged string // the log message; empty means the refusal writes no log line
}

const (
	nativeStartPath  = "/api/v1/auth/sso/apple/native/start"
	nativeFinishPath = "/api/v1/auth/sso/apple/native"
)

func foreignOrigin(fn http.HandlerFunc, path, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Origin", "https://evil.example.com")
	rec := httptest.NewRecorder()
	fn(rec, req)
	return rec
}

var nativeLogCases = []nativeLogCase{
	{name: "start from a foreign origin", bundle: true, status: http.StatusForbidden, code: "csrf_rejected",
		run: func(_ *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			return foreignOrigin(e.h.AppleNativeStart, nativeStartPath, "")
		}},
	{name: "finish from a foreign origin", bundle: true, status: http.StatusForbidden, code: "csrf_rejected",
		run: func(_ *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			return foreignOrigin(e.h.AppleNativeFinish, nativeFinishPath, "{}")
		}},
	{name: "finish with a body that is not JSON", bundle: true, status: http.StatusBadRequest, code: "invalid_body",
		run: func(_ *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			return e.post(e.h.AppleNativeFinish, nativeFinishPath, "{")
		}},
	{name: "start without a bundle id", status: http.StatusServiceUnavailable, code: "apple_native_unavailable",
		run: func(_ *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			return e.post(e.h.AppleNativeStart, nativeStartPath, "")
		}},
	{name: "finish without a bundle id", status: http.StatusServiceUnavailable, code: "apple_native_unavailable",
		run: func(_ *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			return e.finish(strings.Repeat("a", 43), "x.y.z", "code")
		}},
	{name: "a start over the meter", bundle: true, status: http.StatusTooManyRequests, code: "rate_limited",
		run: func(t *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			e.start(t)
			e.start(t) // StartSourceRate is 2 a minute in the test config
			return e.post(e.h.AppleNativeStart, nativeStartPath, "")
		}},
	{name: "a finish missing its token", bundle: true, status: http.StatusBadRequest, code: "invalid_request",
		run: func(_ *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			return e.finish(strings.Repeat("a", 43), "", "code")
		}},
	{name: "a state never issued", bundle: true, status: http.StatusUnauthorized, code: "expired_state",
		run: func(_ *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			return e.finish(strings.Repeat("a", 43), "x.y.z", "code")
		}},
	{name: "a web state", bundle: true, status: http.StatusUnauthorized, code: "invalid_state",
		logged: "apple native: state from another flow",
		run: func(t *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			state, nonce, _ := startApple(t, e.h, "cv="+strings.Repeat("a", 43))
			idToken, code := e.sheet(t, appletest.Code{Nonce: nonce})
			return e.finish(state, idToken, code)
		}},

	{name: "a token with another nonce", bundle: true, status: http.StatusUnauthorized, code: "apple_token_invalid",
		logged: "apple native: verify identity token",
		run: func(t *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			state, _ := e.start(t)
			idToken, code := e.sheet(t, appletest.Code{Nonce: "another-nonce"})
			return e.finish(state, idToken, code)
		}},
	{name: "a code Apple refuses", bundle: true, status: http.StatusUnauthorized, code: "sso_failed",
		logged: "apple native: exchange code",
		run: func(t *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			state, nonce := e.start(t)
			idToken, _ := e.sheet(t, appletest.Code{Nonce: nonce})
			return e.finish(state, idToken, "a-code-apple-never-issued")
		}},
	{name: "a code for another subject", bundle: true, status: http.StatusUnauthorized, code: "apple_token_invalid",
		logged: "apple native: exchanged token does not match",
		run: func(t *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			state, nonce := e.start(t)
			idToken, code := e.sheet(t, appletest.Code{Nonce: nonce, ExchangedSub: "001.someone.else"})
			return e.finish(state, idToken, code)
		}},
	{name: "a disabled account", bundle: true, status: http.StatusForbidden, code: "account_disabled",
		logged: "apple native: sign in",
		run: func(t *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			e.svc.appleErr = auth.ErrAccountDisabled
			state, nonce := e.start(t)
			idToken, code := e.sheet(t, appletest.Code{Nonce: nonce})
			return e.finish(state, idToken, code)
		}},
	{name: "a session that cannot be issued", bundle: true, status: http.StatusServiceUnavailable, code: "sso_unavailable",
		logged: "apple native: issue session",
		run: func(t *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			e.svc.issueErr = errors.New("database down")
			state, nonce := e.start(t)
			idToken, code := e.sheet(t, appletest.Code{Nonce: nonce})
			return e.finish(state, idToken, code)
		}},
	{name: "a state store that fails to load", bundle: true, status: http.StatusUnauthorized, code: "expired_state",
		logged: "apple native: load state",
		run: func(_ *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			e.h.store = faultStore{SSOStore: e.h.store, take: errors.New("redis down")}
			return e.finish(strings.Repeat("a", 43), "x.y.z", "code")
		}},
	{name: "a start that cannot reserve", bundle: true, status: http.StatusServiceUnavailable, code: "sso_unavailable",
		logged: "apple native start: reserve start",
		run: func(_ *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			e.h.store = faultStore{SSOStore: e.h.store, allow: errors.New("redis down")}
			return e.post(e.h.AppleNativeStart, nativeStartPath, "")
		}},
	{name: "a start that cannot keep its state", bundle: true, status: http.StatusServiceUnavailable, code: "sso_unavailable",
		logged: "apple native start: store state",
		run: func(_ *testing.T, e *nativeEnv) *httptest.ResponseRecorder {
			e.h.store = faultStore{SSOStore: e.h.store, set: errors.New("redis down")}
			return e.post(e.h.AppleNativeStart, nativeStartPath, "")
		}},
}
