package service_test

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/sessionmint"
)

// handoffSetup is a signed-in account with a fresh handoff behind the real
// exchange handler: the web app's own origin, the real service and database.
type handoffSetup struct {
	*signinEnv
	h         *handler.AuthHandler
	body      string
	cookie    string
	verifier  string
	accountID string
}

func newHandoffSetup(t *testing.T) *handoffSetup {
	t.Helper()
	e := signinSetup(t)
	const web = "https://app.apparule.test"
	e.s.Config.WebURL = web
	e.s.Config.CORSOrigins = []string{web}
	e.s.Config.Auth.SessionCookieName = "sess"
	accountID, err := e.s.SignInApple(context.Background(), &auth.AppleIdentity{Sub: "handoff-1", Name: "Ada Lovelace"})
	if err != nil {
		t.Fatal(err)
	}
	verifier := strings.Repeat("v", 43)
	body, cookie, err := e.s.CreateSSOHandoff(context.Background(), accountID, auth.PKCEChallengeS256(verifier))
	if err != nil {
		t.Fatal(err)
	}
	return &handoffSetup{
		signinEnv: e,
		h:         handler.NewAuthHandler(e.s.Config, e.s, ratelimit.NewMemorySSOStore(), nil),
		body:      body, cookie: cookie, verifier: verifier, accountID: accountID,
	}
}

func (s *handoffSetup) exchangeBody(code, verifier string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/sso/exchange",
		strings.NewReader(`{"handoff":"`+code+`","verifier":"`+verifier+`"}`))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Origin", s.s.Config.WebURL)
	rec := httptest.NewRecorder()
	s.h.ExchangeSSOHandoff(rec, req)
	return rec
}

func (s *handoffSetup) exchangeCookie(code string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/sso/exchange", nil)
	req.Header.Set("Origin", s.s.Config.WebURL)
	req.AddCookie(&http.Cookie{Name: "oauth_handoff", Value: code})
	rec := httptest.NewRecorder()
	s.h.ExchangeSSOHandoff(rec, req)
	return rec
}

func isHandoffInvalid(rec *httptest.ResponseRecorder) bool {
	return rec.Code == http.StatusUnauthorized && strings.Contains(rec.Body.String(), `"handoff_invalid"`)
}

// A handoff code is single use (flows/auth.md §6 acceptance): the first
// exchange signs in, a repeat inside the one-minute replay window returns the
// same session to a browser that lost the response, and every later reuse is
// 401 handoff_invalid, through the real handler, service and database.
func TestAReusedHandoffIsRefusedWithHandoffInvalid(t *testing.T) {
	s := newHandoffSetup(t)
	first := s.exchangeBody(s.body, s.verifier)
	if first.Code != http.StatusOK || !strings.Contains(first.Body.String(), `"access_token"`) {
		t.Fatalf("first exchange = %d: %s", first.Code, first.Body)
	}
	replay := s.exchangeBody(s.body, s.verifier)
	if replay.Code != http.StatusOK || replay.Body.String() != first.Body.String() {
		t.Fatalf("a replay inside the window = %d: %s, want the same session as %s", replay.Code, replay.Body, first.Body)
	}

	s.clock.advance(2 * time.Minute)
	if late := s.exchangeBody(s.body, s.verifier); !isHandoffInvalid(late) {
		t.Fatalf("reuse after the replay window = %d: %s, want 401 handoff_invalid", late.Code, late.Body)
	}
	if cross := s.exchangeCookie(s.cookie); !isHandoffInvalid(cross) {
		t.Fatalf("the cookie half of a spent handoff = %d: %s, want 401 handoff_invalid", cross.Code, cross.Body)
	}
}

