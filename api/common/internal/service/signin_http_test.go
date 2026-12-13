package service_test

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"html"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/http/httptest"
	"net/url"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

type noGoogle struct{}

func (noGoogle) AuthorizeURL(string, string, string) string { return "https://google.invalid" }
func (noGoogle) ExchangeCode(context.Context, string, string, string) (*auth.Identity, error) {
	return nil, io.EOF
}

// httpEnv is the sign-in HTTP surface on a real handler, service and database,
// with the local test Apple behind it.
type httpEnv struct {
	*signinEnv
	srv    *httptest.Server
	client *http.Client
}

func httpSetup(t *testing.T) *httpEnv {
	t.Helper()
	e := signinSetup(t)
	mux := http.NewServeMux()
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	cfg := e.s.Config
	cfg.WebURL = srv.URL
	cfg.CORSOrigins = []string{srv.URL}
	cfg.AppReturnURLs = []string{"apparule://app"}
	cfg.Auth.SessionCookieName, cfg.Auth.OAuthStateCookie = "sess", "state"
	cfg.Auth.StartSourceRate, cfg.Auth.StartGlobalRate, cfg.Auth.StartSourcePending, cfg.Auth.StartGlobalPending = 20, 100, 20, 100

	// The Apple client must redirect back to this server's callback.
	pem, _ := e.issuer.ClientKeyPEM()
	apple, err := auth.NewApple(auth.AppleConfig{ClientID: e.issuer.ClientID, TeamID: e.issuer.TeamID, KeyID: e.issuer.KeyID,
		PrivateKey: pem, RedirectURI: srv.URL + "/api/v1/auth/sso/apple/callback", BaseURL: e.issuer.BaseURL})
	if err != nil {
		t.Fatal(err)
	}
	e.s.Apple = apple
	sso := handler.NewAuthHandler(cfg, e.s, ratelimit.NewMemorySSOStore(), noGoogle{}).WithApple(apple)
	mux.HandleFunc("GET /api/v1/auth/sso/apple", sso.AppleLogin)
	mux.HandleFunc("POST /api/v1/auth/sso/apple/callback", sso.AppleCallback)
	mux.HandleFunc("POST /api/v1/auth/sso/exchange", sso.ExchangeSSOHandoff)
	mux.HandleFunc("POST /api/v1/auth/email/code", sso.EmailCodeRequest)
	mux.HandleFunc("POST /api/v1/auth/email/verify", sso.EmailCodeVerify)
	api := http.NewServeMux()
	api.HandleFunc("GET /api/v1/me", (&handler.Handlers{S: e.s}).Me)
	api.HandleFunc("POST /api/v1/me/deletion", (&handler.Handlers{S: e.s}).RequestDeletion)
	mux.Handle("/api/v1/", middleware.Authenticate(cfg, e.s)(api))

	jar, _ := cookiejar.New(nil)
	client := &http.Client{Jar: jar, Timeout: 20 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	return &httpEnv{signinEnv: e, srv: srv, client: client}
}

func (h *httpEnv) do(t *testing.T, req *http.Request) (*http.Response, string) {
	t.Helper()
	resp, err := h.client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	b, _ := io.ReadAll(resp.Body)
	return resp, string(b)
}

func (h *httpEnv) get(t *testing.T, target string, hdr ...string) (*http.Response, string) {
	req, _ := http.NewRequest(http.MethodGet, target, nil)
	for i := 0; i+1 < len(hdr); i += 2 {
		req.Header.Set(hdr[i], hdr[i+1])
	}
	return h.do(t, req)
}

func (h *httpEnv) postJSON(t *testing.T, target, body string, hdr ...string) (*http.Response, string) {
	req, _ := http.NewRequest(http.MethodPost, target, strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	for i := 0; i+1 < len(hdr); i += 2 {
		req.Header.Set(hdr[i], hdr[i+1])
	}
	return h.do(t, req)
}

func newVerifier(t *testing.T) (verifier, challenge string) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		t.Fatal(err)
	}
	verifier = base64.RawURLEncoding.EncodeToString(b)
	return verifier, auth.PKCEChallengeS256(verifier)
}

