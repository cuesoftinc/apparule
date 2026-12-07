package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// scan reads one value into dest as the system.
func (e *srEnv) scan(t *testing.T, sql string, dest any, args ...any) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error { return tx.QueryRow(ctx, sql, args...).Scan(dest) })
}

// Finding 7: a transcode result may name only the outputs under the Reel's own
// folder in the store's own bucket; anything else fails the job.
func TestSecurityTranscodeResultPathsAreOwned(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	other := e.reel(t, ada, "other", 20_000)
	cases := []struct {
		name         string
		prefix       func(id string) string
		posterKey    func(id string) string
		posterBucket string
		wantState    string
	}{
		{"its own folder", own, func(id string) string { return own(id) + "poster.jpg" }, "test", "ready"},
		{"another reel's folder", func(string) string { return own(other) }, func(id string) string { return own(id) + "poster.jpg" }, "test", "failed"},
		{"a folder outside media", func(string) string { return "apparule/test/avatars/" }, func(id string) string { return own(id) + "poster.jpg" }, "test", "failed"},
		{"a poster in another reel", own, func(string) string { return own(other) + "poster.jpg" }, "test", "failed"},
		{"a poster outside the folder", own, func(string) string { return "apparule/test/avatars/poster.jpg" }, "test", "failed"},
		{"a poster in another bucket", own, func(id string) string { return own(id) + "poster.jpg" }, "elsewhere", "failed"},
	}
	for _, c := range cases {
		id := e.reel(t, ada, c.name, 20_000)
		var jobID string
		e.scan(t, `SELECT j.id::text FROM media_job j WHERE j.post_id = $1`, &jobID, id)
		data := map[string]any{"job_id": jobID, "post_id": id, "state": "ready", "provider_job": "ffmpeg-" + jobID, "hls_prefix": c.prefix(id), "duration_ms": 20_000}
		data["poster"] = map[string]any{"bucket": c.posterBucket, "key": c.posterKey(id), "content_type": "image/jpeg"}
		e.deliverAs(t, kafka.EventMediaTranscodeResult, "tr-"+id, data, e.s.OnTranscodeResult)
		var state string
		e.scan(t, `SELECT playback_state FROM post WHERE id = $1`, &state, id)
		if state != c.wantState {
			t.Errorf("%s: playback_state %q, want %q", c.name, state, c.wantState)
		}
	}
}

func own(postID string) string { return "apparule/test/media/video/" + postID + "/" }

// Finding 4: a view needs only the post id and the watch time; the Reel's own
// stored length decides, every post in the batch is checked, and a huge watch
// time counts once.
func TestSecurityReelViewsServerDecides(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	bea := e.designer(t, "bea")
	viewer := e.user(t, "viewer")
	a := e.reel(t, ada, "a", 20_000)
	b := e.reel(t, bea, "b", 20_000)
	e.transcoded(t, a, "ready", "r-"+a)
	e.transcoded(t, b, "ready", "r-"+b)
	count := func(id string) int { return e.scalar(t, `SELECT view_count FROM post WHERE id = $1`, id) }
	send := func(vs ...map[string]any) {
		if r := e.call(t, viewer, "POST", "/api/v1/posts/"+a+"/views", map[string]any{"views": vs}); r.Status != 204 {
			t.Fatalf("views: %d %s", r.Status, r.Raw)
		}
	}
	e.block(t, bea, viewer)
	send(map[string]any{"post_id": a, "watched_ms": 3_000}, map[string]any{"post_id": b, "watched_ms": 20_000})
	if count(a) != 1 || count(b) != 0 {
		t.Fatalf("a batch counts only what the viewer may see: a=%d b=%d", count(a), count(b))
	}
	e.exec(t, `DELETE FROM reel_view`)
	send(map[string]any{"post_id": a, "watched_ms": 9_000_000_000_000_000_000})
	if count(a) != 2 {
		t.Fatalf("a huge watch time is clamped and counts once: %d", count(a))
	}
	e.exec(t, `DELETE FROM reel_view`)
	send(map[string]any{"post_id": a, "watched_ms": 1, "duration_ms": 1})
	if count(a) != 2 {
		t.Fatalf("a client length of 1 ms must not make 1 ms a view: %d", count(a))
	}
}
