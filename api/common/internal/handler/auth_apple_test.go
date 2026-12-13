package handler

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

type fakeApple struct {
	exchangeErr error
	verifyErr   error
	identity    auth.AppleIdentity
	gotNonce    string
	gotCode     string
}

func (f *fakeApple) AuthorizeURL(state, nonce string) string {
	return "https://appleid.example.test/auth/authorize?" + url.Values{"state": {state}, "nonce": {nonce}}.Encode()
}

func (f *fakeApple) ExchangeCode(_ context.Context, code string) (*auth.AppleTokens, error) {
	f.gotCode = code
	if f.exchangeErr != nil {
		return nil, f.exchangeErr
	}
	return &auth.AppleTokens{IDToken: "id-token", RefreshToken: "refresh-1"}, nil
}

func (f *fakeApple) VerifyIDToken(_ context.Context, _, nonce string) (*auth.AppleIdentity, error) {
	f.gotNonce = nonce
	if f.verifyErr != nil {
		return nil, f.verifyErr
	}
	id := f.identity
	return &id, nil
}

func (f *fakeApple) NativeEnabled() bool { return false }

func (f *fakeApple) VerifyNativeIDToken(context.Context, string, string) (*auth.AppleIdentity, string, error) {
	return nil, "", auth.ErrAppleToken
}

func (f *fakeApple) ExchangeNativeCode(context.Context, string, string) (*auth.AppleTokens, error) {
	return nil, auth.ErrAppleExchange
}

func (f *fakeApple) VerifyExchangedIDToken(context.Context, string, string) (*auth.AppleIdentity, error) {
	return nil, auth.ErrAppleToken
}

func appleHandler(svc *fakeAuthService, apple *fakeApple) *AuthHandler {
	return testAuthHandler(svc).WithApple(apple)
}

// startApple runs the start leg and returns the state, nonce and state cookie.
func startApple(t *testing.T, h *AuthHandler, query string) (state, nonce string, cookie *http.Cookie) {
	t.Helper()
	rec := httptest.NewRecorder()
	h.AppleLogin(rec, httptest.NewRequest(http.MethodGet, "/api/v1/auth/sso/apple?"+query, nil))
	if rec.Code != http.StatusTemporaryRedirect {
		t.Fatalf("start status = %d: %s", rec.Code, rec.Body)
	}
	loc, _ := url.Parse(rec.Header().Get("Location"))
	return loc.Query().Get("state"), loc.Query().Get("nonce"), cookieNamed(rec, "state")
}

func applePost(h *AuthHandler, form url.Values, cookie *http.Cookie) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/sso/apple/callback", strings.NewReader(form.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("Origin", "https://appleid.apple.com")
	if cookie != nil {
		req.AddCookie(&http.Cookie{Name: cookie.Name, Value: cookie.Value})
	}
	rec := httptest.NewRecorder()
	h.AppleCallback(rec, req)
	return rec
}

func TestAppleLoginRedirectsWithCrossSiteStateCookie(t *testing.T) {
	h := appleHandler(&fakeAuthService{}, &fakeApple{})
	state, nonce, c := startApple(t, h, "cv="+strings.Repeat("a", 43))
	if state == "" || nonce == "" || nonce == state {
		t.Fatalf("state = %q nonce = %q", state, nonce)
	}
	if c == nil || c.Value != state || !c.HttpOnly || !c.Secure || c.SameSite != http.SameSiteNoneMode {
		t.Fatalf("state cookie = %+v: Apple posts back cross-site, so it must be SameSite=None and Secure", c)
	}
}

func TestAppleLoginRequiresChallengeAndAllowedReturn(t *testing.T) {
	h := appleHandler(&fakeAuthService{}, &fakeApple{})
	for name, q := range map[string]string{
		"no challenge":      "",
		"short challenge":   "cv=abc",
		"foreign return":    "cv=" + strings.Repeat("a", 43) + "&return_to=https://evil.example.com/x",
		"app return, no cv": "return_to=apparule://app",
	} {
		rec := httptest.NewRecorder()
		h.AppleLogin(rec, httptest.NewRequest(http.MethodGet, "/api/v1/auth/sso/apple?"+q, nil))
		if rec.Code != http.StatusBadRequest {
			t.Errorf("%s: status = %d", name, rec.Code)
		}
	}
}

