package router

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

type allowAll struct{}

func (allowAll) Verify(context.Context, string, string) (handler.Claims, error) {
	return handler.Claims{Email: "scheduler@example.com", EmailVerified: true}, nil
}

func TestInternalJobsRoute(t *testing.T) {
	tests := []struct {
		name     string
		path     string
		jobErr   error
		want     int
		wantBody string
		wantRuns int
	}{
		{"unknown job", "/internal/jobs/nope", nil, http.StatusNotFound, "", 0},
		{"known job", "/internal/jobs/captures", nil, http.StatusOK, `"job":"captures"`, 1},
		{"failing job", "/internal/jobs/captures", errors.New("boom"), http.StatusInternalServerError, "", 1},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			runs := 0
			jobs := &handler.Jobs{
				Run: map[string]func(context.Context) error{
					"captures": func(context.Context) error { runs++; return tt.jobErr },
				},
				Verifier: allowAll{}, Audience: "https://svc", Invoker: "scheduler@example.com",
			}
			h := New(&handler.Handlers{}, nil, func(next http.Handler) http.Handler { return next }, nil,
				func(context.Context) error { return nil }, jobs, nil)
			req := httptest.NewRequest(http.MethodPost, tt.path, nil)
			req.Header.Set("Authorization", "Bearer t")
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, req)
			if rec.Code != tt.want {
				t.Fatalf("status = %d, want %d", rec.Code, tt.want)
			}
			if !strings.Contains(rec.Body.String(), tt.wantBody) {
				t.Fatalf("body = %q, want it to contain %q", rec.Body.String(), tt.wantBody)
			}
			if runs != tt.wantRuns {
				t.Fatalf("runs = %d, want %d", runs, tt.wantRuns)
			}
		})
	}
}

func TestInternalSettleRoute(t *testing.T) {
	const uploads = "uploads@example.com"
	tests := []struct {
		name    string
		email   string
		want    int
		wantRun int
	}{
		{"scheduler", "scheduler@example.com", http.StatusOK, 1},
		{"uploads", uploads, http.StatusOK, 1},
		{"someone else", "other@example.com", http.StatusForbidden, 0},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			runs := 0
			settle := &handler.Settle{
				Run:      func(context.Context) bool { runs++; return true },
				Verifier: asEmail(tt.email), Audience: "https://svc", Invokers: []string{"scheduler@example.com", uploads},
			}
			h := New(&handler.Handlers{}, nil, func(next http.Handler) http.Handler { return next }, nil,
				func(context.Context) error { return nil }, &handler.Jobs{}, settle)
			req := httptest.NewRequest(http.MethodPost, "/internal/settle", nil)
			req.Header.Set("Authorization", "Bearer t")
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, req)
			if rec.Code != tt.want || runs != tt.wantRun {
				t.Fatalf("status = %d, runs = %d; want %d, %d", rec.Code, runs, tt.want, tt.wantRun)
			}
			if tt.want == http.StatusOK && !strings.Contains(rec.Body.String(), `"caught_up":true`) {
				t.Fatalf("body = %q; want it to say caught_up", rec.Body.String())
			}
		})
	}
}

type asEmail string

func (e asEmail) Verify(context.Context, string, string) (handler.Claims, error) {
	return handler.Claims{Email: string(e), EmailVerified: true}, nil
}

// The web app's start-up check is a public route on common.
func TestClientAddressCheckRoute(t *testing.T) {
	const secret = "0123456789abcdef0123456789abcdef"
	cfg := &config.Config{Auth: config.Auth{ClientAddressSecret: secret}}
	sso := handler.NewAuthHandler(cfg, nil, nil, nil)
	jobs := &handler.Jobs{Verifier: allowAll{}, Audience: "https://svc", Invoker: "scheduler@example.com"}
	h := New(&handler.Handlers{}, sso, func(next http.Handler) http.Handler { return next }, nil,
		func(context.Context) error { return nil }, jobs, &handler.Settle{})
	ask := func(header string) string {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/auth/client-address", nil)
		if header != "" {
			req.Header.Set(handler.ClientAddressHeader, header)
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("status = %d: %s", rec.Code, rec.Body)
		}
		return strings.TrimSpace(rec.Body.String())
	}
	if got := ask(handler.SignClientAddress(secret, "192.0.2.1", time.Now())); got != `{"verified":true}` {
		t.Fatalf("signed with common's secret = %s", got)
	}
	if got := ask(handler.SignClientAddress("another-secret-another-secret-0000", "192.0.2.1", time.Now())); got != `{"verified":false}` {
		t.Fatalf("signed with another secret = %s", got)
	}
}

