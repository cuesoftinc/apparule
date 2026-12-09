package handler

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/auth/appletest"
)

const (
	nativeServicesID = "io.cuesoft.apparule.web.test"
	nativeBundleID   = "io.cuesoft.apparule"
)

// nativeEnv is the handler wired to the real Apple client against the test
// issuer, so the native flow's checks run with real signatures.
type nativeEnv struct {
	h      *AuthHandler
	svc    *fakeAuthService
	issuer *appletest.Issuer
}

func newNativeEnv(t *testing.T, bundleIDs ...string) *nativeEnv {
	t.Helper()
	iss, err := appletest.New(nativeServicesID, "TESTTEAM01", "TESTKEY001")
	if err != nil {
		t.Fatal(err)
	}
	iss.NativeClientIDs = []string{nativeBundleID}
	srv := httptest.NewServer(iss.Handler())
	t.Cleanup(srv.Close)
	iss.BaseURL = srv.URL
	pem, err := iss.ClientKeyPEM()
	if err != nil {
		t.Fatal(err)
	}
	apple, err := auth.NewApple(auth.AppleConfig{
		ClientID: nativeServicesID, TeamID: "TESTTEAM01", KeyID: "TESTKEY001", PrivateKey: pem,
		RedirectURI: "https://api.example.com/api/v1/auth/sso/apple/callback", BaseURL: srv.URL,
		Audiences: bundleIDs,
	})
	if err != nil {
		t.Fatal(err)
	}
	svc := &fakeAuthService{}
	return &nativeEnv{h: testAuthHandler(svc).WithApple(apple), svc: svc, issuer: iss}
}

func (e *nativeEnv) start(t *testing.T) (state, nonce string) {
	t.Helper()
	rec := e.post(e.h.AppleNativeStart, "/api/v1/auth/sso/apple/native/start", "")
	if rec.Code != http.StatusOK {
		t.Fatalf("start status = %d: %s", rec.Code, rec.Body)
	}
	var got appleNativeStarted
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil || !isURLToken(got.State) || !isURLToken(got.Nonce) || got.State == got.Nonce {
		t.Fatalf("start body = %s", rec.Body)
	}
	return got.State, got.Nonce
}

func (e *nativeEnv) post(fn http.HandlerFunc, path, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body))
	if body != "" {
		req.Header.Set("Content-Type", "application/json")
	}
	rec := httptest.NewRecorder()
	fn(rec, req)
	return rec
}

// sheet is what the system sheet hands the app for one authorization.
func (e *nativeEnv) sheet(t *testing.T, c appletest.Code) (idToken, code string) {
	t.Helper()
	if c.User.Sub == "" {
		c.User = appletest.User{Sub: "001.native.sub", Email: "ada@example.com"}
	}
	if c.ClientID == "" {
		c.ClientID = nativeBundleID
	}
	raw, err := e.issuer.IDToken(c)
	if err != nil {
		t.Fatal(err)
	}
	return raw, e.issuer.NewCode(c)
}

func (e *nativeEnv) finish(state, idToken, code string) *httptest.ResponseRecorder {
	body, _ := json.Marshal(appleNativeRequest{State: state, IdentityToken: idToken, AuthorizationCode: code, GivenName: "Ada", FamilyName: "Lovelace"})
	return e.post(e.h.AppleNativeFinish, "/api/v1/auth/sso/apple/native", string(body))
}