var inputRe = regexp.MustCompile(`<input type="hidden" name="([^"]*)" value="([^"]*)">`)

// appleRound runs start, the issuer's page and the form_post back, and returns
// the callback's response and the form the issuer posted.
func (h *httpEnv) appleRound(t *testing.T, challenge string, tamper func(url.Values)) (*http.Response, url.Values) {
	t.Helper()
	start, _ := h.get(t, h.srv.URL+"/api/v1/auth/sso/apple?cv="+challenge)
	if start.StatusCode != http.StatusTemporaryRedirect {
		t.Fatalf("start status = %d", start.StatusCode)
	}
	page, body := h.get(t, start.Header.Get("Location"))
	if page.StatusCode != http.StatusOK {
		t.Fatalf("issuer authorize status = %d: %s", page.StatusCode, body)
	}
	form := url.Values{}
	for _, m := range inputRe.FindAllStringSubmatch(body, -1) {
		form.Set(html.UnescapeString(m[1]), html.UnescapeString(m[2]))
	}
	action := regexp.MustCompile(`action="([^"]*)"`).FindStringSubmatch(body)
	if action == nil {
		t.Fatalf("no form action in %s", body)
	}
	if tamper != nil {
		tamper(form)
	}
	req, _ := http.NewRequest(http.MethodPost, html.UnescapeString(action[1]), strings.NewReader(form.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("Origin", h.issuer.BaseURL)
	resp, _ := h.do(t, req)
	return resp, form
}

func (h *httpEnv) exchange(t *testing.T, handoff, verifier string) (*http.Response, string) {
	return h.postJSON(t, h.srv.URL+"/api/v1/auth/sso/exchange", `{"handoff":"`+handoff+`","verifier":"`+verifier+`"}`)
}

func (h *httpEnv) me(t *testing.T, token string) map[string]any {
	resp, body := h.get(t, h.srv.URL+"/api/v1/me", "Authorization", "Bearer "+token)
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("GET /me = %d: %s", resp.StatusCode, body)
	}
	var out map[string]any
	_ = json.Unmarshal([]byte(body), &out)
	return out
}

func TestAppleSignInEndToEndOverHTTP(t *testing.T) {
	h := httpSetup(t)
	verifier, challenge := newVerifier(t)

	cb, _ := h.appleRound(t, challenge, nil)
	loc := cb.Header.Get("Location")
	if cb.StatusCode != http.StatusFound || !strings.HasPrefix(loc, h.srv.URL+"/auth/callback?handoff=") {
		t.Fatalf("callback = %d %q", cb.StatusCode, loc)
	}
	handoff := strings.TrimPrefix(loc, h.srv.URL+"/auth/callback?handoff=")

	// The handoff is bound to the starting client's verifier.
	if resp, _ := h.exchange(t, handoff, strings.Repeat("w", 43)); resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("exchange with the wrong verifier = %d", resp.StatusCode)
	}
	resp, body := h.exchange(t, handoff, verifier)
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("exchange = %d: %s", resp.StatusCode, body)
	}
	var session struct {
		AccessToken string `json:"access_token"`
	}
	_ = json.Unmarshal([]byte(body), &session)
	me := h.me(t, session.AccessToken)
	if me["email"] != "apple.tester@example.com" || me["display_name"] != "Ada Tester" {
		t.Fatalf("me = %v", me)
	}

	// A second sign-in gets no name from Apple and lands on the same account.
	v2, c2 := newVerifier(t)
	cb2, form := h.appleRound(t, c2, nil)
	if form.Get("user") != "" {
		t.Fatal("the test issuer sent the name twice")
	}
	handoff2 := strings.TrimPrefix(cb2.Header.Get("Location"), h.srv.URL+"/auth/callback?handoff=")
	_, body2 := h.exchange(t, handoff2, v2)
	var s2 struct {
		AccessToken string `json:"access_token"`
	}
	_ = json.Unmarshal([]byte(body2), &s2)
	if again := h.me(t, s2.AccessToken); again["id"] != me["id"] || again["display_name"] != "Ada Tester" {
		t.Fatalf("second sign-in: %v", again)
	}

	// The in-app deletion only flags the account: Apple is told at the purge.
	req, _ := http.NewRequest(http.MethodPost, h.srv.URL+"/api/v1/me/deletion", nil)
	req.Header.Set("Authorization", "Bearer "+s2.AccessToken)
	del, delBody := h.do(t, req)
	if del.StatusCode != http.StatusOK || !strings.Contains(delBody, "deletion_pending") {
		t.Fatalf("deletion = %d: %s", del.StatusCode, delBody)
	}
	if n := len(h.issuer.Revoked()); n != 0 {
		t.Fatalf("apple revocations = %d at request time, want 0", n)
	}

	// Signing in again inside the 30 days changes the user's mind: the same
	// account comes back, active.
	v3, c3 := newVerifier(t)
	cb3, _ := h.appleRound(t, c3, nil)
	handoff3 := strings.TrimPrefix(cb3.Header.Get("Location"), h.srv.URL+"/auth/callback?handoff=")
	if handoff3 == cb3.Header.Get("Location") {
		t.Fatalf("sign-in after deletion went to %q", cb3.Header.Get("Location"))
	}
	_, body3 := h.exchange(t, handoff3, v3)
	var s3 struct {
		AccessToken string `json:"access_token"`
	}
	_ = json.Unmarshal([]byte(body3), &s3)
	if back := h.me(t, s3.AccessToken); back["id"] != me["id"] || back["deletion_state"] != "active" {
		t.Fatalf("after cancelling: %v", back)
	}
}