func TestAHandoffRedeemedOnOneChannelIsRefusedOnTheOther(t *testing.T) {
	s := newHandoffSetup(t)
	if rec := s.exchangeBody(s.body, s.verifier); rec.Code != http.StatusOK {
		t.Fatalf("body exchange = %d: %s", rec.Code, rec.Body)
	}
	if rec := s.exchangeCookie(s.cookie); !isHandoffInvalid(rec) {
		t.Fatalf("cookie exchange of a handoff the body channel took = %d: %s, want 401 handoff_invalid", rec.Code, rec.Body)
	}
}

func TestAHandoffNeedsItsVerifierAndExpires(t *testing.T) {
	s := newHandoffSetup(t)
	if rec := s.exchangeBody(s.body, strings.Repeat("w", 43)); !isHandoffInvalid(rec) {
		t.Fatalf("wrong verifier = %d: %s, want 401 handoff_invalid", rec.Code, rec.Body)
	}
	if rec := s.exchangeBody(strings.Repeat("z", 43), s.verifier); !isHandoffInvalid(rec) {
		t.Fatalf("unknown code = %d: %s, want 401 handoff_invalid", rec.Code, rec.Body)
	}
	// A wrong verifier does not spend the code: the right one still works.
	if rec := s.exchangeBody(s.body, s.verifier); rec.Code != http.StatusOK {
		t.Fatalf("right verifier after a wrong one = %d: %s", rec.Code, rec.Body)
	}

	expired := newHandoffSetup(t)
	expired.clock.advance(6 * time.Minute)
	if rec := expired.exchangeBody(expired.body, expired.verifier); !isHandoffInvalid(rec) {
		t.Fatalf("an unredeemed handoff after its 5 minutes = %d: %s, want 401 handoff_invalid", rec.Code, rec.Body)
	}
}

// Two first sign-ins of one identity that run at once make one account and
// both answer with it (flows/auth.md §6 acceptance: one ACCOUNT row under the
// concurrent first-login race), whichever provider they came through.
func TestConcurrentFirstSignInsMakeOneAccount(t *testing.T) {
	ctx := context.Background()
	const racers = 8
	run := func(t *testing.T, e *signinEnv, signIn func() (string, error)) []string {
		t.Helper()
		var (
			wg  sync.WaitGroup
			mu  sync.Mutex
			ids []string
		)
		start := make(chan struct{})
		for i := 0; i < racers; i++ {
			wg.Add(1)
			go func() {
				defer wg.Done()
				<-start
				id, err := signIn()
				if err != nil {
					t.Errorf("sign-in: %v", err)
					return
				}
				mu.Lock()
				ids = append(ids, id)
				mu.Unlock()
			}()
		}
		close(start)
		wg.Wait()
		return ids
	}
	oneAccount := func(t *testing.T, e *signinEnv, ids []string) {
		t.Helper()
		if len(ids) != racers {
			t.Fatalf("%d of %d sign-ins answered", len(ids), racers)
		}
		for _, id := range ids {
			if id != ids[0] {
				t.Fatalf("sign-ins answered with different accounts: %v", ids)
			}
		}
		if n := e.accountCount(t); n != 1 {
			t.Fatalf("%d account rows after %d concurrent first sign-ins, want 1", n, racers)
		}
	}

	t.Run("google", func(t *testing.T) {
		e := signinSetup(t)
		ids := run(t, e, func() (string, error) {
			return e.s.SignInGoogle(ctx, &auth.Identity{Sub: "g-race", Email: "race@example.com", Name: "Race Runner"})
		})
		oneAccount(t, e, ids)
	})
	t.Run("apple", func(t *testing.T) {
		e := signinSetup(t)
		ids := run(t, e, func() (string, error) {
			return e.s.SignInApple(ctx, &auth.AppleIdentity{Sub: "a-race", Name: "Race Runner"})
		})
		oneAccount(t, e, ids)
	})
}

