package service_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// srEnv serves the real router and session middleware over the integration
// database, as the app calls it.
type srEnv struct {
	*signinEnv
	srv    *httptest.Server
	tokens map[string]string
	seq    int
}

func srSetup(t *testing.T) *srEnv {
	t.Helper()
	e := signinSetup(t)
	h := &handler.Handlers{S: e.s}
	api := router.New(h, nil, middleware.Authenticate(e.s.Config, e.s), nil, func(context.Context) error { return nil }, &handler.Jobs{}, nil)
	srv := httptest.NewServer(api)
	t.Cleanup(srv.Close)
	return &srEnv{signinEnv: e, srv: srv, tokens: map[string]string{}}
}

// srReply is a decoded response.
type srReply struct {
	Status int
	Header http.Header
	Raw    []byte
}

func (r srReply) json(t *testing.T) map[string]any {
	t.Helper()
	var m map[string]any
	if err := json.Unmarshal(r.Raw, &m); err != nil {
		t.Fatalf("not an object (%d): %s", r.Status, r.Raw)
	}
	return m
}

// errCode is the envelope's error code.
func (r srReply) errCode(t *testing.T) string {
	t.Helper()
	e, _ := r.json(t)["error"].(map[string]any)
	c, _ := e["code"].(string)
	return c
}

func (r srReply) errReason(t *testing.T) string {
	t.Helper()
	e, _ := r.json(t)["error"].(map[string]any)
	d, _ := e["details"].(map[string]any)
	s, _ := d["reason"].(string)
	return s
}

func (r srReply) items(t *testing.T) []map[string]any {
	t.Helper()
	raw, _ := r.json(t)["items"].([]any)
	out := make([]map[string]any, len(raw))
	for i, v := range raw {
		out[i], _ = v.(map[string]any)
	}
	return out
}

// call sends a request as who ("" is signed out).
func (e *srEnv) call(t *testing.T, who *service.Principal, method, path string, body any, headers ...string) srReply {
	t.Helper()
	var rd io.Reader
	switch b := body.(type) {
	case nil:
	case string:
		rd = bytes.NewBufferString(b)
	default:
		raw, _ := json.Marshal(b)
		rd = bytes.NewReader(raw)
	}
	req, _ := http.NewRequest(method, e.srv.URL+path, rd)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if who != nil {
		tok, ok := e.tokens[who.AccountID]
		if !ok {
			var err error
			if tok, err = e.s.IssueSession(context.Background(), who.AccountID); err != nil {
				t.Fatal(err)
			}
			e.tokens[who.AccountID] = tok
		}
		req.Header.Set("Authorization", "Bearer "+tok)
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
	return srReply{Status: resp.StatusCode, Header: resp.Header, Raw: raw}
}

// user signs in a regular account.
func (e *srEnv) user(t *testing.T, name string) *service.Principal {
	t.Helper()
	return e.signIn(t, "uid-"+name, name+"@example.com")
}

// designer signs in an account with a designer profile.
func (e *srEnv) designer(t *testing.T, name string) *service.Principal {
	t.Helper()
	p := e.user(t, name)
	if _, err := enableAdultDesigner(e.s, context.Background(), p, name+" Atelier", ""); err != nil {
		t.Fatal(err)
	}
	return e.refresh(t, p)
}

func (e *srEnv) follow(t *testing.T, who, designer *service.Principal) {
	t.Helper()
	if err := e.s.SetFollow(context.Background(), who, designer.Username, true); err != nil {
		t.Fatal(err)
	}
}

func (e *srEnv) exec(t *testing.T, sql string, args ...any) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, sql, args...)
		return err
	})
}

func (e *srEnv) scalar(t *testing.T, sql string, args ...any) (n int) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, sql, args...).Scan(&n)
	})
	return n
}

func (e *srEnv) adult(t *testing.T, p *service.Principal) {
	t.Helper()
	e.exec(t, `UPDATE account SET age_band = '18_plus' WHERE id = $1`, p.AccountID)
}

// upload walks the create-then-upload path of a story or Reel: a ticket
// through the route, the gateway's media.uploaded, and the batch polled until
// ready. durationMS 0 uploads a photo. It returns the media id.
func (e *srEnv) upload(t *testing.T, who *service.Principal, kind string, durationMS int) string {
	t.Helper()
	r := e.call(t, who, "POST", "/api/v1/media/tickets", map[string]any{"kind": kind, "count": 1})
	if r.Status != http.StatusCreated {
		t.Fatalf("ticket %s: %d %s", kind, r.Status, r.Raw)
	}
	b := r.json(t)
	batchID := b["id"].(string)
	jti := claimsOf(t, b["upload"].(map[string]any)["ticket"].(string)).JTI
	e.seq++
	dir := fmt.Sprintf("apparule/test/tmp/%s/%s/%d", kind, batchID, e.seq)
	data := map[string]any{"ticket_id": jti, "account_id": who.AccountID, "target": map[string]string{"kind": kind, "id": batchID}}
	if durationMS == 0 {
		key := dir + "/0.jpg"
		e.store.objects[key] = []byte("photo")
		data["images"] = []any{image(key)}
	} else {
		key, poster := dir+"/0.mp4", dir+"/poster.jpg"
		e.store.objects[key], e.store.objects[poster] = []byte("clip"), []byte("frame")
		data["video"] = map[string]any{
			"object": map[string]any{"bucket": "test", "key": key, "size": 3_000_000, "content_type": "video/mp4"},
			"width":  1080, "height": 1920, "duration_ms": durationMS,
			"poster": map[string]any{"bucket": "test", "key": poster, "content_type": "image/jpeg"},
		}
	}
	e.deliver(t, kafka.EventMediaUploaded, data, e.s.OnMediaUploaded)
	got := e.call(t, who, "GET", "/api/v1/media/batches/"+batchID, nil)
	items := got.items(t)
	if got.Status != 200 || len(items) != 1 {
		t.Fatalf("batch: %d %s", got.Status, got.Raw)
	}
	return items[0]["id"].(string)
}

