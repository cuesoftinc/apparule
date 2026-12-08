package auth_test

import (
	"context"
	"errors"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/auth/appletest"
)

const (
	testClientID = "io.cuesoft.apparule.web.test"
	testNonce    = "nonce-abc"
)

type appleEnv struct {
	issuer *appletest.Issuer
	server *httptest.Server
	apple  *auth.Apple
	clock  *atomic.Int64 // unix seconds
}

func newAppleEnv(t *testing.T) *appleEnv {
	t.Helper()
	iss, err := appletest.New(testClientID, "TESTTEAM01", "TESTKEY001")
	if err != nil {
		t.Fatal(err)
	}
	srv := httptest.NewServer(iss.Handler())
	t.Cleanup(srv.Close)
	iss.BaseURL = srv.URL
	pem, err := iss.ClientKeyPEM()
	if err != nil {
		t.Fatal(err)
	}
	a, err := auth.NewApple(auth.AppleConfig{
		ClientID: testClientID, TeamID: "TESTTEAM01", KeyID: "TESTKEY001", PrivateKey: pem,
		RedirectURI: "http://localhost:3000/api/v1/auth/sso/apple/callback", BaseURL: srv.URL,
		Audiences: []string{"io.cuesoft.apparule"},
	})
	if err != nil {
		t.Fatal(err)
	}
	clock := &atomic.Int64{}
	clock.Store(time.Now().Unix())
	now := func() time.Time { return time.Unix(clock.Load(), 0) }
	a.SetClock(now)
	iss.Now = now
	return &appleEnv{issuer: iss, server: srv, apple: a, clock: clock}
}

func (e *appleEnv) advance(d time.Duration) { e.clock.Add(int64(d / time.Second)) }

func user() appletest.User {
	return appletest.User{Sub: "001.apple.sub", Email: "ada@example.com"}
}

func (e *appleEnv) token(t *testing.T, c appletest.Code) string {
	t.Helper()
	if c.User.Sub == "" {
		c.User = user()
	}
	if c.Nonce == "" {
		c.Nonce = testNonce
	}
	raw, err := e.issuer.IDToken(c)
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

func TestVerifyIDTokenAccepts(t *testing.T) {
	e := newAppleEnv(t)
	id, err := e.apple.VerifyIDToken(context.Background(), e.token(t, appletest.Code{}), testNonce)
	if err != nil {
		t.Fatal(err)
	}
	if id.Sub != "001.apple.sub" || id.Email != "ada@example.com" || !id.EmailVerified || id.PrivateRelay {
		t.Fatalf("identity = %+v", id)
	}
}

func TestVerifyIDTokenReadsRelayAndStringBooleans(t *testing.T) {
	e := newAppleEnv(t)
	u := appletest.User{Sub: "s", Email: "abc123@privaterelay.appleid.com", Relay: true}
	id, err := e.apple.VerifyIDToken(context.Background(), e.token(t, appletest.Code{User: u}), testNonce)
	if err != nil || !id.PrivateRelay || !id.EmailVerified {
		t.Fatalf("id = %+v, err = %v", id, err)
	}
}

func TestVerifyIDTokenRejects(t *testing.T) {
	e := newAppleEnv(t)
	hmacToken := func() string {
		// A token signed HS256 with the public key material as the secret must not pass.
		tok := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
			"iss": e.server.URL, "aud": testClientID, "sub": "s", "nonce": testNonce, "exp": e.clock.Load() + 600,
		})
		tok.Header["kid"] = "test-key-1"
		raw, _ := tok.SignedString([]byte("anything"))
		return raw
	}
	noneToken := func() string {
		tok := jwt.NewWithClaims(jwt.SigningMethodNone, jwt.MapClaims{
			"iss": e.server.URL, "aud": testClientID, "sub": "s", "nonce": testNonce, "exp": e.clock.Load() + 600,
		})
		tok.Header["kid"] = "test-key-1"
		raw, _ := tok.SignedString(jwt.UnsafeAllowNoneSignatureType)
		return raw
	}
	tests := []struct {
		name  string
		raw   string
		nonce string
	}{
		{"bad signature", e.token(t, appletest.Code{OtherKey: true}), testNonce},
		{"wrong audience", e.token(t, appletest.Code{Audience: "com.someone.else"}), testNonce},
		{"wrong issuer", e.token(t, appletest.Code{Issuer: "https://evil.example.com"}), testNonce},
		{"expired", e.token(t, appletest.Code{ExpiresIn: -time.Hour}), testNonce},
		{"wrong nonce", e.token(t, appletest.Code{}), "another-nonce"},
		{"token without nonce", e.token(t, appletest.Code{Nonce: "x"}), ""},
		{"rs384 under the right key", e.token(t, appletest.Code{RS384: true}), testNonce},
		{"hs256 confusion", hmacToken(), testNonce},
		{"alg none", noneToken(), testNonce},
		{"garbage", "not.a.jwt", testNonce},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := e.apple.VerifyIDToken(context.Background(), tt.raw, tt.nonce)
			if !errors.Is(err, auth.ErrAppleToken) {
				t.Fatalf("err = %v, want ErrAppleToken", err)
			}
		})
	}
}

