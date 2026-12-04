package handler

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func providersOf(t *testing.T, h *AuthHandler) AuthProviders {
	t.Helper()
	rec := httptest.NewRecorder()
	h.Providers(rec, httptest.NewRequest(http.MethodGet, "/api/v1/auth/providers", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d", rec.Code)
	}
	var got AuthProviders
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	return got
}

func TestProvidersReportsOnlyWhatIsConfigured(t *testing.T) {
	h := testAuthHandler(&fakeAuthService{})
	if got := providersOf(t, h); got != (AuthProviders{}) {
		t.Fatalf("nothing configured = %+v", got)
	}
	h.cfg.Auth.GoogleClientID, h.cfg.Auth.GoogleClientSecret = "id", "secret"
	h.cfg.Mail.LogOnly = true
	if got := providersOf(t, h); got != (AuthProviders{Google: true, Email: true}) {
		t.Fatalf("google and email = %+v", got)
	}
	h.WithApple(&fakeApple{})
	if got := providersOf(t, h); got != (AuthProviders{Google: true, Apple: true, Email: true}) {
		t.Fatalf("all = %+v", got)
	}
}

func TestProvidersHidesLogOnlyMailOnCloudRun(t *testing.T) {
	h := testAuthHandler(&fakeAuthService{})
	h.cfg.Mail.LogOnly, h.cfg.OnCloudRun = true, true
	if got := providersOf(t, h); got.Email {
		t.Fatalf("log-only mail on Cloud Run = %+v", got)
	}
	h.cfg.Mail.BrevoAPIKey = "key"
	if got := providersOf(t, h); !got.Email {
		t.Fatalf("brevo on Cloud Run = %+v", got)
	}
}
