package handler

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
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

// Every native refusal either writes its log line or none, as
// docs/flows/auth.md says.
func TestAppleNativeLogsWhatTheDocSays(t *testing.T) {
	for _, c := range nativeLogCases {
		t.Run(c.name, func(t *testing.T) {
			var e *nativeEnv
			if c.bundle {
				e = newNativeEnv(t, nativeBundleID)
			} else {
				e = newNativeEnv(t)
			}
			var logged bytes.Buffer
			prev := slog.Default()
			slog.SetDefault(slog.New(slog.NewTextHandler(&logged, nil)))
			t.Cleanup(func() { slog.SetDefault(prev) })

			var taken bool
			e.h.store = takeWatch{SSOStore: e.h.store, taken: &taken}
			rec := c.run(t, e)
			if rec.Code != c.status || errorCode(rec) != c.code {
				t.Fatalf("status = %d code = %q, want %d %q: %s", rec.Code, errorCode(rec), c.status, c.code, rec.Body)
			}
			out := logged.String()
			if taken && out == "" {
				t.Fatalf("%s was refused after the finish took its state and wrote no log line; the doc says each such failure is logged", c.code)
			}
			if c.logged == "" {
				if out != "" {
					t.Fatalf("%s wrote a log line the doc says it does not: %s", c.code, out)
				}
				return
			}
			if n := strings.Count(out, "\n"); n != 1 || !strings.Contains(out, `msg="`+c.logged+`"`) {
				t.Fatalf("want one line %q, got %d: %s", c.logged, n, out)
			}
		})
	}
}

// The doc names every logged step and every silent refusal, and nothing the
// code does not do.
func TestAppleNativeLogDocMatchesTheCode(t *testing.T) {
	raw, err := os.ReadFile("../../../../docs/flows/auth.md")
	if err != nil {
		t.Fatal(err)
	}
	doc := strings.Join(strings.Fields(string(raw)), " ")
	if strings.Contains(doc, "Each native failure is logged") {
		t.Fatal("docs/flows/auth.md says every native failure is logged; refusals before the state is taken are not")
	}
	const from, quiet, to = "Once the native finish has taken its state", "without a log line:", "deploy runbook, section 2.1."
	i := strings.Index(doc, from)
	if i < 0 {
		t.Fatalf("docs/flows/auth.md lost the sentence starting %q", from)
	}
	para := doc[i:]
	para = para[:strings.Index(para, to)]
	q := strings.Index(para, quiet)
	if q < 0 {
		t.Fatalf("the paragraph lost %q", quiet)
	}
	loggedPart, quietPart := para[:q], para[q:]

	silent := map[string]bool{}
	for _, c := range nativeLogCases {
		switch {
		case c.logged == "":
			silent[c.code] = true
			if !strings.Contains(quietPart, "`"+c.code+"`") {
				t.Errorf("the doc does not list %s as answered without a log line", c.code)
			}
		case strings.HasPrefix(c.logged, "apple native start: "):
			if !strings.Contains(loggedPart, "`apple native start: ...`") {
				t.Errorf("the doc does not say a start fault is logged (%s)", c.logged)
			}
		default:
			if !strings.Contains(loggedPart, "`"+c.logged+"`") {
				t.Errorf("the doc does not name the log line %q", c.logged)
			}
		}
	}
	for _, m := range regexp.MustCompile("`([a-z_]+)`").FindAllStringSubmatch(quietPart, -1) {
		if !silent[m[1]] {
			t.Errorf("the doc lists %s as unlogged, but no case shows it", m[1])
		}
	}
	for _, m := range regexp.MustCompile("`(apple native: [a-z ]+)`").FindAllStringSubmatch(loggedPart, -1) {
		found := false
		for _, c := range nativeLogCases {
			found = found || c.logged == m[1]
		}
		if !found {
			t.Errorf("the doc names the log line %q, which no case writes", m[1])
		}
	}
}