func TestWebAndNativeTokensKeepToTheirOwnAudience(t *testing.T) {
	e := newAppleEnv(t)
	ctx := context.Background()
	native := e.token(t, appletest.Code{Audience: "io.cuesoft.apparule"})
	web := e.token(t, appletest.Code{})
	if _, err := e.apple.VerifyIDToken(ctx, native, testNonce); !errors.Is(err, auth.ErrAppleToken) {
		t.Fatalf("the web flow accepted a bundle id audience: %v", err)
	}
	if _, _, err := e.apple.VerifyNativeIDToken(ctx, web, testNonce); !errors.Is(err, auth.ErrAppleToken) {
		t.Fatalf("the native flow accepted the services id audience: %v", err)
	}
	id, bundle, err := e.apple.VerifyNativeIDToken(ctx, native, testNonce)
	if err != nil || bundle != "io.cuesoft.apparule" || id.Sub != "001.apple.sub" {
		t.Fatalf("native: id = %+v bundle = %q err = %v", id, bundle, err)
	}
}

func TestVerifyNativeIDTokenRejects(t *testing.T) {
	e := newAppleEnv(t)
	native := func(c appletest.Code) string {
		if c.Audience == "" {
			c.Audience = "io.cuesoft.apparule"
		}
		return e.token(t, c)
	}
	for _, tt := range []struct {
		name  string
		raw   string
		nonce string
	}{
		{"wrong audience", native(appletest.Code{Audience: "com.someone.else"}), testNonce},
		{"wrong nonce", native(appletest.Code{}), "another-nonce"},
		{"no nonce to check", native(appletest.Code{}), ""},
		{"expired", native(appletest.Code{ExpiresIn: -time.Hour}), testNonce},
		{"bad signature", native(appletest.Code{OtherKey: true}), testNonce},
	} {
		t.Run(tt.name, func(t *testing.T) {
			if _, _, err := e.apple.VerifyNativeIDToken(context.Background(), tt.raw, tt.nonce); !errors.Is(err, auth.ErrAppleToken) {
				t.Fatalf("err = %v, want ErrAppleToken", err)
			}
		})
	}
}

func TestNativeCodeIsRedeemedAndRevokedAsTheBundleID(t *testing.T) {
	e := newAppleEnv(t)
	e.issuer.NativeClientIDs = []string{"io.cuesoft.apparule"}
	ctx := context.Background()
	code := e.issuer.NewCode(appletest.Code{User: user(), Nonce: testNonce, ClientID: "io.cuesoft.apparule"})
	if _, err := e.apple.ExchangeCode(ctx, code); !errors.Is(err, auth.ErrAppleExchange) {
		t.Fatalf("a native code redeemed as the services id: %v", err)
	}
	code = e.issuer.NewCode(appletest.Code{User: user(), Nonce: testNonce, ClientID: "io.cuesoft.apparule"})
	tokenPosts := e.issuer.Posts("/auth/token")
	if _, err := e.apple.ExchangeNativeCode(ctx, "com.someone.else", code); !errors.Is(err, auth.ErrAppleExchange) {
		t.Fatalf("an unconfigured bundle id redeemed a code: %v", err)
	}
	if n := e.issuer.Posts("/auth/token") - tokenPosts; n != 0 {
		t.Fatalf("a code for an unconfigured bundle id reached Apple's token endpoint %d times, want 0", n)
	}
	tokens, err := e.apple.ExchangeNativeCode(ctx, "io.cuesoft.apparule", code)
	if err != nil {
		t.Fatal(err)
	}
	raw, ok := strings.CutPrefix(tokens.RefreshToken, "native:io.cuesoft.apparule:")
	if !ok {
		t.Fatalf("refresh token %q is not tagged with its bundle id", tokens.RefreshToken)
	}
	if id, err := e.apple.VerifyExchangedIDToken(ctx, tokens.IDToken, "io.cuesoft.apparule"); err != nil || id.Sub != user().Sub {
		t.Fatalf("exchanged token: id = %+v err = %v", id, err)
	}
	// Apple signs tokens for every app; one for a bundle id this deployment
	// does not list is refused even when the caller names that bundle id.
	foreign := e.token(t, appletest.Code{Audience: "com.someone.else"})
	if id, err := e.apple.VerifyExchangedIDToken(ctx, foreign, "com.someone.else"); !errors.Is(err, auth.ErrAppleToken) {
		t.Fatalf("a token for an unconfigured bundle id verified: id = %+v err = %v", id, err)
	}
	if err := e.apple.Revoke(ctx, tokens.RefreshToken); err != nil {
		t.Fatal(err)
	}
	if got := e.issuer.Revoked(); len(got) != 1 || got[0] != raw {
		t.Fatalf("revoked = %v, want the bundle id's token revoked as the bundle id", got)
	}
	for _, stored := range []string{
		"native:com.someone.else:r.x", // a bundle id that is not configured
		"native::r.x",                 // no bundle id
		"native:io.cuesoft.apparule",  // no token after the bundle id
		"native:io.cuesoft.apparule:", // an empty token
	} {
		revokePosts := e.issuer.Posts("/auth/revoke")
		if err := e.apple.Revoke(ctx, stored); err == nil {
			t.Fatalf("%q must not count as revoked", stored)
		}
		if n := e.issuer.Posts("/auth/revoke") - revokePosts; n != 0 {
			t.Fatalf("%q was sent to Apple %d times, want 0", stored, n)
		}
	}
}