func TestAppleLoginUnavailableWithoutApple(t *testing.T) {
	h := testAuthHandler(&fakeAuthService{})
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/api/v1/auth/sso/apple?cv="+strings.Repeat("a", 43), nil)
	req.Header.Set("Sec-Fetch-Dest", "document")
	h.AppleLogin(rec, req)
	if loc := rec.Header().Get("Location"); !strings.Contains(loc, "/signin?error=apple_unavailable") {
		t.Fatalf("location = %q", loc)
	}
	cb := applePost(h, url.Values{"state": {"s"}, "code": {"c"}}, nil)
	if loc := cb.Header().Get("Location"); !strings.Contains(loc, "error=apple_unavailable") {
		t.Fatalf("callback location = %q", loc)
	}
}

func TestAppleCallbackHappyPath(t *testing.T) {
	svc := &fakeAuthService{}
	apple := &fakeApple{identity: auth.AppleIdentity{Sub: "s1", Email: "a@example.com", EmailVerified: true}}
	h := appleHandler(svc, apple)
	state, nonce, c := startApple(t, h, "cv="+strings.Repeat("a", 43))

	user := `{"name":{"firstName":"Ada","lastName":"Lovelace"},"email":"a@example.com"}`
	rec := applePost(h, url.Values{"state": {state}, "code": {"auth-code"}, "user": {user}}, c)
	if rec.Code != http.StatusFound {
		t.Fatalf("status = %d: %s", rec.Code, rec.Body)
	}
	if want := testWeb + "/auth/callback?handoff=" + strings.Repeat("b", 43); rec.Header().Get("Location") != want {
		t.Fatalf("location = %q, want %q", rec.Header().Get("Location"), want)
	}
	if hc := cookieNamed(rec, oauthHandoffCookie); hc == nil || !hc.HttpOnly {
		t.Fatalf("handoff cookie = %+v", hc)
	}
	if apple.gotNonce != nonce || apple.gotCode != "auth-code" {
		t.Fatalf("verifier saw nonce %q code %q; the sign-in committed to nonce %q", apple.gotNonce, apple.gotCode, nonce)
	}
	id := svc.appleIdentity
	if id == nil || id.Name != "Ada Lovelace" || id.RefreshToken != "refresh-1" {
		t.Fatalf("identity passed to the service = %+v", id)
	}
	if svc.challenge != strings.Repeat("a", 43) {
		t.Fatalf("handoff challenge = %q", svc.challenge)
	}

	// The state is single use.
	replay := applePost(h, url.Values{"state": {state}, "code": {"auth-code"}}, c)
	if loc := replay.Header().Get("Location"); !strings.Contains(loc, "error=expired_state") {
		t.Fatalf("replay location = %q", loc)
	}
}

func TestAppleCallbackRefusals(t *testing.T) {
	tests := []struct {
		name   string
		setup  func(*fakeAuthService, *fakeApple)
		form   func(state string) url.Values
		cookie bool
		want   string
	}{
		{"no state cookie", nil, func(s string) url.Values { return url.Values{"state": {s}, "code": {"c"}} }, false, "missing_state"},
		{"state mismatch", nil, func(string) url.Values { return url.Values{"state": {"other"}, "code": {"c"}} }, true, "invalid_state"},
		{"user cancelled", nil, func(s string) url.Values { return url.Values{"state": {s}, "error": {"user_cancelled_authorize"}} }, true, "access_denied"},
		{"no code", nil, func(s string) url.Values { return url.Values{"state": {s}} }, true, "missing_code"},
		{"code exchange fails", func(_ *fakeAuthService, a *fakeApple) { a.exchangeErr = auth.ErrAppleExchange }, func(s string) url.Values { return url.Values{"state": {s}, "code": {"c"}} }, true, "sso_failed"},
		{"bad identity token", func(_ *fakeAuthService, a *fakeApple) { a.verifyErr = auth.ErrAppleToken }, func(s string) url.Values { return url.Values{"state": {s}, "code": {"c"}} }, true, "sso_failed"},
		{"account disabled", func(f *fakeAuthService, _ *fakeApple) { f.appleErr = auth.ErrAccountDisabled }, func(s string) url.Values { return url.Values{"state": {s}, "code": {"c"}} }, true, "account_disabled"},
		{"linked to another apple id", func(f *fakeAuthService, _ *fakeApple) { f.appleErr = auth.ErrAppleAccountConflict }, func(s string) url.Values { return url.Values{"state": {s}, "code": {"c"}} }, true, "account_conflict"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			svc, apple := &fakeAuthService{}, &fakeApple{identity: auth.AppleIdentity{Sub: "s", Email: "a@example.com"}}
			if tt.setup != nil {
				tt.setup(svc, apple)
			}
			h := appleHandler(svc, apple)
			state, _, c := startApple(t, h, "cv="+strings.Repeat("a", 43))
			if !tt.cookie {
				c = nil
			}
			rec := applePost(h, tt.form(state), c)
			if loc := rec.Header().Get("Location"); !strings.Contains(loc, testWeb+"/signin?error="+tt.want) {
				t.Fatalf("location = %q, want error %s", loc, tt.want)
			}
			if cookieNamed(rec, oauthHandoffCookie) != nil {
				t.Fatal("a refused sign-in must not set a handoff cookie")
			}
		})
	}
}