func TestAppleCallbackOverHTTPRefusals(t *testing.T) {
	h := httpSetup(t)
	_, challenge := newVerifier(t)

	t.Run("tampered state", func(t *testing.T) {
		cb, _ := h.appleRound(t, challenge, func(f url.Values) { f.Set("state", "x"+f.Get("state")) })
		if l := cb.Header.Get("Location"); !strings.Contains(l, "error=invalid_state") {
			t.Fatalf("location = %q", l)
		}
	})
	t.Run("replayed callback", func(t *testing.T) {
		_, c := newVerifier(t)
		start, _ := h.get(t, h.srv.URL+"/api/v1/auth/sso/apple?cv="+c)
		_, page := h.get(t, start.Header.Get("Location"))
		form := url.Values{}
		for _, m := range inputRe.FindAllStringSubmatch(page, -1) {
			form.Set(html.UnescapeString(m[1]), html.UnescapeString(m[2]))
		}
		post := func() *http.Response {
			req, _ := http.NewRequest(http.MethodPost, h.srv.URL+"/api/v1/auth/sso/apple/callback", strings.NewReader(form.Encode()))
			req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
			resp, _ := h.do(t, req)
			return resp
		}
		if first := post(); !strings.Contains(first.Header.Get("Location"), "handoff=") {
			t.Fatalf("first callback went to %q", first.Header.Get("Location"))
		}
		if second := post(); !strings.Contains(second.Header.Get("Location"), "error=") {
			t.Fatalf("a replayed callback went to %q", second.Header.Get("Location"))
		}
	})
	t.Run("code the issuer does not know", func(t *testing.T) {
		cb, _ := h.appleRound(t, challenge, func(f url.Values) { f.Set("code", "forged") })
		if l := cb.Header.Get("Location"); !strings.Contains(l, "error=sso_failed") {
			t.Fatalf("location = %q", l)
		}
	})
	t.Run("user cancelled at Apple", func(t *testing.T) {
		_, c := newVerifier(t)
		start, _ := h.get(t, h.srv.URL+"/api/v1/auth/sso/apple?cv="+c)
		loc, _ := url.Parse(start.Header.Get("Location"))
		q := loc.Query()
		q.Set("test_denied", "1")
		loc.RawQuery = q.Encode()
		_, page := h.get(t, loc.String())
		form := url.Values{}
		for _, m := range inputRe.FindAllStringSubmatch(page, -1) {
			form.Set(html.UnescapeString(m[1]), html.UnescapeString(m[2]))
		}
		req, _ := http.NewRequest(http.MethodPost, h.srv.URL+"/api/v1/auth/sso/apple/callback", strings.NewReader(form.Encode()))
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		resp, _ := h.do(t, req)
		if l := resp.Header.Get("Location"); !strings.Contains(l, "error=access_denied") {
			t.Fatalf("location = %q", l)
		}
	})
}

