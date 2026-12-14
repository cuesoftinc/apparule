package service_test

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The messaging tests go through the real router, the session middleware and
// the handlers, on the embedded Postgres as the non-superuser owner, so
// row-level security applies exactly as in the stack.

type ping struct {
	accounts     []string
	conversation string
	message      string
}

type recordedPings struct {
	mu   sync.Mutex
	list []ping
}

func (r *recordedPings) Ping(_ context.Context, accounts []string, conv, message string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.list = append(r.list, ping{append([]string(nil), accounts...), conv, message})
}

func (r *recordedPings) take() []ping {
	r.mu.Lock()
	defer r.mu.Unlock()
	out := r.list
	r.list = nil
	return out
}

type chat struct {
	*env
	h     http.Handler
	pings *recordedPings
}

type chatUser struct {
	*service.Principal
	token string
}

const chatSecret = "test-secret-test-secret-test-secret"

func newChat(t *testing.T) *chat {
	t.Helper()
	e := setup(t)
	cfg := e.s.Config
	cfg.Auth.JWTSecret, cfg.Auth.JWTAccessTTL, cfg.Auth.SessionCookieName = chatSecret, time.Hour, "sess"
	cfg.WebURL = "https://web.test"
	pings := &recordedPings{}
	e.s.Pings = pings
	h := router.New(&handler.Handlers{S: e.s}, nil, middleware.Authenticate(cfg, e.s), nil,
		func(context.Context) error { return nil }, &handler.Jobs{}, nil)
	return &chat{env: e, h: h, pings: pings}
}

func (c *chat) user(t *testing.T, name string) *chatUser {
	t.Helper()
	p := c.signIn(t, "uid-"+name, name+"@example.com")
	var epoch int64
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		st, err := repository.GetSessionState(ctx, tx, p.AccountID)
		epoch = st.Epoch
		return err
	})
	tok, err := auth.IssueToken(chatSecret, time.Hour, p.AccountID, p.Email, epoch, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	return &chatUser{Principal: p, token: tok}
}

func (c *chat) designer(t *testing.T, name string) *chatUser {
	t.Helper()
	u := c.user(t, name)
	if _, err := enableAdultDesigner(c.s, context.Background(), u.Principal, name+" Designs", ""); err != nil {
		t.Fatal(err)
	}
	u.Principal = c.refresh(t, u.Principal)
	return u
}

// do calls the API as u (nil means signed out) and returns the status and the JSON object.
func (c *chat) do(t *testing.T, u *chatUser, method, path string, body any, hdr ...string) (int, map[string]any) {
	t.Helper()
	var rd io.Reader
	if body != nil {
		raw, _ := json.Marshal(body)
		rd = bytes.NewReader(raw)
	}
	req := httptest.NewRequest(method, "/api/v1"+path, rd)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if u != nil {
		req.Header.Set("Authorization", "Bearer "+u.token)
	}
	for i := 0; i+1 < len(hdr); i += 2 {
		req.Header.Set(hdr[i], hdr[i+1])
	}
	rec := httptest.NewRecorder()
	c.h.ServeHTTP(rec, req)
	var out map[string]any
	if rec.Body.Len() > 0 {
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
			t.Fatalf("%s %s: not JSON (%d): %s", method, path, rec.Code, rec.Body)
		}
	}
	return rec.Code, out
}

func (c *chat) rawHeader(t *testing.T, u *chatUser, method, path string, body any, header string) string {
	t.Helper()
	var rd io.Reader
	if body != nil {
		raw, _ := json.Marshal(body)
		rd = bytes.NewReader(raw)
	}
	req := httptest.NewRequest(method, "/api/v1"+path, rd)
	req.Header.Set("Authorization", "Bearer "+u.token)
	rec := httptest.NewRecorder()
	c.h.ServeHTTP(rec, req)
	return rec.Header().Get(header)
}

// errCode reads the stable error code of a response.
func errCode(out map[string]any) string {
	if e, ok := out["error"].(map[string]any); ok {
		s, _ := e["code"].(string)
		return s
	}
	return ""
}

func items(t *testing.T, out map[string]any) []map[string]any {
	t.Helper()
	raw, ok := out["items"].([]any)
	if !ok {
		t.Fatalf("no items list: %v", out)
	}
	list := make([]map[string]any, len(raw))
	for i, r := range raw {
		list[i], _ = r.(map[string]any)
	}
	return list
}

func str(m map[string]any, key string) string {
	s, _ := m[key].(string)
	return s
}

// say sends a text and fails the test unless it is stored.
func (c *chat) say(t *testing.T, u *chatUser, conv, text string) map[string]any {
	t.Helper()
	status, out := c.do(t, u, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": text})
	if status != http.StatusCreated {
		t.Fatalf("send %q: %d %v", text, status, out)
	}
	return out
}

// open starts a direct conversation with a first message.
func (c *chat) open(t *testing.T, from, to *chatUser, text string) string {
	t.Helper()
	status, out := c.do(t, from, "POST", "/conversations", map[string]any{
		"members": []string{to.AccountID}, "message": map[string]any{"kind": "text", "body": text}})
	if status != http.StatusCreated {
		t.Fatalf("open: %d %v", status, out)
	}
	return str(out, "id")
}

func (c *chat) follow(t *testing.T, follower, designer *chatUser) {
	t.Helper()
	if err := c.s.SetFollow(context.Background(), follower.Principal, designer.Username, true); err != nil {
		t.Fatal(err)
	}
}

func (c *chat) sql(t *testing.T, q string, args ...any) {
	t.Helper()
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, q, args...)
		return err
	})
}

func (c *chat) adult(t *testing.T, users ...*chatUser) {
	t.Helper()
	for _, u := range users {
		c.sql(t, `UPDATE account SET age_band = '18_plus' WHERE id = $1`, u.AccountID)
	}
}

// service2 is a story reply input for SendDirect.
func service2(story, body, reaction string) service.MessageInput {
	in := service.MessageInput{Kind: "story_reply", Body: body, Reaction: reaction}
	in.SharedRef = &struct {
		Type string `json:"type"`
		ID   string `json:"id"`
	}{Type: "story", ID: story}
	return in
}