func TestAppleCallbackRevokesTheTokenOfAnIdentityThatFailed(t *testing.T) {
	svc := &fakeAuthService{}
	h := appleHandler(svc, &fakeApple{verifyErr: auth.ErrAppleToken})
	state, _, c := startApple(t, h, "cv="+strings.Repeat("a", 43))
	applePost(h, url.Values{"state": {state}, "code": {"c"}}, c)
	if len(svc.dropped) != 1 || svc.dropped[0] != "refresh-1" {
		t.Fatalf("dropped = %v, want the refresh token Apple issued", svc.dropped)
	}
	if svc.appleIdentity != nil {
		t.Fatal("a failed identity reached sign-in")
	}
}

func TestAppleCallbackRejectsAGoogleState(t *testing.T) {
	svc := &fakeAuthService{}
	h := appleHandler(svc, &fakeApple{identity: auth.AppleIdentity{Sub: "s"}})
	start := httptest.NewRecorder()
	h.GoogleLogin(start, httptest.NewRequest(http.MethodGet, "/api/v1/auth/sso/google?cv="+strings.Repeat("a", 43), nil))
	c := cookieNamed(start, "state")
	rec := applePost(h, url.Values{"state": {c.Value}, "code": {"c"}}, c)
	if loc := rec.Header().Get("Location"); !strings.Contains(loc, "error=invalid_state") {
		t.Fatalf("location = %q", loc)
	}
	if svc.appleIdentity != nil {
		t.Fatal("a Google state finished an Apple sign-in")
	}
}

func TestAppleCallbackRejectsNonFormBodies(t *testing.T) {
	h := appleHandler(&fakeAuthService{}, &fakeApple{})
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/sso/apple/callback", strings.NewReader(`{"state":"s"}`))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	h.AppleCallback(rec, req)
	if loc := rec.Header().Get("Location"); !strings.Contains(loc, "error=invalid_state") {
		t.Fatalf("location = %q", loc)
	}
}

func TestAppleUserName(t *testing.T) {
	for raw, want := range map[string]string{
		``:         "",
		`not json`: "",
		`{"name":{"firstName":"Ada","lastName":"Lovelace"}}`:             "Ada Lovelace",
		`{"name":{"firstName":"Ada"}}`:                                   "Ada",
		`{"name":{"firstName":"  Ada ","lastName":"\u0007Love\nlace "}}`: "Ada Love lace",
		`{"email":"a@example.com"}`:                                      "",
		`{"name":{"firstName":"` + strings.Repeat("é", 100) + `"}}`:      strings.Repeat("é", 60),
	} {
		if got := appleUserName(raw); got != want {
			t.Errorf("appleUserName(%q) = %q, want %q", raw, got, want)
		}
	}
}

func emailPost(h *AuthHandler, fn http.HandlerFunc, body, origin string) *httptest.ResponseRecorder {
	return emailPostFrom(h, fn, body, origin, "203.0.113.9:4000")
}

