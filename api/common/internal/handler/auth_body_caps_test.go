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

// The sign-in bodies are capped at the sizes their comments give: one byte
// more is refused and a body of exactly the cap is read. The caps are written
// out here, not read from the constants, so raising or lowering one fails.
func TestSignInJSONBodiesAreCapped(t *testing.T) {
	for _, c := range []struct {
		name string
		path string
		cap  int
		call func(h *AuthHandler) http.HandlerFunc
	}{
		{"native Apple finish", nativeFinishPath, 16 << 10, func(h *AuthHandler) http.HandlerFunc { return h.AppleNativeFinish }},
		{"emailed code request", "/api/v1/auth/email/code", 32 << 10, func(h *AuthHandler) http.HandlerFunc { return h.EmailCodeRequest }},
		{"emailed code verify", "/api/v1/auth/email/verify", 4096, func(h *AuthHandler) http.HandlerFunc { return h.EmailCodeVerify }},
		{"App Attest registration", "/api/v1/auth/proof/attest", 32 << 10, func(h *AuthHandler) http.HandlerFunc { return h.ProofAttest }},
	} {
		t.Run(c.name, func(t *testing.T) {
			e := newNativeEnv(t, nativeBundleID)
			if rec := e.post(c.call(e.h), c.path, paddedJSON(c.cap+1)); rec.Code != http.StatusBadRequest || errorCode(rec) != "invalid_body" {
				t.Fatalf("a %d byte body: status = %d code = %q, want 400 invalid_body", c.cap+1, rec.Code, errorCode(rec))
			}
			if rec := e.post(c.call(e.h), c.path, paddedJSON(c.cap)); errorCode(rec) == "invalid_body" {
				t.Fatalf("a %d byte body was refused as invalid_body; the cap is %d", c.cap, c.cap)
			}
		})
	}
}

// The handoff exchange is capped at 4 KiB: one byte more is refused as too
// large, and a well-formed body of exactly 4 KiB signs in.
func TestHandoffExchangeBodyIsCapped(t *testing.T) {
	const capBytes = 4096
	good := `{"handoff":"` + strings.Repeat("b", 43) + `","verifier":"` + strings.Repeat("v", 43) + `"}`
	padded := func(n int) string { return good + strings.Repeat(" ", n-len(good)) }
	h := testAuthHandler(&fakeAuthService{})
	if rec := exchange(h, padded(capBytes+1), "application/json", testWeb, nil); rec.Code != http.StatusRequestEntityTooLarge || errorCode(rec) != "request_too_large" {
		t.Fatalf("a %d byte body: status = %d code = %q, want 413 request_too_large", capBytes+1, rec.Code, errorCode(rec))
	}
	if rec := exchange(h, padded(capBytes), "application/json", testWeb, nil); rec.Code != http.StatusOK {
		t.Fatalf("a %d byte body: status = %d: %s, want 200", capBytes, rec.Code, rec.Body)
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