func TestKeysAreCachedAndRefetchedOnRotation(t *testing.T) {
	e := newAppleEnv(t)
	ctx := context.Background()
	for range 3 {
		if _, err := e.apple.VerifyIDToken(ctx, e.token(t, appletest.Code{}), testNonce); err != nil {
			t.Fatal(err)
		}
	}
	if n := e.issuer.KeyFetches(); n != 1 {
		t.Fatalf("key fetches after 3 verifications = %d, want 1 (cached)", n)
	}

	// A rotation: a token under an unknown key id refetches, once the gap has passed.
	if err := e.issuer.RotateKey("test-key-2"); err != nil {
		t.Fatal(err)
	}
	rotated := e.token(t, appletest.Code{})
	if _, err := e.apple.VerifyIDToken(ctx, rotated, testNonce); err == nil {
		t.Fatal("an unknown key id inside the refetch gap must not verify")
	}
	e.advance(time.Minute)
	if _, err := e.apple.VerifyIDToken(ctx, rotated, testNonce); err != nil {
		t.Fatalf("after the gap the rotated key must verify: %v", err)
	}
	if n := e.issuer.KeyFetches(); n != 2 {
		t.Fatalf("key fetches = %d, want 2", n)
	}

	// Unknown key ids cannot be used to hammer Apple: inside the gap nothing refetches.
	for range 5 {
		_, _ = e.apple.VerifyIDToken(ctx, e.token(t, appletest.Code{OtherKey: false}), testNonce)
	}
	bogus := jwt.NewWithClaims(jwt.SigningMethodRS256, jwt.MapClaims{"iss": e.server.URL, "aud": testClientID, "sub": "s", "nonce": testNonce, "exp": e.clock.Load() + 600})
	bogus.Header["kid"] = "never-published"
	e.advance(time.Minute)
	raw, _ := bogus.SignedString(mustRSA(t))
	for range 5 {
		_, _ = e.apple.VerifyIDToken(ctx, raw, testNonce)
	}
	if n := e.issuer.KeyFetches(); n > 3 {
		t.Fatalf("key fetches = %d: an unknown key id refetched more than once inside the gap", n)
	}
}

func TestKeysExpireWithCacheControl(t *testing.T) {
	e := newAppleEnv(t)
	e.issuer.KeysMaxAge = 600
	ctx := context.Background()
	if _, err := e.apple.VerifyIDToken(ctx, e.token(t, appletest.Code{}), testNonce); err != nil {
		t.Fatal(err)
	}
	e.advance(9 * time.Minute)
	if _, err := e.apple.VerifyIDToken(ctx, e.token(t, appletest.Code{}), testNonce); err != nil || e.issuer.KeyFetches() != 1 {
		t.Fatalf("within max-age: err=%v fetches=%d", err, e.issuer.KeyFetches())
	}
	e.advance(2 * time.Minute)
	if _, err := e.apple.VerifyIDToken(ctx, e.token(t, appletest.Code{}), testNonce); err != nil || e.issuer.KeyFetches() != 2 {
		t.Fatalf("past max-age: err=%v fetches=%d", err, e.issuer.KeyFetches())
	}
}

func TestCachedKeysSurviveAnAppleOutage(t *testing.T) {
	e := newAppleEnv(t)
	e.issuer.KeysMaxAge = 600
	ctx := context.Background()
	raw := e.token(t, appletest.Code{})
	if _, err := e.apple.VerifyIDToken(ctx, raw, testNonce); err != nil {
		t.Fatal(err)
	}
	e.server.Close()
	e.advance(time.Hour)
	if _, err := e.apple.VerifyIDToken(ctx, e.token(t, appletest.Code{}), testNonce); err != nil {
		t.Fatalf("a known key must keep verifying through an outage: %v", err)
	}
}

