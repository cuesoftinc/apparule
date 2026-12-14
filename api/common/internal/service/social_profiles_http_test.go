package service_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// profileLists serves the three profile list routes through the real
// handlers and session middleware.
type profileLists struct {
	*signinEnv
	srv *httptest.Server
}

func profileListsSetup(t *testing.T) *profileLists {
	t.Helper()
	e := signinSetup(t)
	h := &handler.Handlers{S: e.s}
	api := http.NewServeMux()
	api.HandleFunc("GET /api/v1/profiles/{username}/followers", h.Followers)
	api.HandleFunc("GET /api/v1/profiles/{username}/following", h.Following)
	api.HandleFunc("GET /api/v1/profiles/{username}/posts", h.ProfilePosts)
	srv := httptest.NewServer(middleware.Authenticate(e.s.Config, e.s)(api))
	t.Cleanup(srv.Close)
	return &profileLists{signinEnv: e, srv: srv}
}

// list requests one of the lists as the viewer and returns the status and,
// for a 200, the items.
func (p *profileLists) list(t *testing.T, viewer *service.Principal, handle, kind string) (int, []any) {
	t.Helper()
	token, err := p.s.IssueSession(context.Background(), viewer.AccountID)
	if err != nil {
		t.Fatal(err)
	}
	req, _ := http.NewRequest(http.MethodGet, p.srv.URL+"/api/v1/profiles/"+handle+"/"+kind, nil)
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	var body struct {
		Items []any `json:"items"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&body); err != nil {
		t.Fatalf("%s %s: %v", kind, handle, err)
	}
	if resp.StatusCode == http.StatusOK && body.Items == nil {
		t.Fatalf("%s %s: items must be an empty list, not null", kind, handle)
	}
	return resp.StatusCode, body.Items
}

func TestProfileListsShareTheProfileVisibilityRuleOverHTTP(t *testing.T) {
	p := profileListsSetup(t)
	ctx := context.Background()
	viewer := p.signIn(t, "uid-viewer", "viewer@example.com")
	plain := p.signIn(t, "uid-plain", "plain@example.com")
	designer := p.signIn(t, "uid-designer", "designer@example.com")
	if _, err := enableAdultDesigner(p.s, ctx, designer, "Designer", ""); err != nil {
		t.Fatal(err)
	}
	suspendedPlain := p.signIn(t, "uid-sus-plain", "sus-plain@example.com")
	suspendedDesigner := p.signIn(t, "uid-sus-designer", "sus-designer@example.com")
	if _, err := enableAdultDesigner(p.s, ctx, suspendedDesigner, "Suspended", ""); err != nil {
		t.Fatal(err)
	}
	blockedPlain := p.signIn(t, "uid-blk-plain", "blk-plain@example.com")
	blockedDesigner := p.signIn(t, "uid-blk-designer", "blk-designer@example.com")
	if _, err := enableAdultDesigner(p.s, ctx, blockedDesigner, "Blocked", ""); err != nil {
		t.Fatal(err)
	}
	p.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = '18_plus'`) // everyone here answered 18 or older (D72)
		return err
	})
	p.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET suspended_at = now() WHERE id = ANY($1)`,
			[]string{suspendedPlain.AccountID, suspendedDesigner.AccountID})
		return err
	})
	for _, who := range []*service.Principal{blockedPlain, blockedDesigner} {
		if err := p.s.SetBlock(ctx, viewer, who.Username, true); err != nil {
			t.Fatal(err)
		}
	}
	// A block placed by the profile's own owner hides it too.
	blockerPlain := p.signIn(t, "uid-blr-plain", "blr-plain@example.com")
	if err := p.s.SetBlock(ctx, blockerPlain, viewer.Username, true); err != nil {
		t.Fatal(err)
	}

	for _, kind := range []string{"followers", "following", "posts"} {
		for name, handle := range map[string]string{
			"a regular user":   plain.Username,
			"a designer":       designer.Username,
			"the viewer's own": viewer.Username,
		} {
			if status, items := p.list(t, viewer, handle, kind); status != http.StatusOK || len(items) != 0 {
				t.Fatalf("%s of %s: %d %v, want 200 with an empty list", kind, name, status, items)
			}
		}
		for name, handle := range map[string]string{
			"a missing profile":         "no-such-handle",
			"a suspended regular user":  suspendedPlain.Username,
			"a suspended designer":      suspendedDesigner.Username,
			"a blocked regular user":    blockedPlain.Username,
			"a blocked designer":        blockedDesigner.Username,
			"a user who blocked viewer": blockerPlain.Username,
		} {
			if status, _ := p.list(t, viewer, handle, kind); status != http.StatusNotFound {
				t.Fatalf("%s of %s: %d, want 404", kind, name, status)
			}
		}
	}

	if err := p.s.SetFollow(ctx, viewer, designer.Username, true); err != nil {
		t.Fatal(err)
	}
	if status, items := p.list(t, plain, designer.Username, "followers"); status != http.StatusOK || len(items) != 1 {
		t.Fatalf("followers of a followed designer: %d %v", status, items)
	}
	if status, items := p.list(t, plain, viewer.Username, "following"); status != http.StatusOK || len(items) != 1 {
		t.Fatalf("following of a user who follows a designer: %d %v", status, items)
	}
}
