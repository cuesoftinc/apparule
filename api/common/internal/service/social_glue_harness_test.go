package service_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// glue serves the real router behind the real session middleware, so every
// safety-feed-glue route is exercised the way the phone calls it.
type glue struct {
	*signinEnv
	srv    *httptest.Server
	tokens map[string]string
}

func glueSetup(t *testing.T) *glue {
	t.Helper()
	e := signinSetup(t)
	h := router.New(&handler.Handlers{S: e.s}, nil, middleware.Authenticate(e.s.Config, e.s), nil,
		func(context.Context) error { return nil }, &handler.Jobs{}, nil)
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)
	return &glue{signinEnv: e, srv: srv, tokens: map[string]string{}}
}

// call sends a request as who (nil: no session) and decodes the JSON answer.
func (g *glue) call(t *testing.T, who *service.Principal, method, path string, body any) (int, map[string]any) {
	t.Helper()
	return g.callWith(t, who, method, path, body, nil)
}

// callWith is call with extra request headers.
func (g *glue) callWith(t *testing.T, who *service.Principal, method, path string, body any, headers map[string]string) (int, map[string]any) {
	t.Helper()
	var rd *bytes.Reader
	if body != nil {
		raw, _ := json.Marshal(body)
		rd = bytes.NewReader(raw)
	} else {
		rd = bytes.NewReader(nil)
	}
	req, _ := http.NewRequest(method, g.srv.URL+"/api/v1"+path, rd)
	req.Header.Set("Content-Type", "application/json")
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	if who != nil {
		tok, ok := g.tokens[who.AccountID]
		if !ok {
			var err error
			if tok, err = g.s.IssueSession(context.Background(), who.AccountID); err != nil {
				t.Fatal(err)
			}
			g.tokens[who.AccountID] = tok
		}
		req.Header.Set("Authorization", "Bearer "+tok)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	var out map[string]any
	_ = json.NewDecoder(resp.Body).Decode(&out)
	return resp.StatusCode, out
}

func glueErrCode(m map[string]any) string {
	if e, ok := m["error"].(map[string]any); ok {
		s, _ := e["code"].(string)
		return s
	}
	return ""
}

func glueItems(t *testing.T, m map[string]any) []map[string]any {
	t.Helper()
	raw, ok := m["items"].([]any)
	if !ok {
		t.Fatalf("items must be a list, not null: %v", m)
	}
	out := make([]map[string]any, len(raw))
	for i, r := range raw {
		out[i] = r.(map[string]any)
	}
	return out
}

func glueIDs(list []map[string]any) []string {
	out := make([]string, len(list))
	for i, it := range list {
		out[i], _ = it["id"].(string)
	}
	return out
}

func (g *glue) exec(t *testing.T, sql string, args ...any) {
	t.Helper()
	g.system(t, func(ctx context.Context, tx pgx.Tx) error { _, err := tx.Exec(ctx, sql, args...); return err })
}

func (g *glue) count(t *testing.T, sql string, args ...any) int {
	t.Helper()
	return scalar[int](t, g.env, sql, args...)
}

// person signs in an account that has answered the age screen as 18 and over.
func (g *glue) person(t *testing.T, name string) *service.Principal {
	t.Helper()
	p := g.signIn(t, "uid-"+name, name+"@example.com")
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "18_plus"}); st != 200 {
		t.Fatalf("age band: %d %v", st, body)
	}
	return g.refresh(t, p)
}

// maker is an adult with a designer profile.
func (g *glue) maker(t *testing.T, name string) *service.Principal {
	t.Helper()
	p := g.person(t, name)
	if _, err := enableAdultDesigner(g.s, context.Background(), p, strings.ToUpper(name[:1])+name[1:], ""); err != nil {
		t.Fatal(err)
	}
	return g.refresh(t, p)
}

// post writes a ready look for the designer, n hours old.
func (g *glue) post(t *testing.T, d *service.Principal, caption string, hoursAgo float64) string {
	t.Helper()
	var id string
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var err error
		id, err = repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: *d.DesignerID, Caption: caption, TurnaroundDays: 7}, nil)
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `UPDATE post SET created_at = now() - make_interval(secs => $2) WHERE id = $1`, id, hoursAgo*3600)
		return err
	})
	return id
}

// reel turns a post into a Reel in the given playback state.
func (g *glue) reel(t *testing.T, id, state string) {
	t.Helper()
	code := any(nil)
	if state == "failed" {
		code = "transcode_failed"
	}
	g.exec(t, `UPDATE post SET kind = 'reel', duration_ms = 12000, playback_state = $2, playback_error_code = $3 WHERE id = $1`, id, state, code)
}

func (g *glue) follow(t *testing.T, who, designer *service.Principal) {
	t.Helper()
	if err := g.s.SetFollow(context.Background(), who, designer.Username, true); err != nil {
		t.Fatal(err)
	}
}

func (g *glue) staff(t *testing.T) *service.Principal {
	t.Helper()
	p := g.person(t, "staff"+uuid.NewString()[:6])
	g.exec(t, `UPDATE account SET is_staff = true WHERE id = $1`, p.AccountID)
	return g.refresh(t, p)
}

// asAccount reads as the account, with row-level security on.
func (g *glue) asAccount(t *testing.T, who *service.Principal, fn func(ctx context.Context, tx pgx.Tx) error) {
	t.Helper()
	if err := g.db.AsAccount(context.Background(), who.AccountID, func(tx pgx.Tx) error { return fn(context.Background(), tx) }); err != nil {
		t.Fatal(err)
	}
}
