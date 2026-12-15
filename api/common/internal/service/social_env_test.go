package service_test

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// socialEnv serves the whole HTTP surface through the real router, the real
// handlers and the real session middleware, on the embedded Postgres.
type socialEnv struct {
	*signinEnv
	srv    *httptest.Server
	rooms  *service.MemoryPresence
	tokens map[string]string
}

func socialSetup(t *testing.T) *socialEnv {
	t.Helper()
	e := signinSetup(t)
	e.s.Config.Auth.SessionCookieName = "apparule_session"
	e.s.Presence = service.NewMemoryPresence(e.clock.now)
	h := router.New(&handler.Handlers{S: e.s}, nil, middleware.Authenticate(e.s.Config, e.s), nil,
		func(context.Context) error { return nil }, &handler.Jobs{}, nil)
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)
	return &socialEnv{signinEnv: e, srv: srv, rooms: e.s.Presence.(*service.MemoryPresence), tokens: map[string]string{}}
}

type reply struct {
	Status int
	Header http.Header
	Body   []byte
}

func (r reply) json(t *testing.T) map[string]any {
	t.Helper()
	var m map[string]any
	if err := json.Unmarshal(r.Body, &m); err != nil {
		t.Fatalf("status %d, body is not a JSON object: %q", r.Status, r.Body)
	}
	return m
}

// errCode is the error code of an error envelope, "" for a success.
func (r reply) errCode(t *testing.T) string {
	t.Helper()
	if r.Status < 400 {
		return ""
	}
	e, _ := r.json(t)["error"].(map[string]any)
	code, _ := e["code"].(string)
	return code
}

func (r reply) detail(t *testing.T, key string) any {
	t.Helper()
	e, _ := r.json(t)["error"].(map[string]any)
	d, _ := e["details"].(map[string]any)
	return d[key]
}

func (s *socialEnv) token(t *testing.T, p *service.Principal) string {
	t.Helper()
	if tok, ok := s.tokens[p.AccountID]; ok {
		return tok
	}
	tok, err := s.s.IssueSession(context.Background(), p.AccountID)
	if err != nil {
		t.Fatal(err)
	}
	s.tokens[p.AccountID] = tok
	return tok
}

// call sends a request as who (nil: nobody signed in).
func (s *socialEnv) call(t *testing.T, who *service.Principal, method, path string, body any, headers ...string) reply {
	t.Helper()
	var rd io.Reader
	if body != nil {
		raw, _ := json.Marshal(body)
		rd = bytes.NewReader(raw)
	}
	req, _ := http.NewRequest(method, s.srv.URL+"/api/v1"+path, rd)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if who != nil {
		req.Header.Set("Authorization", "Bearer "+s.token(t, who))
	}
	for i := 0; i+1 < len(headers); i += 2 {
		req.Header.Set(headers[i], headers[i+1])
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(resp.Body)
	return reply{Status: resp.StatusCode, Header: resp.Header, Body: raw}
}

func (s *socialEnv) shopper(t *testing.T, name string) *service.Principal {
	t.Helper()
	return s.signIn(t, "uid-"+name, name+"@example.com")
}

// designer is a designer profile; adult sets the 18 and over band (an unset band is a minor, D72).
func (s *socialEnv) designer(t *testing.T, name string, adult bool) *service.Principal {
	t.Helper()
	p := s.shopper(t, name)
	if _, err := enableAdultDesigner(s.s, context.Background(), p, name, ""); err != nil {
		t.Fatal(err)
	}
	if adult {
		s.band(t, p, "18_plus")
	}
	return s.refresh(t, p)
}

func (s *socialEnv) band(t *testing.T, p *service.Principal, band string) {
	t.Helper()
	s.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = $2, age_checked_at = now() WHERE id = $1`, p.AccountID, band)
		return err
	})
}

func (s *socialEnv) makeStaff(t *testing.T, p *service.Principal) {
	t.Helper()
	s.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET is_staff = true WHERE id = $1`, p.AccountID)
		return err
	})
}

func (s *socialEnv) follow(t *testing.T, who *service.Principal, designer *service.Principal) {
	t.Helper()
	if err := s.s.SetFollow(context.Background(), who, designer.Username, true); err != nil {
		t.Fatal(err)
	}
}

func (s *socialEnv) block(t *testing.T, who, other *service.Principal) {
	t.Helper()
	if err := s.s.SetBlock(context.Background(), who, other.Username, true); err != nil {
		t.Fatal(err)
	}
}

func (s *socialEnv) exec(t *testing.T, sql string, args ...any) {
	t.Helper()
	s.system(t, func(ctx context.Context, tx pgx.Tx) error { _, err := tx.Exec(ctx, sql, args...); return err })
}

func (s *socialEnv) count(t *testing.T, sql string, args ...any) (n int) {
	t.Helper()
	s.system(t, func(ctx context.Context, tx pgx.Tx) error { return tx.QueryRow(ctx, sql, args...).Scan(&n) })
	return n
}

func (s *socialEnv) text(t *testing.T, sql string, args ...any) (v string) {
	t.Helper()
	s.system(t, func(ctx context.Context, tx pgx.Tx) error { return tx.QueryRow(ctx, sql, args...).Scan(&v) })
	return v
}

// notes lists the notification kinds and texts an account holds.
func (s *socialEnv) notes(t *testing.T, p *service.Principal, kind string) []string {
	t.Helper()
	var out []string
	s.system(t, func(ctx context.Context, tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `SELECT text FROM notification WHERE account_id = $1 AND kind = $2 ORDER BY created_at, id`, p.AccountID, kind)
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			var v string
			if err := rows.Scan(&v); err != nil {
				return err
			}
			out = append(out, v)
		}
		return rows.Err()
	})
	return out
}

func iso(t time.Time) string { return t.UTC().Format(time.RFC3339) }

func contains(s, sub string) bool { return strings.Contains(s, sub) }

var _ = repository.ErrNotFound