func TestEmailCodeSignInEndToEndOverHTTP(t *testing.T) {
	h := httpSetup(t)
	resp, body := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/code", `{"email":"Grace@Example.com","binding":"`+owner+`"}`, "Origin", h.srv.URL)
	if resp.StatusCode != http.StatusAccepted || !strings.Contains(body, `"expires_in":600`) {
		t.Fatalf("request = %d: %s", resp.StatusCode, body)
	}
	if again, _ := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/code", `{"email":"grace@example.com","binding":"`+owner+`"}`); again.StatusCode != http.StatusTooManyRequests || again.Header.Get("Retry-After") != "30" {
		t.Fatalf("immediate repeat = %d retry-after %q", again.StatusCode, again.Header.Get("Retry-After"))
	}
	code := h.mail.lastCode(t)

	if bad, _ := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/verify", `{"email":"grace@example.com","code":"abcdef","binding":"`+owner+`"}`); bad.StatusCode != http.StatusUnauthorized {
		t.Fatalf("malformed code = %d", bad.StatusCode)
	}
	if foreign, _ := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/verify", `{"email":"grace@example.com","code":"`+code+`","binding":"`+owner+`"}`, "Origin", "https://evil.example.com"); foreign.StatusCode != http.StatusForbidden {
		t.Fatalf("foreign origin = %d", foreign.StatusCode)
	}
	if other, _ := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/verify", `{"email":"grace@example.com","code":"`+code+`","binding":"`+bind("someone-else")+`"}`); other.StatusCode != http.StatusUnauthorized {
		t.Fatalf("right code with another binding = %d", other.StatusCode)
	}
	if none, _ := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/verify", `{"email":"grace@example.com","code":"`+code+`"}`); none.StatusCode != http.StatusUnauthorized {
		t.Fatalf("right code with no binding = %d", none.StatusCode)
	}
	if noBinding, _ := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/code", `{"email":"x@example.com"}`); noBinding.StatusCode != http.StatusBadRequest {
		t.Fatalf("request with no binding = %d", noBinding.StatusCode)
	}
	resp, body = h.postJSON(t, h.srv.URL+"/api/v1/auth/email/verify", `{"email":"grace@example.com","code":"`+code+`","binding":"`+owner+`"}`, "Origin", h.srv.URL)
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("verify = %d: %s", resp.StatusCode, body)
	}
	var session struct {
		AccessToken string `json:"access_token"`
	}
	_ = json.Unmarshal([]byte(body), &session)
	var sessionCookie *http.Cookie
	for _, c := range resp.Cookies() {
		if c.Name == "sess" {
			sessionCookie = c
		}
	}
	if sessionCookie == nil || sessionCookie.Value != session.AccessToken || !sessionCookie.HttpOnly {
		t.Fatalf("session cookie = %+v", sessionCookie)
	}
	if me := h.me(t, session.AccessToken); me["email"] != "grace@example.com" {
		t.Fatalf("me = %v", me)
	}
	if replay, _ := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/verify", `{"email":"grace@example.com","code":"`+code+`","binding":"`+owner+`"}`); replay.StatusCode != http.StatusUnauthorized {
		t.Fatalf("replayed code = %d", replay.StatusCode)
	}
}