func errorCode(rec *httptest.ResponseRecorder) string {
	var body struct {
		Error struct {
			Code string `json:"code"`
		} `json:"error"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &body)
	return body.Error.Code
}

func TestAppleNativeSignsIn(t *testing.T) {
	e := newNativeEnv(t, nativeBundleID)
	state, nonce := e.start(t)
	idToken, code := e.sheet(t, appletest.Code{Nonce: nonce})
	rec := e.finish(state, idToken, code)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"access_token":"session-token"`) {
		t.Fatalf("status = %d: %s", rec.Code, rec.Body)
	}
	if c := cookieNamed(rec, "sess"); c == nil || c.Value != "session-token" || !c.HttpOnly {
		t.Fatalf("session cookie = %+v", c)
	}
	id := e.svc.appleIdentity
	if id == nil || id.Sub != "001.native.sub" || id.Email != "ada@example.com" || !id.EmailVerified || id.Name != "Ada Lovelace" {
		t.Fatalf("identity = %+v", id)
	}
	// The refresh token names the bundle id it was issued to, so deletion revokes it as that client.
	if !strings.HasPrefix(id.RefreshToken, "native:"+nativeBundleID+":r.") {
		t.Fatalf("refresh token = %q", id.RefreshToken)
	}
}

func TestAppleNativeRefusesAWrongAudience(t *testing.T) {
	e := newNativeEnv(t, nativeBundleID)
	for name, aud := range map[string]string{
		"the services id":   nativeServicesID,
		"another bundle id": "com.someone.else",
	} {
		t.Run(name, func(t *testing.T) {
			state, nonce := e.start(t)
			idToken, code := e.sheet(t, appletest.Code{Nonce: nonce, Audience: aud})
			rec := e.finish(state, idToken, code)
			if rec.Code != http.StatusUnauthorized || errorCode(rec) != "apple_token_invalid" || e.svc.appleIdentity != nil {
				t.Fatalf("status = %d code = %q identity = %+v", rec.Code, errorCode(rec), e.svc.appleIdentity)
			}
		})
	}
}

func TestAppleNativeRefusesAWrongNonce(t *testing.T) {
	e := newNativeEnv(t, nativeBundleID)
	state, _ := e.start(t)
	_, otherNonce := e.start(t) // a nonce this service issued, but to another state
	idToken, code := e.sheet(t, appletest.Code{Nonce: otherNonce})
	rec := e.finish(state, idToken, code)
	if rec.Code != http.StatusUnauthorized || errorCode(rec) != "apple_token_invalid" || e.svc.appleIdentity != nil {
		t.Fatalf("status = %d code = %q", rec.Code, errorCode(rec))
	}
}

func TestAppleNativeRefusesAnExpiredToken(t *testing.T) {
	e := newNativeEnv(t, nativeBundleID)
	state, nonce := e.start(t)
	idToken, code := e.sheet(t, appletest.Code{Nonce: nonce, ExpiresIn: -2 * time.Minute})
	rec := e.finish(state, idToken, code)
	if rec.Code != http.StatusUnauthorized || errorCode(rec) != "apple_token_invalid" || e.svc.appleIdentity != nil {
		t.Fatalf("status = %d code = %q", rec.Code, errorCode(rec))
	}
}

func TestAppleNativeRefusesAReplay(t *testing.T) {
	e := newNativeEnv(t, nativeBundleID)
	state, nonce := e.start(t)
	idToken, code := e.sheet(t, appletest.Code{Nonce: nonce})
	if rec := e.finish(state, idToken, code); rec.Code != http.StatusOK {
		t.Fatalf("first finish status = %d: %s", rec.Code, rec.Body)
	}
	e.svc.appleIdentity = nil
	// The same token again, with a fresh code so only the state can refuse it.
	_, fresh := e.sheet(t, appletest.Code{Nonce: nonce})
	rec := e.finish(state, idToken, fresh)
	if rec.Code != http.StatusUnauthorized || errorCode(rec) != "expired_state" || e.svc.appleIdentity != nil {
		t.Fatalf("replay status = %d code = %q", rec.Code, errorCode(rec))
	}
	// Nor can the captured token ride on a new state: its nonce is the old one.
	next, _ := e.start(t)
	_, fresh = e.sheet(t, appletest.Code{Nonce: nonce})
	rec = e.finish(next, idToken, fresh)
	if rec.Code != http.StatusUnauthorized || errorCode(rec) != "apple_token_invalid" || e.svc.appleIdentity != nil {
		t.Fatalf("replay on a new state status = %d code = %q", rec.Code, errorCode(rec))
	}
}

