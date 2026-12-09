package router

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

func TestVersionNamesTheStampedRelease(t *testing.T) {
	t.Setenv("DD_VERSION", "sha-1a2b3c4")
	t.Setenv("DD_GIT_COMMIT_SHA", "1a2b3c4d5e6f")
	t.Setenv("DD_ENV", "staging")
	rec := httptest.NewRecorder()
	versionHandler("apparule-api-common")(rec, httptest.NewRequest(http.MethodGet, "/version", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d", rec.Code)
	}
	var got map[string]string
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	want := map[string]string{"service": "apparule-api-common", "version": "sha-1a2b3c4", "commit": "1a2b3c4d5e6f", "env": "staging"}
	for k, v := range want {
		if got[k] != v {
			t.Fatalf("%s = %q, want %q (%v)", k, got[k], v, got)
		}
	}
}

func TestVersionIsServedWithoutASession(t *testing.T) {
	jobs := &handler.Jobs{Run: map[string]func(context.Context) error{}, Verifier: allowAll{}, Audience: "https://svc", Invoker: "scheduler@example.com"}
	h := New(&handler.Handlers{}, nil, func(http.Handler) http.Handler { return http.NotFoundHandler() }, nil,
		func(context.Context) error { return nil }, jobs, nil)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/version", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /version without a session: %d", rec.Code)
	}
}
