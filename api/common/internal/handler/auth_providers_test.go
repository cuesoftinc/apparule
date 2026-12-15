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
	h.cfg.Auth.GoogleRedirectURI = ""
	got, _ := providersBody(t, h)
	if got != `{"google":true,"apple":false,"email":true,"phone":false}` {
		t.Fatalf("without Apple = %s", got)
	}
	got, _ = providersBody(t, h.WithApple(&fakeApple{}))
	if got != `{"google":true,"apple":true,"email":true,"phone":false}` {
		t.Fatalf("with Apple = %s", got)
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

func TestProvidersNamesTheCallbackOrigin(t *testing.T) {
	h := testAuthHandler(&fakeAuthService{})
	h.cfg.Auth.GoogleClientID = "google-client"
	h.cfg.Auth.GoogleRedirectURI = "https://apparule.cuesoft.io/api/v1/auth/sso/google/callback"
	got, _ := providersBody(t, h)
	want := `{"google":true,"apple":false,"email":true,"phone":false,"callback_origin":"https://apparule.cuesoft.io"}`
	if got != want {
		t.Fatalf("body = %s", got)
	}
	h.cfg.Auth.GoogleRedirectURI = "not a url"
	if got, _ = providersBody(t, h); strings.Contains(got, "callback_origin") {
		t.Fatalf("a bad address is named: %s", got)
	}
}