// story posts a story as who and returns its id.
func (e *srEnv) story(t *testing.T, who *service.Principal, audience string, durationMS int) string {
	t.Helper()
	r := e.postStory(t, who, e.upload(t, who, "story", durationMS), audience)
	if r.Status != http.StatusCreated {
		t.Fatalf("story: %d %s", r.Status, r.Raw)
	}
	return r.json(t)["id"].(string)
}

func (e *srEnv) postStory(t *testing.T, who *service.Principal, mediaID, audience string, extra ...string) srReply {
	t.Helper()
	body := map[string]any{"media_id": mediaID}
	if audience != "" {
		body["audience"] = audience
	}
	return e.call(t, who, "POST", "/api/v1/stories", body, extra...)
}

// reel posts a Reel and returns its id; the post answers 202 processing.
func (e *srEnv) reel(t *testing.T, who *service.Principal, caption string, durationMS int) string {
	t.Helper()
	r := e.postReel(t, who, e.upload(t, who, "reel", durationMS), caption)
	if r.Status != http.StatusAccepted {
		t.Fatalf("reel: %d %s", r.Status, r.Raw)
	}
	return r.json(t)["id"].(string)
}

func (e *srEnv) postReel(t *testing.T, who *service.Principal, mediaID, caption string) srReply {
	t.Helper()
	return e.call(t, who, "POST", "/api/v1/posts", map[string]any{"kind": "reel", "caption": caption,
		"media": []any{map[string]any{"media_id": mediaID, "alt_text": "Runway look"}}})
}

// transcoded delivers api/media's answer for a Reel.
func (e *srEnv) transcoded(t *testing.T, postID, state, requestID string) {
	t.Helper()
	var jobID string
	var duration int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT j.id::text, p.duration_ms FROM media_job j JOIN post p ON p.id = j.post_id WHERE j.post_id = $1`, postID).Scan(&jobID, &duration)
	})
	data := map[string]any{"job_id": jobID, "post_id": postID, "state": state}
	if state == "ready" {
		data["provider_job"] = "ffmpeg-" + jobID
		data["hls_prefix"] = "apparule/test/media/video/" + postID + "/"
		data["poster"] = map[string]any{"bucket": "test", "key": "apparule/test/media/video/" + postID + "/poster.jpg", "content_type": "image/jpeg"}
		data["duration_ms"] = duration
		e.store.objects["apparule/test/media/video/"+postID+"/poster.jpg"] = []byte("poster")
	} else {
		data["error_code"] = "unsupported_codec"
	}
	e.deliverAs(t, kafka.EventMediaTranscodeResult, requestID, data, e.s.OnTranscodeResult)
}

func (e *srEnv) block(t *testing.T, a, b *service.Principal) {
	t.Helper()
	if err := e.s.SetBlock(context.Background(), a, b.Username, true); err != nil {
		t.Fatal(err)
	}
}

func ids(items []map[string]any) []string {
	out := make([]string, len(items))
	for i, it := range items {
		out[i], _ = it["id"].(string)
	}
	return out
}

func hasID(list []string, id string) bool {
	for _, v := range list {
		if v == id {
			return true
		}
	}
	return false
}

var _ = time.Second

// upload2 uploads one image for a composer post and returns its media id.
func (e *srEnv) upload2(t *testing.T, who *service.Principal) string {
	t.Helper()
	r := e.call(t, who, "POST", "/api/v1/media/tickets", map[string]any{"count": 1})
	if r.Status != http.StatusCreated {
		t.Fatalf("ticket: %d %s", r.Status, r.Raw)
	}
	b := r.json(t)
	batchID := b["id"].(string)
	e.seq++
	key := fmt.Sprintf("apparule/test/tmp/post_media/%s/%d/0.jpg", batchID, e.seq)
	e.store.objects[key] = []byte("img")
	e.deliver(t, kafka.EventMediaUploaded, map[string]any{"ticket_id": claimsOf(t, b["upload"].(map[string]any)["ticket"].(string)).JTI,
		"account_id": who.AccountID, "target": map[string]string{"kind": "post_media", "id": batchID}, "images": []any{image(key)}}, e.s.OnMediaUploaded)
	return e.call(t, who, "GET", "/api/v1/media/batches/"+batchID, nil).items(t)[0]["id"].(string)
}