func TestExchangeCodeSendsAValidClientSecret(t *testing.T) {
	e := newAppleEnv(t)
	code := e.issuer.NewCode(appletest.Code{User: user(), Nonce: testNonce})
	tokens, err := e.apple.ExchangeCode(context.Background(), code)
	if err != nil {
		t.Fatal(err)
	}
	if tokens.RefreshToken == "" || tokens.IDToken == "" {
		t.Fatalf("tokens = %+v", tokens)
	}
	if _, err := e.apple.VerifyIDToken(context.Background(), tokens.IDToken, testNonce); err != nil {
		t.Fatal(err)
	}
	// A code is single use.
	if _, err := e.apple.ExchangeCode(context.Background(), code); !errors.Is(err, auth.ErrAppleExchange) {
		t.Fatalf("replayed code err = %v", err)
	}
	if _, err := e.apple.ExchangeCode(context.Background(), "unknown"); !errors.Is(err, auth.ErrAppleExchange) {
		t.Fatalf("unknown code err = %v", err)
	}
}

func TestExchangeRejectedWithAWrongClientKey(t *testing.T) {
	e := newAppleEnv(t)
	other := newAppleEnv(t) // a different EC key and issuer
	pem, _ := other.issuer.ClientKeyPEM()
	a, err := auth.NewApple(auth.AppleConfig{ClientID: testClientID, TeamID: "TESTTEAM01", KeyID: "TESTKEY001", PrivateKey: pem,
		RedirectURI: "http://localhost/cb", BaseURL: e.server.URL})
	if err != nil {
		t.Fatal(err)
	}
	code := e.issuer.NewCode(appletest.Code{User: user(), Nonce: testNonce})
	if _, err := a.ExchangeCode(context.Background(), code); !errors.Is(err, auth.ErrAppleExchange) {
		t.Fatalf("err = %v, want exchange failure", err)
	}
}

func TestRevoke(t *testing.T) {
	e := newAppleEnv(t)
	ctx := context.Background()
	tokens, err := e.apple.ExchangeCode(ctx, e.issuer.NewCode(appletest.Code{User: user(), Nonce: testNonce}))
	if err != nil {
		t.Fatal(err)
	}
	if err := e.apple.Revoke(ctx, tokens.RefreshToken); err != nil {
		t.Fatal(err)
	}
	if got := e.issuer.Revoked(); len(got) != 1 || got[0] != tokens.RefreshToken {
		t.Fatalf("revoked = %v", got)
	}
	// Apple answering invalid_grant for an already-revoked token counts as done.
	if err := e.apple.Revoke(ctx, tokens.RefreshToken); err != nil {
		t.Fatalf("revoking an already revoked token: %v", err)
	}
	e.issuer.FailRevoke(true)
	if err := e.apple.Revoke(ctx, "r.other"); err == nil {
		t.Fatal("a 500 from Apple must be an error")
	}
}

func TestAuthorizeURL(t *testing.T) {
	e := newAppleEnv(t)
	u := e.apple.AuthorizeURL("st", "nn")
	for _, want := range []string{"response_mode=form_post", "scope=name+email", "state=st", "nonce=nn", "client_id=" + testClientID} {
		if !strings.Contains(u, want) {
			t.Errorf("authorize url %q lacks %q", u, want)
		}
	}
}

func TestNewAppleConfigChecks(t *testing.T) {
	e := newAppleEnv(t)
	pem, _ := e.issuer.ClientKeyPEM()
	base := auth.AppleConfig{ClientID: "c", TeamID: "t", KeyID: "k", PrivateKey: pem, RedirectURI: "https://x/cb"}
	for name, mutate := range map[string]func(*auth.AppleConfig){
		"plain http base":  func(c *auth.AppleConfig) { c.BaseURL = "http://appleid.apple.com" },
		"missing team":     func(c *auth.AppleConfig) { c.TeamID = "" },
		"not a pem key":    func(c *auth.AppleConfig) { c.PrivateKey = "nope" },
		"missing redirect": func(c *auth.AppleConfig) { c.RedirectURI = "" },
	} {
		c := base
		mutate(&c)
		if _, err := auth.NewApple(c); err == nil {
			t.Errorf("%s: NewApple accepted it", name)
		}
	}
	if _, err := auth.NewApple(base); err != nil {
		t.Fatalf("default base url: %v", err)
	}
	escaped := base
	escaped.PrivateKey = strings.ReplaceAll(strings.TrimSpace(pem), "\n", `\n`)
	if _, err := auth.NewApple(escaped); err != nil {
		t.Fatalf("a key with escaped newlines: %v", err)
	}
}