// Clients ask which sign-in methods to offer before anyone has a session.
func TestProvidersRouteIsPublic(t *testing.T) {
	cfg := &config.Config{Auth: config.Auth{GoogleClientID: "google-client"}}
	sso := handler.NewAuthHandler(cfg, nil, nil, nil)
	jobs := &handler.Jobs{Verifier: allowAll{}, Audience: "https://svc", Invoker: "scheduler@example.com"}
	h := New(&handler.Handlers{}, sso, func(next http.Handler) http.Handler { return next }, nil,
		func(context.Context) error { return nil }, jobs, &handler.Settle{})
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/v1/auth/providers", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d: %s", rec.Code, rec.Body)
	}
	if got := strings.TrimSpace(rec.Body.String()); got != `{"google":true,"apple":false,"email":true,"phone":false}` {
		t.Fatalf("body = %s", got)
	}
}

// Clients ask which optional parts to show before anyone has a session.
func TestCapabilitiesRouteIsPublic(t *testing.T) {
	report := capability.Report{UploadsImages: true}
	h := New(&handler.Handlers{S: &service.Services{Capabilities: &report}}, nil, func(http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusUnauthorized) })
	}, nil, func(context.Context) error { return nil },
		&handler.Jobs{Verifier: allowAll{}, Audience: "https://svc", Invoker: "scheduler@example.com"}, &handler.Settle{})
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/v1/capabilities", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d: %s", rec.Code, rec.Body)
	}
	want := `{"uploads_images":true,"uploads_video":false,"reels":false,"live":false,"ads_media":false,"realtime":false,"buy_promotion":false,"try_on_render":false,"body_views":false,"try_on_3d":false,"press_buyers":false}`
	if got := strings.TrimSpace(rec.Body.String()); got != want {
		t.Fatalf("body = %s", got)
	}
}

// The store app starts and finishes a native Apple sign-in with no session.
func TestNativeAppleRoutesArePublic(t *testing.T) {
	sso := handler.NewAuthHandler(&config.Config{}, nil, nil, nil)
	h := New(&handler.Handlers{}, sso, func(http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusUnauthorized) })
	}, nil, func(context.Context) error { return nil },
		&handler.Jobs{Verifier: allowAll{}, Audience: "https://svc", Invoker: "scheduler@example.com"}, &handler.Settle{})
	for _, path := range []string{"/api/v1/auth/sso/apple/native/start", "/api/v1/auth/sso/apple/native"} {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, path, strings.NewReader(`{}`))
		req.Header.Set("Content-Type", "application/json")
		h.ServeHTTP(rec, req)
		if rec.Code != http.StatusServiceUnavailable || !strings.Contains(rec.Body.String(), "apple_native_unavailable") {
			t.Fatalf("%s: status = %d: %s", path, rec.Code, rec.Body)
		}
	}
}

// api/realtime asks who may see a typing frame; only its own account may, and a
// settle invoker is refused.
func TestInternalRealtimeAudienceRouteIsGuarded(t *testing.T) {
	for _, tt := range []struct {
		name, email, token string
		want               int
	}{
		{"no token", "realtime@example.com", "", http.StatusUnauthorized},
		{"a settle invoker", "uploads@example.com", "t", http.StatusForbidden},
		{"the scheduler", "scheduler@example.com", "t", http.StatusForbidden},
		{"realtime", "realtime@example.com", "t", http.StatusUnprocessableEntity},
	} {
		for _, path := range []string{"/internal/realtime/audience", "/internal/realtime/live-access"} {
			t.Run(tt.name+" "+path, func(t *testing.T) {
				settle := &handler.Settle{Verifier: asEmail(tt.email), Audience: "https://svc", Invokers: []string{"scheduler@example.com", "uploads@example.com"}}
				h := New(&handler.Handlers{S: nil, RealtimeGuard: handler.InternalGuard(asEmail(tt.email), "https://svc", []string{"realtime@example.com"})},
					nil, func(next http.Handler) http.Handler { return next }, nil,
					func(context.Context) error { return nil }, &handler.Jobs{}, settle)
				req := httptest.NewRequest(http.MethodPost, path, strings.NewReader(`not json`))
				if tt.token != "" {
					req.Header.Set("Authorization", "Bearer "+tt.token)
				}
				rec := httptest.NewRecorder()
				h.ServeHTTP(rec, req)
				if rec.Code != tt.want {
					t.Fatalf("status = %d, want %d", rec.Code, tt.want)
				}
			})
		}
	}
}
