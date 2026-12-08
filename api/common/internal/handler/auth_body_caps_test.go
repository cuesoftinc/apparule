package handler

import (
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

// paddedJSON is an empty JSON object of exactly n bytes.
func paddedJSON(n int) string { return "{" + strings.Repeat(" ", n-2) + "}" }

// The sign-in bodies are capped at the sizes their comments give. The caps are
// written out here, not read from the constants, so raising a constant fails.
func TestSignInJSONBodiesAreCapped(t *testing.T) {
	for _, c := range []struct {
		name string
		path string
		cap  int
		call func(h *AuthHandler) http.HandlerFunc
		// atCap is false where a body that passes the reader needs services
		// this handler does not have.
		atCap bool
	}{
		{"native Apple finish", nativeFinishPath, 16 << 10, func(h *AuthHandler) http.HandlerFunc { return h.AppleNativeFinish }, true},
		{"emailed code request", "/api/v1/auth/email/code", 32 << 10, func(h *AuthHandler) http.HandlerFunc { return h.EmailCodeRequest }, false},
		{"emailed code verify", "/api/v1/auth/email/verify", 4096, func(h *AuthHandler) http.HandlerFunc { return h.EmailCodeVerify }, true},
		{"App Attest registration", "/api/v1/auth/proof/attest", 32 << 10, func(h *AuthHandler) http.HandlerFunc { return h.ProofAttest }, false},
	} {
		t.Run(c.name, func(t *testing.T) {
			e := newNativeEnv(t, nativeBundleID)
			if rec := e.post(c.call(e.h), c.path, paddedJSON(c.cap+1)); rec.Code != http.StatusBadRequest || errorCode(rec) != "invalid_body" {
				t.Fatalf("a %d byte body: status = %d code = %q, want 400 invalid_body", c.cap+1, rec.Code, errorCode(rec))
			}
			if !c.atCap {
				return
			}
			if rec := e.post(c.call(e.h), c.path, paddedJSON(c.cap)); errorCode(rec) == "invalid_body" {
				t.Fatalf("a %d byte body was refused as invalid_body; the cap is %d", c.cap, c.cap)
			}
		})
	}
}

// Apple's form_post callback is capped at 64 KiB.
func TestAppleCallbackBodyIsCapped(t *testing.T) {
	const capBytes = 1 << 16
	for _, tt := range []struct {
		size int
		want string
	}{
		{capBytes + 1, "invalid_state"}, // refused before the form is read
		{capBytes, "missing_code"},      // read, then refused for having no code
	} {
		h := appleHandler(&fakeAuthService{}, &fakeApple{})
		state, _, c := startApple(t, h, "cv="+strings.Repeat("a", 43))
		head := url.Values{"state": {state}}.Encode() + "&x="
		req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/sso/apple/callback", strings.NewReader(head+strings.Repeat("a", tt.size-len(head))))
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		req.Header.Set("Origin", "https://appleid.apple.com")
		req.AddCookie(&http.Cookie{Name: c.Name, Value: c.Value})
		rec := httptest.NewRecorder()
		h.AppleCallback(rec, req)
		if loc := rec.Header().Get("Location"); !strings.Contains(loc, "error="+tt.want) {
			t.Fatalf("a %d byte callback: location = %q, want error %s", tt.size, loc, tt.want)
		}
	}
}