// A source that has sent its share of wrong codes is refused before the
// database, whatever it sends next, while the person who asked for the code
// redeems it from any other source: a flood from one source costs the owner
// nothing.
func TestEmailVerifyFloodFromOneSourceDoesNotStopTheOwner(t *testing.T) {
	h := httpSetup(t)
	h.s.Config.Auth.TrustedProxyHops = 1
	h.s.Config.Auth.EmailVerifySourceHour = 4
	if resp, body := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/code", `{"email":"grace@example.com","binding":"`+owner+`"}`,
		"X-Forwarded-For", "198.51.100.1"); resp.StatusCode != http.StatusAccepted {
		t.Fatalf("request = %d: %s", resp.StatusCode, body)
	}
	code := h.mail.lastCode(t)
	verify := func(source, code, binding string) int {
		resp, _ := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/verify",
			`{"email":"grace@example.com","code":"`+code+`","binding":"`+binding+`"}`, "X-Forwarded-For", source)
		if resp.StatusCode == http.StatusTooManyRequests && resp.Header.Get("Retry-After") == "" {
			t.Error("a 429 without Retry-After")
		}
		return resp.StatusCode
	}
	for i := 0; i < 4; i++ {
		if got := verify("203.0.113.5", "000000", bind("flooder")); got != http.StatusUnauthorized {
			t.Fatalf("call %d = %d", i, got)
		}
	}
	if got := verify("203.0.113.5", "000000", bind("flooder")); got != http.StatusTooManyRequests {
		t.Fatalf("5th wrong code from one source = %d, want 429", got)
	}
	if got := verify("203.0.113.5", code, owner); got != http.StatusTooManyRequests {
		t.Fatalf("a right code from the flooded source = %d, want 429", got)
	}
	// The flood spent no attempts of the owner's code.
	for _, n := range h.attempts(t, "grace@example.com") {
		if n != 0 {
			t.Fatalf("attempts = %v: a flooder with a foreign binding spent the owner's attempts", h.attempts(t, "grace@example.com"))
		}
	}
	if got := verify("198.51.100.1", code, owner); got != http.StatusOK {
		t.Fatalf("the owner's right code from a source that sent no wrong ones = %d, want 200", got)
	}
}

// Every admitted verify call counts toward the overall circuit breaker: past
// it the service refuses all sources until the window rolls, a right code
// included. It sits far above any real traffic and is the one availability
// exposure left (09-RISKS.md R10).
func TestEmailVerifyOverallBreakerRefusesEverySource(t *testing.T) {
	h := httpSetup(t)
	h.s.Config.Auth.TrustedProxyHops = 1
	h.s.Config.Auth.EmailVerifyGlobalHour = 6
	if resp, body := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/code", `{"email":"grace@example.com","binding":"`+owner+`"}`,
		"X-Forwarded-For", "198.51.100.1"); resp.StatusCode != http.StatusAccepted {
		t.Fatalf("request = %d: %s", resp.StatusCode, body)
	}
	code := h.mail.lastCode(t)
	verify := func(source, code, binding string) int {
		resp, _ := h.postJSON(t, h.srv.URL+"/api/v1/auth/email/verify",
			`{"email":"grace@example.com","code":"`+code+`","binding":"`+binding+`"}`, "X-Forwarded-For", source)
		return resp.StatusCode
	}
	for i := 0; i < 6; i++ { // six sources, one wrong code each, none near its own limit
		if got := verify(fmt.Sprintf("203.0.113.%d", i+10), "000000", bind("flooder")); got != http.StatusUnauthorized {
			t.Fatalf("call %d = %d", i, got)
		}
	}
	if got := verify("198.51.100.1", code, owner); got != http.StatusTooManyRequests {
		t.Fatalf("a right code past the overall breaker = %d, want 429", got)
	}
}