func emailPostFrom(h *AuthHandler, fn http.HandlerFunc, body, origin, remote string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/email/x", strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	if origin != "" {
		req.Header.Set("Origin", origin)
	}
	req.RemoteAddr = remote
	rec := httptest.NewRecorder()
	fn(rec, req)
	return rec
}

const testBinding = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

func TestEmailCodeRequest(t *testing.T) {
	svc := &fakeAuthService{}
	h := testAuthHandler(svc)
	rec := emailPost(h, h.EmailCodeRequest, `{"email":"a@example.com","binding":"`+testBinding+`"}`, testWeb)
	if rec.Code != http.StatusAccepted || !strings.Contains(rec.Body.String(), `"expires_in":600`) || !strings.Contains(rec.Body.String(), `"resend_after":30`) {
		t.Fatalf("status = %d: %s", rec.Code, rec.Body)
	}
	if len(svc.codeRequests) != 1 || svc.codeRequests[0] != "a@example.com" || svc.codeSource == "" || svc.codeBinding != testBinding {
		t.Fatalf("service saw %v from %q with binding %q", svc.codeRequests, svc.codeSource, svc.codeBinding)
	}
}

func TestEmailCodeRequestRefusals(t *testing.T) {
	h := testAuthHandler(&fakeAuthService{})
	for name, tt := range map[string]struct {
		body, origin string
		want         int
	}{
		"unknown field":  {`{"email":"a@example.com","x":1}`, testWeb, http.StatusBadRequest},
		"not json":       {`email=a@example.com`, testWeb, http.StatusBadRequest},
		"foreign origin": {`{"email":"a@example.com","binding":"` + testBinding + `"}`, "https://evil.example.com", http.StatusForbidden},
		"oversized":      {`{"email":"` + strings.Repeat("a", maxCodeRequestBody) + `"}`, testWeb, http.StatusBadRequest},
	} {
		if rec := emailPost(h, h.EmailCodeRequest, tt.body, tt.origin); rec.Code != tt.want {
			t.Errorf("%s: status = %d, want %d", name, rec.Code, tt.want)
		}
	}
}

func TestEmailCodeRequestErrorsMapToStatuses(t *testing.T) {
	for name, tt := range map[string]struct {
		err  error
		want int
		hdr  string
	}{
		"invalid email": {service.NewValidationError("A valid email address is required"), http.StatusUnprocessableEntity, ""},
		"rate limited":  {service.NewRateLimitError(45 * 1e9), http.StatusTooManyRequests, "45"},
		"mail down":     {service.NewUnavailableError(), http.StatusServiceUnavailable, ""},
	} {
		h := testAuthHandler(&fakeAuthService{codeErr: tt.err})
		rec := emailPost(h, h.EmailCodeRequest, `{"email":"a@example.com","binding":"`+testBinding+`"}`, testWeb)
		if rec.Code != tt.want || rec.Header().Get("Retry-After") != tt.hdr {
			t.Errorf("%s: status = %d retry-after = %q", name, rec.Code, rec.Header().Get("Retry-After"))
		}
	}
	h := testAuthHandler(&fakeAuthService{codeErr: errors.New("boom")})
	if rec := emailPost(h, h.EmailCodeRequest, `{"email":"a@example.com","binding":"`+testBinding+`"}`, testWeb); rec.Code != http.StatusInternalServerError {
		t.Fatalf("unexpected error status = %d", rec.Code)
	}
}