func TestAppleNativeRefusesACodeForAnotherSubject(t *testing.T) {
	e := newNativeEnv(t, nativeBundleID)
	state, nonce := e.start(t)
	idToken, code := e.sheet(t, appletest.Code{Nonce: nonce, ExchangedSub: "001.someone.else"})
	rec := e.finish(state, idToken, code)
	if rec.Code != http.StatusUnauthorized || e.svc.appleIdentity != nil {
		t.Fatalf("status = %d identity = %+v", rec.Code, e.svc.appleIdentity)
	}
	if len(e.svc.dropped) != 1 || !strings.HasPrefix(e.svc.dropped[0], "native:"+nativeBundleID+":") {
		t.Fatalf("dropped = %v: the mismatched authorization must be revoked", e.svc.dropped)
	}
}

func TestAppleNativeRefusesAWebState(t *testing.T) {
	e := newNativeEnv(t, nativeBundleID)
	state, nonce, _ := startApple(t, e.h, "cv="+strings.Repeat("a", 43))
	idToken, code := e.sheet(t, appletest.Code{Nonce: nonce})
	rec := e.finish(state, idToken, code)
	if rec.Code != http.StatusUnauthorized || e.svc.appleIdentity != nil {
		t.Fatalf("status = %d: a web state must not finish the native flow", rec.Code)
	}
}

func TestAppleNativeStartIsMeteredLikeTheWebStart(t *testing.T) {
	e := newNativeEnv(t, nativeBundleID)
	e.start(t)
	e.start(t) // StartSourceRate is 2 a minute in the test config
	rec := e.post(e.h.AppleNativeStart, "/api/v1/auth/sso/apple/native/start", "")
	if rec.Code != http.StatusTooManyRequests || rec.Header().Get("Retry-After") == "" {
		t.Fatalf("third start status = %d", rec.Code)
	}
}

func TestAppleNativeUnavailableWithoutABundleID(t *testing.T) {
	e := newNativeEnv(t)
	rec := e.post(e.h.AppleNativeStart, "/api/v1/auth/sso/apple/native/start", "")
	if rec.Code != http.StatusServiceUnavailable || errorCode(rec) != "apple_native_unavailable" {
		t.Fatalf("start status = %d code = %q", rec.Code, errorCode(rec))
	}
	rec = e.finish(strings.Repeat("a", 43), "x.y.z", "code")
	if rec.Code != http.StatusServiceUnavailable || errorCode(rec) != "apple_native_unavailable" {
		t.Fatalf("finish status = %d code = %q", rec.Code, errorCode(rec))
	}
	off := testAuthHandler(&fakeAuthService{})
	rec = e.post(off.AppleNativeStart, "/api/v1/auth/sso/apple/native/start", "")
	if rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("no apple at all: status = %d", rec.Code)
	}
}

func TestAppleNativeRefusesBadBodies(t *testing.T) {
	e := newNativeEnv(t, nativeBundleID)
	for name, body := range map[string]string{
		"short state":   `{"state":"abc","identity_token":"x","authorization_code":"c"}`,
		"no token":      `{"state":"` + strings.Repeat("a", 43) + `","authorization_code":"c"}`,
		"no code":       `{"state":"` + strings.Repeat("a", 43) + `","identity_token":"x"}`,
		"unknown field": `{"state":"` + strings.Repeat("a", 43) + `","identity_token":"x","authorization_code":"c","sub":"me"}`,
	} {
		rec := e.post(e.h.AppleNativeFinish, "/api/v1/auth/sso/apple/native", body)
		if rec.Code != http.StatusBadRequest {
			t.Errorf("%s: status = %d", name, rec.Code)
		}
	}
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/sso/apple/native/start", nil)
	req.Header.Set("Origin", "https://evil.example.com")
	rec := httptest.NewRecorder()
	e.h.AppleNativeStart(rec, req)
	if rec.Code != http.StatusForbidden {
		t.Errorf("foreign origin start: status = %d", rec.Code)
	}
}
