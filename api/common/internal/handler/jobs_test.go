package handler

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

type fakeVerifier struct {
	claims Claims
	err    error
	gotAud string
}

func (f *fakeVerifier) Verify(_ context.Context, _, audience string) (Claims, error) {
	f.gotAud = audience
	return f.claims, f.err
}

func TestJobsGuard(t *testing.T) {
	const invoker = "scheduler@example.iam.gserviceaccount.com"
	tests := []struct {
		name     string
		audience string
		invoker  string
		header   string
		verifier *fakeVerifier
		want     int
		wantCode string
	}{
		{"audience unset", "", invoker, "Bearer t", &fakeVerifier{}, http.StatusServiceUnavailable, "unavailable"},
		{"invoker unset", "https://svc", "", "Bearer t", &fakeVerifier{}, http.StatusServiceUnavailable, "unavailable"},
		{"no header", "https://svc", invoker, "", &fakeVerifier{}, http.StatusUnauthorized, "unauthorized"},
		{"not bearer", "https://svc", invoker, "Basic t", &fakeVerifier{}, http.StatusUnauthorized, "unauthorized"},
		{"bad token", "https://svc", invoker, "Bearer t", &fakeVerifier{err: errors.New("bad")}, http.StatusUnauthorized, "unauthorized"},
		{"wrong email", "https://svc", invoker, "Bearer t", &fakeVerifier{claims: Claims{Email: "x@example.com", EmailVerified: true}}, http.StatusForbidden, "forbidden"},
		{"unverified email", "https://svc", invoker, "Bearer t", &fakeVerifier{claims: Claims{Email: invoker}}, http.StatusForbidden, "forbidden"},
		{"invoker", "https://svc", invoker, "Bearer t", &fakeVerifier{claims: Claims{Email: invoker, EmailVerified: true}}, http.StatusOK, ""},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			j := &Jobs{Verifier: tt.verifier, Audience: tt.audience, Invoker: tt.invoker}
			h := j.Guard(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusOK) }))
			req := httptest.NewRequest(http.MethodPost, "/internal/jobs/captures", nil)
			if tt.header != "" {
				req.Header.Set("Authorization", tt.header)
			}
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, req)
			if rec.Code != tt.want {
				t.Fatalf("status = %d, want %d", rec.Code, tt.want)
			}
			if tt.wantCode != "" {
				var body map[string]any
				if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
					t.Fatalf("response body is not JSON: %v", err)
				}
				errObj, ok := body["error"].(map[string]any)
				if !ok {
					t.Fatalf("response body has no error object: %v", body)
				}
				if got := errObj["code"]; got != tt.wantCode {
					t.Fatalf("code = %q, want %q", got, tt.wantCode)
				}
			}
			if tt.want == http.StatusOK && tt.verifier.gotAud != tt.audience {
				t.Fatalf("verified against %q, want %q", tt.verifier.gotAud, tt.audience)
			}
		})
	}
}

// A job that would outlast the scheduler's attempt deadline is ended at the handler's deadline and answers,
// instead of running on after the scheduler has given up and recorded a 504.
func TestAJobEndsAtItsDeadlineAndAnswers(t *testing.T) {
	j := &Jobs{Deadline: 100 * time.Millisecond, Run: map[string]func(context.Context) error{
		"payments": func(ctx context.Context) error { <-ctx.Done(); return ctx.Err() },
	}}
	req := httptest.NewRequest(http.MethodPost, "/internal/jobs/payments", nil)
	req.SetPathValue("name", "payments")
	rec := httptest.NewRecorder()
	done := make(chan struct{})
	go func() { j.Handle(rec, req); close(done) }()
	select {
	case <-done:
	case <-time.After(2 * time.Second):
		t.Fatal("the job ran past its 100ms deadline")
	}
	if rec.Code != http.StatusInternalServerError {
		t.Fatalf("status = %d; want 500 for a job its deadline cut short", rec.Code)
	}
}

func TestAJobThatFinishesInsideItsDeadlineAnswersOK(t *testing.T) {
	var left time.Duration
	j := &Jobs{Deadline: time.Minute, Run: map[string]func(context.Context) error{
		"stories": func(ctx context.Context) error { dl, _ := ctx.Deadline(); left = time.Until(dl); return nil },
	}}
	req := httptest.NewRequest(http.MethodPost, "/internal/jobs/stories", nil)
	req.SetPathValue("name", "stories")
	rec := httptest.NewRecorder()
	j.Handle(rec, req)
	if rec.Code != http.StatusOK || left <= 0 || left > time.Minute {
		t.Fatalf("status = %d with %s left; want 200 and the job's context bound to its deadline", rec.Code, left)
	}
}
