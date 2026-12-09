package handler

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func providersBody(t *testing.T, h *AuthHandler) (string, http.Header) {
	t.Helper()
	rec := httptest.NewRecorder()
	h.Providers(rec, httptest.NewRequest(http.MethodGet, "/api/v1/auth/providers", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d: %s", rec.Code, rec.Body)
	}
	return strings.TrimSpace(rec.Body.String()), rec.Header()
}

func TestProvidersHidesAppleUntilItsRoutesAreLive(t *testing.T) {
	h := testAuthHandler(&fakeAuthService{})
	h.cfg.Auth.GoogleClientID = "google-client"
	got, _ := providersBody(t, h)
	if got != `{"google":true,"apple":false,"email":true,"phone":false}` {
		t.Fatalf("without Apple = %s", got)
	}
	got, _ = providersBody(t, h.WithApple(&fakeApple{}))
	if got != `{"google":true,"apple":true,"email":true,"phone":false}` {
		t.Fatalf("with Apple = %s", got)
	}
}

func TestProvidersGoogleFollowsItsClientID(t *testing.T) {
	h := testAuthHandler(&fakeAuthService{})
	got, _ := providersBody(t, h)
	if got != `{"google":false,"apple":false,"email":true,"phone":false}` {
		t.Fatalf("no Google client = %s", got)
	}
}

func TestProvidersIsCacheableAndCarriesNoSecret(t *testing.T) {
	h := testAuthHandler(&fakeAuthService{}).WithApple(&fakeApple{})
	h.cfg.Auth.AppleClientID = "com.example.web"
	h.cfg.Auth.ApplePrivateKey = "-----PRIVATE-----"
	got, header := providersBody(t, h)
	if cc := header.Get("Cache-Control"); cc != "public, max-age=60" {
		t.Fatalf("Cache-Control = %q", cc)
	}
	if strings.Contains(got, "com.example.web") || strings.Contains(got, "PRIVATE") {
		t.Fatalf("body leaks a setting: %s", got)
	}
}
