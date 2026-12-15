package service_test

import (
	"context"
	"net/http"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// sessionCached is the read-cache harness with the session hook installed as app.New does.
func sessionCached(t *testing.T) *cached {
	t.Helper()
	c := cacheSetup(t)
	repository.SetAuthHook(c.s.ReadCache.BumpAuth)
	t.Cleanup(func() { repository.SetAuthHook(nil) })
	return c
}

// status is GET /me with one fixed token, so the session cache sees the same session twice.
func (c *cached) status(t *testing.T, token string) int {
	t.Helper()
	req, _ := http.NewRequest("GET", c.srv.URL+"/api/v1/me", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	return resp.StatusCode
}

func (c *cached) sessionKeys() (n int) {
	for _, k := range c.mr.Keys() {
		if strings.Contains(k, ":sess:") {
			n++
			if strings.Contains(k, "eyJ") {
				panic("a token is in a cache key")
			}
		}
	}
	return n
}

func (c *cached) token(t *testing.T, p *service.Principal) (string, *auth.Claims) {
	t.Helper()
	tok, err := c.s.IssueSession(context.Background(), p.AccountID)
	if err != nil {
		t.Fatal(err)
	}
	claims, err := auth.ParseToken(c.s.Config.Auth.JWTSecret, tok)
	if err != nil {
		t.Fatal(err)
	}
	return tok, claims
}

// A session is resolved once and reused; the cache never holds the token.
func TestSessionCacheReusesAResolvedSession(t *testing.T) {
	c := sessionCached(t)
	sam := c.person(t, "sam")
	tok, _ := c.token(t, sam)
	before := c.sessionKeys()
	if c.status(t, tok) != 200 || c.sessionKeys() != before+1 {
		t.Fatalf("first request: keys %d -> %d", before, c.sessionKeys())
	}
	// A change the cache is not told about (a raw write that skips TouchAuth) is not seen inside the TTL: proof of a hit.
	c.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, sam.AccountID)
	if c.status(t, tok) != 200 {
		t.Fatal("the second request did not reuse the cached session")
	}
	for _, v := range c.mr.Keys() {
		if s, _ := c.mr.Get(v); strings.Contains(s, tok) {
			t.Fatalf("the token is stored under %s", v)
		}
	}
}

// Every revoke or auth-state change reaches the very next request.
func TestSessionCacheDropsOnEveryAuthChange(t *testing.T) {
	ctx := context.Background()
	for name, change := range map[string]func(t *testing.T, c *cached, p *service.Principal, claims *auth.Claims){
		"sign out this device": func(t *testing.T, c *cached, _ *service.Principal, claims *auth.Claims) {
			if err := c.s.RevokeSessionToken(ctx, claims); err != nil {
				t.Fatal(err)
			}
		},
		"sign out everywhere": func(t *testing.T, c *cached, _ *service.Principal, claims *auth.Claims) {
			if ok, err := c.s.RevokeSession(ctx, claims); err != nil || !ok {
				t.Fatalf("revoke: %v %v", ok, err)
			}
		},
		"suspension": func(t *testing.T, c *cached, p *service.Principal, _ *auth.Claims) {
			if err := c.db.AsSystem(ctx, func(tx pgx.Tx) error { return repository.SuspendAccount(ctx, tx, p.AccountID) }); err != nil {
				t.Fatal(err)
			}
		},
	} {
		t.Run(name, func(t *testing.T) {
			c := sessionCached(t)
			sam := c.person(t, "sam")
			tok, claims := c.token(t, sam)
			if c.status(t, tok) != 200 || c.status(t, tok) != 200 {
				t.Fatal("not signed in")
			}
			change(t, c, sam, claims)
			if st := c.status(t, tok); st == 200 {
				t.Fatalf("%s: the next request was still served from the cached session", name)
			}
		})
	}
}

// A role or the staff flag changes what the next request resolves to.
func TestSessionCacheDropsOnRoleChange(t *testing.T) {
	ctx := context.Background()
	c := sessionCached(t)
	sam := c.person(t, "sam")
	tok, _ := c.token(t, sam)
	c.status(t, tok)
	if err := c.db.AsSystem(ctx, func(tx pgx.Tx) error {
		return repository.SetRole(ctx, tx, sam.AccountID, repository.RoleOrganiser, true)
	}); err != nil {
		t.Fatal(err)
	}
	// The cached principal must carry the new role: read it straight through the service with the same token.
	claims, _ := auth.ParseToken(c.s.Config.Auth.JWTSecret, tok)
	p, err := c.s.ResolveSession(ctx, claims)
	if err != nil || !p.IsOrganiser() {
		t.Fatalf("the cached session missed the new role: %v %+v", err, p)
	}
}

// With Valkey down every request still resolves from the database.
func TestSessionCacheFailsOpen(t *testing.T) {
	c := sessionCached(t)
	sam := c.person(t, "sam")
	tok, claims := c.token(t, sam)
	c.mr.Close()
	if c.status(t, tok) != 200 {
		t.Fatal("a dead Valkey failed a sign-in check")
	}
	if err := c.s.RevokeSessionToken(context.Background(), claims); err != nil {
		t.Fatal(err)
	}
	if c.status(t, tok) == 200 {
		t.Fatal("a revoked session was served with Valkey down")
	}
}

// A deletion request reaches the next resolved session (the account stays signed in, marked as leaving).
func TestSessionCacheDropsOnDeletion(t *testing.T) {
	ctx := context.Background()
	c := sessionCached(t)
	sam := c.person(t, "sam")
	tok, claims := c.token(t, sam)
	c.status(t, tok)
	if err := c.db.AsSystem(ctx, func(tx pgx.Tx) error { return repository.RequestDeletion(ctx, tx, sam.AccountID) }); err != nil {
		t.Fatal(err)
	}
	if p, err := c.s.ResolveSession(ctx, claims); err != nil || !p.DeletionPending {
		t.Fatalf("the cached session missed the deletion request: %v %+v", err, p)
	}
}