// The test-only session command (cmd/mintsession, issue 430): the token it
// signs is the one a sign-in signs, so the API accepts it like any session.
func TestAMintedSessionIsAcceptedLikeASignIn(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	cfg := &sessionmint.Config{DatabaseURL: "unused", JWTSecret: e.s.Config.Auth.JWTSecret, TTL: time.Hour}

	ada, err := sessionmint.Mint(ctx, e.db, cfg, sessionmint.Account{Email: "Ada@Example.test", Username: "ada"}, e.clock.now())
	if err != nil || !ada.Created || ada.Username != "ada" {
		t.Fatalf("mint = %+v, %v", ada, err)
	}
	claims, err := auth.ParseToken(cfg.JWTSecret, ada.Token)
	if err != nil || claims.Subject != ada.AccountID {
		t.Fatalf("claims = %+v, %v", claims, err)
	}
	p, err := e.s.ResolveSession(ctx, claims)
	if err != nil || p.AccountID != ada.AccountID || p.Email != "ada@example.test" || p.DesignerID != nil {
		t.Fatalf("principal = %+v, %v", p, err)
	}
	if ok := e.consentGiven(t, ada.AccountID); !ok {
		t.Fatal("the account has not accepted the terms and privacy policy, so a capture would be refused")
	}

	again, err := sessionmint.Mint(ctx, e.db, cfg, sessionmint.Account{Email: "ada@example.test", Username: "someone-else"}, e.clock.now())
	if err != nil || again.Created || again.AccountID != ada.AccountID || again.Username != "ada" {
		t.Fatalf("a second mint = %+v, %v: want the same account, untouched", again, err)
	}
	if e.accountCount(t) != 1 {
		t.Fatalf("%d accounts, want 1", e.accountCount(t))
	}

	designer, err := sessionmint.Mint(ctx, e.db, cfg, sessionmint.Account{Email: "dee@example.test", Username: "dee", Designer: true}, e.clock.now())
	if err != nil {
		t.Fatal(err)
	}
	claims, _ = auth.ParseToken(cfg.JWTSecret, designer.Token)
	dp, err := e.s.ResolveSession(ctx, claims)
	if err != nil || dp.DesignerID == nil || !dp.KYCVerified {
		t.Fatalf("designer principal = %+v, %v: want a designer with verified payout details", dp, err)
	}

	// A revoke ends a minted session like any other.
	if _, err := e.s.RevokeSession(ctx, ada.AccountID, claims0(t, cfg, ada.Token).SessionEpoch); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.ResolveSession(ctx, claims0(t, cfg, ada.Token)); !errors.Is(err, auth.ErrSessionInvalid) {
		t.Fatalf("a revoked minted session resolved: %v", err)
	}
}

func claims0(t *testing.T, cfg *sessionmint.Config, token string) *auth.Claims {
	t.Helper()
	c, err := auth.ParseToken(cfg.JWTSecret, token)
	if err != nil {
		t.Fatal(err)
	}
	return c
}

func (e *signinEnv) consentGiven(t *testing.T, accountID string) bool {
	t.Helper()
	return e.one(t, `SELECT count(DISTINCT document) FROM consent_record WHERE account_id = $1 AND document IN ('tos','privacy')`, accountID) == 2
}

func TestNoSessionIsMintedForASuspendedOrSeededAccount(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	cfg := &sessionmint.Config{JWTSecret: e.s.Config.Auth.JWTSecret, TTL: time.Hour}
	for name, set := range map[string]string{"suspended": `suspended_at = now()`, "seeded": `seed_set = 'intl-2026-12'`} {
		t.Run(name, func(t *testing.T) {
			email := name + "@apparule.test"
			if _, err := sessionmint.Mint(ctx, e.db, cfg, sessionmint.Account{Email: email}, e.clock.now()); err != nil {
				t.Fatal(err)
			}
			e.execAll(t, []any{`UPDATE account SET ` + set + ` WHERE email = $1`, email})
			if got, err := sessionmint.Mint(ctx, e.db, cfg, sessionmint.Account{Email: email}, e.clock.now()); err == nil {
				t.Fatalf("minted %+v for a %s account", got, name)
			}
		})
	}
}