func TestEmailCodeVerify(t *testing.T) {
	h := testAuthHandler(&fakeAuthService{})
	rec := emailPost(h, h.EmailCodeVerify, `{"email":"a@example.com","code":"123456","binding":"`+testBinding+`"}`, testWeb)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"access_token":"session-token"`) {
		t.Fatalf("status = %d: %s", rec.Code, rec.Body)
	}
	if c := cookieNamed(rec, "sess"); c == nil || c.Value != "session-token" || !c.HttpOnly || c.MaxAge != 3600 {
		t.Fatalf("session cookie = %+v", c)
	}
}

func TestEmailCodeVerifyPassesTheBinding(t *testing.T) {
	svc := &fakeAuthService{}
	h := testAuthHandler(svc)
	if rec := emailPost(h, h.EmailCodeVerify, `{"email":"a@example.com","code":"123456","binding":"`+testBinding+`"}`, testWeb); rec.Code != http.StatusOK {
		t.Fatalf("status = %d: %s", rec.Code, rec.Body)
	}
	if svc.verifyBinding != testBinding {
		t.Fatalf("verify got binding %q", svc.verifyBinding)
	}
}

// A source is refused for the calls that did not redeem a code, not for the
// right ones, and the whole service for its calls: a flood gets 429 and Retry-After and nothing past
// the limit is tried, while a right code from a source that has sent too few
// wrong ones still redeems.
func TestEmailCodeVerifyIsMeteredPerSourceAndOverall(t *testing.T) {
	body := `{"email":"a@example.com","code":"123456","binding":"` + testBinding + `"}`
	t.Run("per source", func(t *testing.T) {
		svc := &fakeAuthService{verifyErr: auth.ErrEmailCodeInvalid}
		h := testAuthHandler(svc)
		for i := 0; i < 3; i++ {
			if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "203.0.113.9:4000"); rec.Code != http.StatusUnauthorized {
				t.Fatalf("call %d = %d", i, rec.Code)
			}
		}
		rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "203.0.113.9:4001")
		if rec.Code != http.StatusTooManyRequests || !strings.Contains(rec.Body.String(), "rate_limited") {
			t.Fatalf("4th call from one source = %d: %s", rec.Code, rec.Body)
		}
		if secs, err := strconv.Atoi(rec.Header().Get("Retry-After")); err != nil || secs < 1 || secs > 3601 {
			t.Fatalf("Retry-After = %q", rec.Header().Get("Retry-After"))
		}
		if svc.verifyCalls != 3 {
			t.Fatalf("the service saw %d calls, want 3: a refused call reached it", svc.verifyCalls)
		}
		if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "198.51.100.7:4000"); rec.Code != http.StatusUnauthorized {
			t.Fatalf("another source = %d: it was limited by the first", rec.Code)
		}
	})
	t.Run("right codes cost a source nothing and another source still redeems", func(t *testing.T) {
		svc := &fakeAuthService{}
		h := testAuthHandler(svc)
		h.cfg.Auth.EmailVerifyGlobalHour = 50
		for i := 0; i < 4; i++ { // more calls than the source's three wrong codes
			if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "203.0.113.9:4000"); rec.Code != http.StatusOK {
				t.Fatalf("right code %d = %d", i, rec.Code)
			}
		}
		svc.verifyErr = auth.ErrEmailCodeInvalid
		for i := 0; i < 3; i++ {
			emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "203.0.113.9:4000")
		}
		svc.verifyErr = nil
		if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "203.0.113.9:4000"); rec.Code != http.StatusTooManyRequests {
			t.Fatalf("a right code from a source with three wrong ones = %d, want 429", rec.Code)
		}
		if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "198.51.100.7:4000"); rec.Code != http.StatusOK {
			t.Fatalf("a right code from another source = %d: a flood from one source stopped it", rec.Code)
		}
	})
	t.Run("a disabled account's right code is not a wrong code", func(t *testing.T) {
		svc := &fakeAuthService{verifyErr: auth.ErrAccountDisabled}
		h := testAuthHandler(svc)
		for i := 0; i < 5; i++ {
			if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "203.0.113.9:4000"); rec.Code != http.StatusForbidden {
				t.Fatalf("call %d = %d", i, rec.Code)
			}
		}
	})
	t.Run("a service failure is not a wrong code", func(t *testing.T) {
		svc := &fakeAuthService{verifyErr: errors.New("database down")}
		h := testAuthHandler(svc)
		for i := 0; i < 5; i++ {
			if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "203.0.113.9:4000"); rec.Code == http.StatusTooManyRequests {
				t.Fatalf("call %d = 429: a failure of ours was counted against the source", i)
			}
		}
	})
	t.Run("overall", func(t *testing.T) {
		svc := &fakeAuthService{verifyErr: auth.ErrEmailCodeInvalid}
		h := testAuthHandler(svc)
		for i := 0; i < 5; i++ {
			if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, fmt.Sprintf("198.51.100.%d:4000", i)); rec.Code != http.StatusUnauthorized {
				t.Fatalf("call %d = %d", i, rec.Code)
			}
		}
		if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "192.0.2.1:4000"); rec.Code != http.StatusTooManyRequests {
			t.Fatalf("6th call overall = %d", rec.Code)
		}
	})
	t.Run("a foreign origin spends nothing", func(t *testing.T) {
		h := testAuthHandler(&fakeAuthService{verifyErr: auth.ErrEmailCodeInvalid})
		for i := 0; i < 10; i++ {
			emailPostFrom(h, h.EmailCodeVerify, body, "https://evil.example.com", "203.0.113.9:4000")
		}
		if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "203.0.113.9:4000"); rec.Code != http.StatusUnauthorized {
			t.Fatalf("after refused cross-origin calls = %d", rec.Code)
		}
	})
	t.Run("a store that cannot count fails closed", func(t *testing.T) {
		svc := &fakeAuthService{}
		h := testAuthHandler(svc)
		h.cfg.Auth.EmailVerifySourceHour = 0 // invalid limits: the store refuses to count
		if rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "203.0.113.9:4000"); rec.Code != http.StatusServiceUnavailable || svc.verifyCalls != 0 {
			t.Fatalf("status = %d, service calls = %d", rec.Code, svc.verifyCalls)
		}
	})
}

// slowWrongVerify answers every verify as a wrong code after a pause, so calls
// from one burst are all in flight together, and counts how many reached it.
type slowWrongVerify struct {
	*fakeAuthService
	calls atomic.Int64
}

func (s *slowWrongVerify) VerifyEmailCode(context.Context, string, string, string) (string, error) {
	s.calls.Add(1)
	time.Sleep(25 * time.Millisecond)
	return "", auth.ErrEmailCodeInvalid
}

// 400 wrong verifies sent at once from one source are counted when admitted, so
// no more than the source's limit reach the service, and the rest are 429.
func TestEmailCodeVerifyBindsAConcurrentBurstFromOneSource(t *testing.T) {
	svc := &slowWrongVerify{fakeAuthService: &fakeAuthService{}}
	h := testAuthHandler(svc.fakeAuthService)
	h.svc = svc
	h.cfg.Auth.EmailVerifySourceHour = 60
	h.cfg.Auth.EmailVerifyGlobalHour = 100_000
	body := `{"email":"a@example.com","code":"123456","binding":"` + testBinding + `"}`
	var unauthorized, limited atomic.Int64
	var wg sync.WaitGroup
	start := make(chan struct{})
	for i := 0; i < 400; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			<-start
			switch rec := emailPostFrom(h, h.EmailCodeVerify, body, testWeb, "203.0.113.9:4000"); rec.Code {
			case http.StatusUnauthorized:
				unauthorized.Add(1)
			case http.StatusTooManyRequests:
				limited.Add(1)
			}
		}()
	}
	close(start)
	wg.Wait()
	if svc.calls.Load() != 60 || unauthorized.Load() != 60 || limited.Load() != 340 {
		t.Fatalf("service calls = %d, 401 = %d, 429 = %d; want 60, 60, 340", svc.calls.Load(), unauthorized.Load(), limited.Load())
	}
}

func TestEmailCodeVerifyRefusals(t *testing.T) {
	for name, tt := range map[string]struct {
		err  error
		want int
		code string
	}{
		"wrong or spent code": {auth.ErrEmailCodeInvalid, http.StatusUnauthorized, "code_invalid"},
		"disabled":            {auth.ErrAccountDisabled, http.StatusForbidden, "account_disabled"},
	} {
		h := testAuthHandler(&fakeAuthService{verifyErr: tt.err})
		rec := emailPost(h, h.EmailCodeVerify, `{"email":"a@example.com","code":"123456","binding":"`+testBinding+`"}`, testWeb)
		if rec.Code != tt.want || !strings.Contains(rec.Body.String(), tt.code) {
			t.Errorf("%s: status = %d body = %s", name, rec.Code, rec.Body)
		}
		if cookieNamed(rec, "sess") != nil {
			t.Errorf("%s: a refused sign-in set the session cookie", name)
		}
	}
}

func TestEmailSourceIsThePeerOrTheTrustedForwardedAddress(t *testing.T) {
	svc := &fakeAuthService{}
	h := testAuthHandler(svc)
	emailPost(h, h.EmailCodeRequest, `{"email":"a@example.com","binding":"`+testBinding+`"}`, testWeb)
	peer := svc.codeSource
	if peer == "" || peer == ratelimit.UnattributedSource {
		t.Fatalf("the peer is the source with no trusted proxy, got %q", peer)
	}
	h.cfg.Auth.TrustedProxyHops = 1
	emailPost(h, h.EmailCodeRequest, `{"email":"a@example.com","binding":"`+testBinding+`"}`, testWeb) // no X-Forwarded-For to read
	if svc.codeSource != ratelimit.UnattributedSource {
		t.Fatalf("an unreadable forwarded address must share one bucket, got %q", svc.codeSource)
	}
}

// The web proxy reaches common through its own egress, so a signed address from
// it names the person behind it; a direct caller cannot write one.
func TestEmailSourceIsTheSignedClientAddressOnlyWhenTheSignatureHolds(t *testing.T) {
	const secret = "0123456789abcdef0123456789abcdef"
	source := func(h *AuthHandler, svc *fakeAuthService, header, xff, remote string) string {
		req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/email/code",
			strings.NewReader(`{"email":"a@example.com","binding":"`+testBinding+`"}`))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Origin", testWeb)
		if header != "" {
			req.Header.Set(ClientAddressHeader, header)
		}
		if xff != "" {
			req.Header.Set("X-Forwarded-For", xff)
		}
		req.RemoteAddr = remote
		h.EmailCodeRequest(httptest.NewRecorder(), req)
		return svc.codeSource
	}
	hash := func(h *AuthHandler, ip string) string {
		req := httptest.NewRequest(http.MethodGet, "/", nil)
		req.RemoteAddr = "10.0.0.1:1"
		req.Header.Set("X-Forwarded-For", ip)
		return h.sourceHash(req)
	}
	svc := &fakeAuthService{}
	h := testAuthHandler(svc)
	h.cfg.Auth.TrustedProxyHops = 1
	h.cfg.Auth.ClientAddressSecret = secret
	now := time.Now()
	web := "198.51.100.77" // the web app's egress, the rightmost hop common sees
	person := hash(h, "203.0.113.50")
	egress := hash(h, web)
	if person == egress {
		t.Fatal("test addresses must differ")
	}
	if got := source(h, svc, SignClientAddress(secret, "203.0.113.50", now), "203.0.113.50, "+web, "10.0.0.1:1"); got != person {
		t.Fatalf("a signed address = %q, want the person's %q", got, person)
	}
	forged := []struct{ name, header string }{
		{"wrong secret", SignClientAddress("another-secret-another-secret-0000", "203.0.113.50", now)},
		{"stale", SignClientAddress(secret, "203.0.113.50", now.Add(-time.Hour))},
		{"from the future", SignClientAddress(secret, "203.0.113.50", now.Add(time.Hour))},
		{"bare address", "203.0.113.50"},
		{"tampered address", strings.Replace(SignClientAddress(secret, "203.0.113.50", now), "203.0.113.50", "203.0.113.51", 1)},
		{"not an address", SignClientAddress(secret, "not-an-ip", now)},
	}
	for _, f := range forged {
		if got := source(h, svc, f.header, "203.0.113.99, "+web, "10.0.0.1:1"); got != egress {
			t.Errorf("%s: source = %q, want the trusted forwarded hop %q: a direct caller wrote its own", f.name, got, egress)
		}
	}
	h.cfg.Auth.ClientAddressSecret = "" // anyone can sign with an empty key
	for _, key := range []string{secret, ""} {
		if got := source(h, svc, SignClientAddress(key, "203.0.113.99", now), "203.0.113.50, "+web, "10.0.0.1:1"); got != egress {
			t.Errorf("with no secret configured an address signed with %q was believed: %q", key, got)
		}
	}
}

// The web app signs the same way (web/src/lib/client-address.test.ts holds the
// same vector).
func TestSignClientAddressMatchesTheWebAppsSignature(t *testing.T) {
	const secret = "0123456789abcdef0123456789abcdef"
	at := time.Unix(1_700_000_000, 0)
	want := "203.0.113.50;1700000000;330417f696de4b6d140c5e79b4a77c7b26aeb4a1a65a0d6679125c764e0c0b09"
	if got := SignClientAddress(secret, "203.0.113.50", at); got != want {
		t.Fatalf("signature = %q, want %q", got, want)
	}
	r := httptest.NewRequest(http.MethodGet, "/", nil)
	r.Header.Set(ClientAddressHeader, want)
	if ip, ok := signedClientIP(r, secret, at); !ok || ip != "203.0.113.50" {
		t.Fatalf("signedClientIP = %q %v", ip, ok)
	}
}

// A web app signing with another secret is the one honest sender whose header
// does not verify: it is said once a minute, and a good header says nothing.
func TestUnverifiedClientAddressIsWarnedAboutOncePerMinute(t *testing.T) {
	const secret = "0123456789abcdef0123456789abcdef"
	var logged bytes.Buffer
	prev := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&logged, nil)))
	lastUnverifiedAddressLog.Store(0)
	t.Cleanup(func() { slog.SetDefault(prev); lastUnverifiedAddressLog.Store(0) })

	h := testAuthHandler(&fakeAuthService{})
	h.cfg.Auth.TrustedProxyHops = 1
	h.cfg.Auth.ClientAddressSecret = secret
	call := func(header string) {
		req := httptest.NewRequest(http.MethodGet, "/", nil)
		req.RemoteAddr = "10.0.0.1:1"
		req.Header.Set("X-Forwarded-For", "198.51.100.77")
		if header != "" {
			req.Header.Set(ClientAddressHeader, header)
		}
		h.sourceHash(req)
	}
	now := time.Now()
	call("")
	call(SignClientAddress(secret, "203.0.113.50", now))
	if logged.Len() != 0 {
		t.Fatalf("no header or a good one was warned about: %s", logged.String())
	}
	bad := SignClientAddress("another-secret-another-secret-0000", "203.0.113.50", now)
	call(bad)
	call(bad)
	call(bad)
	if n := strings.Count(logged.String(), "client address not verified"); n != 1 {
		t.Fatalf("%d warnings for three bad headers in a row, want 1:\n%s", n, logged.String())
	}
	lastUnverifiedAddressLog.Store(now.Add(-2 * time.Minute).UnixNano())
	call(bad)
	if n := strings.Count(logged.String(), "client address not verified"); n != 2 {
		t.Fatalf("%d warnings after the minute passed, want 2", n)
	}
}

// The web app's start-up check: a fresh value signed with common's secret is
// verified, and none, another secret, a stale time or an empty configured
// secret is not.
func TestClientAddressCheckSaysWhetherTheSignatureVerifies(t *testing.T) {
	const secret = "0123456789abcdef0123456789abcdef"
	h := testAuthHandler(&fakeAuthService{})
	h.cfg.Auth.ClientAddressSecret = secret
	now := time.Now()
	ask := func(header string) (int, string) {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/auth/client-address", nil)
		if header != "" {
			req.Header.Set(ClientAddressHeader, header)
		}
		rec := httptest.NewRecorder()
		h.ClientAddressCheck(rec, req)
		return rec.Code, strings.TrimSpace(rec.Body.String())
	}
	if code, body := ask(SignClientAddress(secret, "192.0.2.1", now)); code != http.StatusOK || body != `{"verified":true}` {
		t.Fatalf("a good signature = %d %s", code, body)
	}
	for name, header := range map[string]string{
		"no header":    "",
		"wrong secret": SignClientAddress("another-secret-another-secret-0000", "192.0.2.1", now),
		"stale":        SignClientAddress(secret, "192.0.2.1", now.Add(-time.Hour)),
	} {
		if code, body := ask(header); code != http.StatusOK || body != `{"verified":false}` {
			t.Errorf("%s = %d %s, want verified false", name, code, body)
		}
	}
	h.cfg.Auth.ClientAddressSecret = ""
	if _, body := ask(SignClientAddress("", "192.0.2.1", now)); body != `{"verified":false}` {
		t.Errorf("with no secret configured = %s", body)
	}
}
