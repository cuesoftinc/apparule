package service_test

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"strconv"
	"testing"

	"github.com/alicebob/miniredis/v2"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

// callWithHeaders is c.do that keeps the response headers.
func (c *chat) callWithHeaders(t *testing.T, u *chatUser, method, path string, body any) (int, string, map[string]any) {
	t.Helper()
	raw, _ := json.Marshal(body)
	req := httptest.NewRequest(method, "/api/v1"+path, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+u.token)
	rec := httptest.NewRecorder()
	c.h.ServeHTTP(rec, req)
	var out map[string]any
	if rec.Body.Len() > 0 {
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
			t.Fatalf("%s %s: not JSON (%d): %s", method, path, rec.Code, rec.Body)
		}
	}
	return rec.Code, rec.Header().Get("Retry-After"), out
}

func wantRetryAfter(t *testing.T, what string, status int, retryAfter string, out map[string]any) {
	t.Helper()
	wait, err := strconv.Atoi(retryAfter)
	if status != 429 || errCode(out) != "rate_limited" || err != nil || wait < 1 {
		t.Fatalf("%s: %d Retry-After %q %v, want 429 rate_limited with a wait", what, status, retryAfter, out)
	}
}

// Order thread messages are limited to 30 a minute per account, and the
// refusal says when to come back; the other party's allowance is its own.
func TestOrderThreadMessagesAreRateLimited(t *testing.T) {
	c := newChat(t)
	mr := miniredis.RunT(t)
	c.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	kiki, amara := c.user(t, "kiki"), c.designer(t, "amara")
	order := c.order(t, kiki, amara, "requested")
	path := "/requests/" + order + "/messages"

	for i := 0; i < 30; i++ {
		if status, _, out := c.callWithHeaders(t, kiki, "POST", path, map[string]any{"body": fmt.Sprintf("note %d", i)}); status != 201 {
			t.Fatalf("message %d: %d %v", i, status, out)
		}
	}
	status, retry, out := c.callWithHeaders(t, kiki, "POST", path, map[string]any{"body": "one too many"})
	wantRetryAfter(t, "the 31st message", status, retry, out)
	if n := scalar[int64](t, c.env, `SELECT count(*) FROM thread_message WHERE request_id = $1`, order); n != 30 {
		t.Fatalf("a refused message was stored: %d rows", n)
	}
	if status, _, out := c.callWithHeaders(t, amara, "POST", path, map[string]any{"body": "Happy to"}); status != 201 {
		t.Fatalf("the other party has its own allowance: %d %v", status, out)
	}
}

// Reports are limited to 20 an hour per account; the refusal names the wait.
func TestReportsAreRateLimited(t *testing.T) {
	c := newChat(t)
	mr := miniredis.RunT(t)
	c.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	kiki := c.user(t, "kiki")
	report := map[string]any{"subject_kind": "post", "subject_id": "11111111-1111-4111-8111-111111111111", "reason": "spam"}

	for i := 0; i < 20; i++ {
		if status, _, out := c.callWithHeaders(t, kiki, "POST", "/reports", report); status == 429 {
			t.Fatalf("report %d is within the limit: %v", i, out)
		}
	}
	status, retry, out := c.callWithHeaders(t, kiki, "POST", "/reports", report)
	wantRetryAfter(t, "the 21st report", status, retry, out)
}

// Session exports are limited to 20 a day per account; the refusal names the
// wait. The allowance is spent before the session is read.
func TestSessionExportsAreRateLimited(t *testing.T) {
	c := newChat(t)
	mr := miniredis.RunT(t)
	c.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	kiki := c.user(t, "kiki")
	path := "/sessions/22222222-2222-4222-8222-222222222222/exports"

	for i := 0; i < 20; i++ {
		if status, _, out := c.callWithHeaders(t, kiki, "POST", path, map[string]any{"format": "pdf"}); status != 404 {
			t.Fatalf("export %d of a missing session: %d %v", i, status, out)
		}
	}
	status, retry, out := c.callWithHeaders(t, kiki, "POST", path, map[string]any{"format": "pdf"})
	wantRetryAfter(t, "the 21st export", status, retry, out)
}
