package service_test

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func (s *socialEnv) state(t *testing.T, requestID string, data map[string]any) {
	t.Helper()
	if data["at"] == nil {
		data["at"] = iso(s.clock.now())
	}
	s.deliverAs(t, kafka.EventLiveState, requestID, data, s.s.OnLiveState)
}

func (s *socialEnv) channelReady(t *testing.T, id, requestID, key string) {
	t.Helper()
	s.state(t, requestID, map[string]any{"stream_id": id, "state": "channel_ready", "provider": "mediamtx", "provider_channel": "live/" + id[:8],
		"ingest": map[string]any{"url": "rtmp://localhost:1935/live/" + id[:8], "stream_key": key}, "playback_manifest": "http://localhost:8888/live/" + id[:8] + "/"})
}

func (s *socialEnv) newLive(t *testing.T, host *service.Principal, title string, extra map[string]any) string {
	t.Helper()
	body := map[string]any{"title": title}
	for k, v := range extra {
		body[k] = v
	}
	r := s.call(t, host, "POST", "/live", body)
	if r.Status != http.StatusCreated {
		t.Fatalf("create live: %d %s", r.Status, r.Body)
	}
	return r.json(t)["id"].(string)
}

// goLive takes a fresh stream through channel, encoder and start.
func (s *socialEnv) goLive(t *testing.T, host *service.Principal, title string) string {
	t.Helper()
	id := s.newLive(t, host, title, nil)
	s.channelReady(t, id, id+":create", "key-"+id[:8]+"-0123456789")
	s.state(t, "", map[string]any{"stream_id": id, "state": "ingest_connected"})
	if r := s.call(t, host, "POST", "/live/"+id+"/start", nil); r.Status != 200 {
		t.Fatalf("start: %d %s", r.Status, r.Body)
	}
	return id
}

func TestLiveHostingRules(t *testing.T) {
	e := socialSetup(t)
	shopper := e.shopper(t, "shopper")
	minor := e.designer(t, "minor", false)
	adult := e.designer(t, "adult", true)
	paused := e.designer(t, "paused", true)
	e.exec(t, `UPDATE account SET live_suspended_until = now() + interval '3 days' WHERE id = $1`, paused.AccountID)
	struck := e.designer(t, "struck", true)
	for i := 0; i < 2; i++ {
		e.exec(t, `INSERT INTO account_strike (account_id, kind, reason) VALUES ($1, 'live_cut', 'x')`, struck.AccountID)
	}
	staff := e.designer(t, "staffer", false)
	e.makeStaff(t, staff)

	for name, c := range map[string]struct {
		who    *service.Principal
		reason string
	}{
		"not a host":   {shopper, "host_required"},
		"a minor":      {minor, "age_band"},
		"a live pause": {paused, "strike"},
		"two cuts":     {struck, "strike"},
	} {
		r := e.call(t, c.who, "POST", "/live", map[string]any{"title": "Fittings"})
		if r.Status != 403 || r.errCode(t) != "forbidden" || r.detail(t, "reason") != c.reason {
			t.Fatalf("%s: %d %s", name, r.Status, r.Body)
		}
	}
	if n := e.count(t, `SELECT count(*) FROM live_stream`); n != 0 {
		t.Fatalf("a refused host left %d streams", n)
	}
	if r := e.call(t, adult, "POST", "/live", map[string]any{"title": ""}); r.Status != 422 {
		t.Fatalf("empty title: %d", r.Status)
	}
	if r := e.call(t, adult, "POST", "/live", map[string]any{"title": strings.Repeat("x", 81)}); r.Status != 422 {
		t.Fatalf("81 characters: %d", r.Status)
	}
	if r := e.call(t, nil, "POST", "/live", map[string]any{"title": "x"}); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}

	// An adult designer, and staff with a profile, host; one open stream each.
	r := e.call(t, adult, "POST", "/live", map[string]any{"title": "Ankara Fittings Live"})
	if r.Status != 201 {
		t.Fatalf("create: %d %s", r.Status, r.Body)
	}
	got := r.json(t)
	if got["status"] != "preparing" || got["title"] != "Ankara Fittings Live" || got["viewers"] != float64(0) || got["comments_slow_mode_s"] != float64(3) {
		t.Fatalf("stream: %v", got)
	}
	if got["ingest"] != nil || got["stream_key"] != nil {
		t.Fatalf("POST /live must not return the ingest key: %v", got)
	}
	if host := got["host"].(map[string]any); host["username"] != adult.Username || host["is_designer"] != true {
		t.Fatalf("host: %v", host)
	}
	asked := e.outbox(t, kafka.EventLiveRequested)
	if len(asked) != 1 || asked[0]["action"] != "create" || asked[0]["host_id"] != *adult.DesignerID || asked[0]["max_seconds"] != float64(14400) {
		t.Fatalf("live.requested: %v", asked)
	}
	if r := e.call(t, adult, "POST", "/live", map[string]any{"title": "Second"}); r.Status != 409 || r.errCode(t) != "live_already_active" {
		t.Fatalf("second open stream: %d %s", r.Status, r.Body)
	} else if !strings.Contains(string(r.Body), got["id"].(string)) {
		t.Fatalf("the refusal must name the open stream: %s", r.Body)
	}
	if r := e.call(t, staff, "POST", "/live", map[string]any{"title": "Staff show"}); r.Status != 201 {
		t.Fatalf("staff with a profile hosts without a band: %d %s", r.Status, r.Body)
	}

	// Far-off streams are scheduled and open no channel; several may wait.
	e.outbox(t, kafka.EventLiveRequested)
	sched := e.designer(t, "sched", true)
	for i := 0; i < 2; i++ {
		r := e.call(t, sched, "POST", "/live", map[string]any{"title": "Later", "scheduled_at": iso(e.clock.now().Add(3 * time.Hour))})
		if r.Status != 201 || r.json(t)["status"] != "scheduled" {
			t.Fatalf("scheduled: %d %s", r.Status, r.Body)
		}
	}
	if n := len(e.outbox(t, kafka.EventLiveRequested)); n != 0 {
		t.Fatalf("a scheduled stream asked the provider for a channel: %d", n)
	}
	soon := e.call(t, e.designer(t, "soon", true), "POST", "/live", map[string]any{"title": "Soon", "scheduled_at": iso(e.clock.now().Add(20 * time.Minute))})
	if soon.Status != 201 || soon.json(t)["status"] != "preparing" {
		t.Fatalf("a start within the hour is preparing: %d %s", soon.Status, soon.Body)
	}
	if r := e.call(t, adult, "POST", "/live", map[string]any{"title": "Past", "scheduled_at": iso(e.clock.now().Add(-time.Minute))}); r.Status != 422 {
		t.Fatalf("scheduled in the past: %d", r.Status)
	}
}

func TestLiveCreateIsIdempotentAndRateLimited(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	r1 := e.call(t, host, "POST", "/live", map[string]any{"title": "One"}, "Idempotency-Key", "k-1")
	r2 := e.call(t, host, "POST", "/live", map[string]any{"title": "One"}, "Idempotency-Key", "k-1")
	if r1.Status != 201 || r2.Status != 200 && r2.Status != 201 || r1.json(t)["id"] != r2.json(t)["id"] {
		t.Fatalf("replay: %d %s / %d %s", r1.Status, r1.Body, r2.Status, r2.Body)
	}
	if n := e.count(t, `SELECT count(*) FROM live_stream`); n != 1 {
		t.Fatalf("a replayed key made %d streams", n)
	}
	if r := e.call(t, host, "POST", "/live", map[string]any{"title": "Other"}, "Idempotency-Key", "k-1"); r.Status != 409 || r.errCode(t) != "idempotency_conflict" {
		t.Fatalf("key reuse with another payload: %d %s", r.Status, r.Body)
	}
	// Ten a day: scheduled streams do not block each other.
	for i := 1; i < 10; i++ {
		if r := e.call(t, host, "POST", "/live", map[string]any{"title": fmt.Sprintf("S%d", i), "scheduled_at": iso(e.clock.now().Add(5 * time.Hour))}); r.Status != 201 {
			t.Fatalf("stream %d: %d %s", i, r.Status, r.Body)
		}
	}
	if n := e.count(t, `SELECT count(*) FROM live_stream`); n != 10 {
		t.Fatalf("%d streams", n)
	}
	r := e.call(t, host, "POST", "/live", map[string]any{"title": "Eleventh"})
	if r.Status != 429 || r.errCode(t) != "rate_limited" || r.Header.Get("Retry-After") == "" {
		t.Fatalf("eleventh in a day: %d %s", r.Status, r.Body)
	}
}

func TestLiveIngestIsShownOnceAndRekeys(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	id := e.newLive(t, host, "Show", nil)
	e.outbox(t, kafka.EventLiveRequested)

	if r := e.call(t, other, "POST", "/live/"+id+"/ingest", nil); r.Status != 404 {
		t.Fatalf("someone else's ingest: %d", r.Status)
	}
	r := e.call(t, host, "POST", "/live/"+id+"/ingest", nil)
	if r.Status != 202 || r.Header.Get("Retry-After") == "" {
		t.Fatalf("channel still opening: %d %v", r.Status, r.Header)
	}
	if n := len(e.outbox(t, kafka.EventLiveRequested)); n != 0 {
		t.Fatalf("waiting for the channel queued %d requests", n)
	}

	e.channelReady(t, id, id+":create", "firstkey-0123456789ab")
	if n := e.count(t, `SELECT count(*) FROM live_stream WHERE id = $1 AND ingest_sealed IS NOT NULL AND stream_key_hash IS NOT NULL`, id); n != 1 {
		t.Fatalf("the key was not sealed")
	}
	if n := e.count(t, `SELECT count(*) FROM live_stream WHERE id = $1 AND position(convert_to('firstkey', 'UTF8') in ingest_sealed) > 0`, id); n != 0 {
		t.Fatalf("the stream key sits in the row in the clear")
	}
	r = e.call(t, host, "POST", "/live/"+id+"/ingest", nil)
	if m := r.json(t); r.Status != 200 || m["stream_key"] != "firstkey-0123456789ab" || m["url"] != "rtmp://localhost:1935/live/"+id[:8] {
		t.Fatalf("ingest: %d %s", r.Status, r.Body)
	}
	if n := e.count(t, `SELECT count(*) FROM live_stream WHERE id = $1 AND ingest_sealed IS NULL`, id); n != 1 {
		t.Fatalf("the sealed pair was not cleared after reading")
	}

	// Asking again re-keys: the old key stops working and a new channel_ready brings the new one.
	if r := e.call(t, host, "POST", "/live/"+id+"/ingest", nil); r.Status != 202 {
		t.Fatalf("re-key: %d %s", r.Status, r.Body)
	}
	asked := e.outbox(t, kafka.EventLiveRequested)
	if len(asked) != 1 || asked[0]["action"] != "rotate_key" {
		t.Fatalf("re-key request: %v", asked)
	}
	if n := e.count(t, `SELECT count(*) FROM live_stream WHERE id = $1 AND stream_key_hash IS NULL`, id); n != 1 {
		t.Fatalf("the old key's hash is still on the row")
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/ingest", nil); r.Status != 202 {
		t.Fatalf("asking while re-keying: %d", r.Status)
	}
	if n := len(e.outbox(t, kafka.EventLiveRequested)); n != 0 {
		t.Fatalf("asking twice queued %d more requests", n)
	}
	e.channelReady(t, id, id+":rotate:1", "secondkey-0123456789")
	r = e.call(t, host, "POST", "/live/"+id+"/ingest", nil)
	if r.Status != 200 || r.json(t)["stream_key"] != "secondkey-0123456789" {
		t.Fatalf("new key: %d %s", r.Status, r.Body)
	}
	// A redelivered result never seals a key again.
	e.channelReady(t, id, id+":rotate:1", "secondkey-0123456789")
	if n := e.count(t, `SELECT count(*) FROM live_stream WHERE id = $1 AND ingest_sealed IS NOT NULL`, id); n != 0 {
		t.Fatalf("a redelivered channel_ready sealed the key again")
	}

	e.exec(t, `UPDATE live_stream SET status = 'ended', ended_at = now(), ended_reason = 'host' WHERE id = $1`, id)
	if r := e.call(t, host, "POST", "/live/"+id+"/ingest", nil); r.Status != 410 || r.errCode(t) != "live_ended" {
		t.Fatalf("ingest of an ended stream: %d %s", r.Status, r.Body)
	}
}

func TestLiveIngestAndStartApplyTheProvidersAnswerOnDemand(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	id := e.newLive(t, host, "Show", nil)
	settles := 0
	e.s.SettleLive = func(context.Context) {
		settles++
		if settles == 1 {
			e.channelReady(t, id, id+":create", "firstkey-0123456789ab")
		} else {
			e.state(t, "", map[string]any{"stream_id": id, "state": "ingest_connected"})
		}
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/ingest", nil); r.Status != 200 || r.json(t)["stream_key"] != "firstkey-0123456789ab" || settles != 1 {
		t.Fatalf("ingest after the on-demand settle: %d %s (settles %d)", r.Status, r.Body, settles)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/start", nil); r.Status != 200 || r.json(t)["status"] != "live" || settles != 2 {
		t.Fatalf("start after the on-demand settle: %d %s (settles %d)", r.Status, r.Body, settles)
	}
	// Nothing waiting: a settle runs once per refused call and the answer stays 202.
	second := e.designer(t, "second", true)
	other := e.newLive(t, second, "Other", nil)
	e.s.SettleLive = func(context.Context) { settles++ }
	before := settles
	if r := e.call(t, second, "POST", "/live/"+other+"/ingest", nil); r.Status != 202 || settles != before+1 {
		t.Fatalf("ingest with nothing to apply: %d (settles %d)", r.Status, settles-before)
	}
}

func TestLiveStartViewersAndEnd(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	fan := e.shopper(t, "fan")
	stranger := e.shopper(t, "stranger")
	blocked := e.shopper(t, "blocked")
	blocker := e.shopper(t, "blocker")
	e.follow(t, fan, host)
	e.follow(t, blocked, host)
	e.block(t, host, blocked)
	e.block(t, blocker, host)

	id := e.newLive(t, host, "Aso Oke Runway", nil)
	e.channelReady(t, id, id+":create", "key-0123456789-abcdef")
	if r := e.call(t, host, "POST", "/live/"+id+"/start", nil); r.Status != 409 || r.errCode(t) != "stream_not_ready" {
		t.Fatalf("start before the encoder: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, stranger, "GET", "/live/"+id, nil); r.Status != 404 {
		t.Fatalf("a stream still preparing is the host's alone: %d", r.Status)
	}
	e.state(t, "", map[string]any{"stream_id": id, "state": "ingest_connected"})
	if r := e.call(t, stranger, "POST", "/live/"+id+"/start", nil); r.Status != 404 {
		t.Fatalf("someone else starts the stream: %d", r.Status)
	}
	e.outbox(t, kafka.EventLiveRequested)
	r := e.call(t, host, "POST", "/live/"+id+"/start", nil)
	if m := r.json(t); r.Status != 200 || m["status"] != "live" || m["started_at"] == nil {
		t.Fatalf("start: %d %s", r.Status, r.Body)
	}
	if asked := e.outbox(t, kafka.EventLiveRequested); len(asked) != 1 || asked[0]["action"] != "start" {
		t.Fatalf("start request: %v", asked)
	}
	if again := e.call(t, host, "POST", "/live/"+id+"/start", nil); again.Status != 200 {
		t.Fatalf("starting twice: %d", again.Status)
	}
	if len(e.outbox(t, kafka.EventLiveRequested)) != 0 {
		t.Fatalf("starting twice asked the provider twice")
	}

	// The push goes to followers who are not blocked: once.
	if got := e.notes(t, fan, "live_started"); len(got) != 1 || !strings.Contains(got[0], "Aso Oke Runway") {
		t.Fatalf("follower notification: %v", got)
	}
	for name, p := range map[string]*service.Principal{"stranger": stranger, "blocked follower": blocked} {
		if got := e.notes(t, p, "live_started"); len(got) != 0 {
			t.Fatalf("%s was pushed: %v", name, got)
		}
	}
	for _, m := range e.outbox(t, kafka.EventNotificationsCreated) { // the push validates against the contract (ref kind live)
		if ref, _ := m["ref"].(map[string]any); m["kind"] == "live_started" && (ref["kind"] != "live" || ref["id"] != id) {
			t.Fatalf("push ref: %v", m)
		}
	}
	if r := e.call(t, fan, "GET", "/notifications", nil); r.Status != 200 || !contains(string(r.Body), "live_started") {
		t.Fatalf("the live push is missing from the activity sheet: %s", r.Body)
	}

	// Viewers: the page, the count and one join per person.
	for _, who := range []*service.Principal{fan, stranger} {
		r := e.call(t, who, "POST", "/live/"+id+"/join", nil)
		if r.Status != 200 || r.json(t)["playback"].(map[string]any)["manifest_url"] != "http://localhost:8888/live/"+id[:8]+"/" {
			t.Fatalf("join: %d %s", r.Status, r.Body)
		}
	}
	e.call(t, fan, "POST", "/live/"+id+"/join", nil)
	r = e.call(t, stranger, "GET", "/live/"+id, nil)
	m := r.json(t)
	if r.Status != 200 || m["viewers"] != float64(2) || m["followed"] != false || m["playback"] != nil {
		t.Fatalf("viewer page: %d %s", r.Status, r.Body)
	}
	if m := e.call(t, fan, "GET", "/live/"+id, nil).json(t); m["followed"] != true {
		t.Fatalf("followed flag: %v", m)
	}
	for name, p := range map[string]*service.Principal{"blocked by the host": blocked, "blocking the host": blocker} {
		for _, path := range []string{"GET /live/" + id, "POST /live/" + id + "/join", "GET /live/" + id + "/comments"} {
			parts := strings.SplitN(path, " ", 2)
			if r := e.call(t, p, parts[0], parts[1], nil); r.Status != 404 {
				t.Fatalf("%s: %s -> %d", name, path, r.Status)
			}
		}
		if r := e.call(t, p, "POST", "/live/"+id+"/comments", map[string]any{"body": "hello"}); r.Status != 404 {
			t.Fatalf("%s comments: %d", name, r.Status)
		}
	}
	if r := e.call(t, e.shopper(t, "ghost"), "GET", "/live/"+uuid.NewString(), nil); r.Status != 404 {
		t.Fatalf("unknown stream: %d", r.Status)
	}
	if r := e.call(t, stranger, "GET", "/live/not-a-uuid", nil); r.Status != 404 {
		t.Fatalf("a malformed id is not found, not a server error: %d", r.Status)
	}

	// The summary waits for the end; ending is the host's.
	if r := e.call(t, host, "GET", "/live/"+id+"/summary", nil); r.Status != 409 || r.errCode(t) != "live_not_ended" {
		t.Fatalf("summary of a live stream: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, stranger, "POST", "/live/"+id+"/end", nil); r.Status != 404 {
		t.Fatalf("someone else ends: %d", r.Status)
	}
	e.outbox(t, kafka.EventLiveRequested)
	r = e.call(t, host, "POST", "/live/"+id+"/end", nil)
	if r.Status != 200 || r.json(t)["status"] != "ended" {
		t.Fatalf("end: %d %s", r.Status, r.Body)
	}
	if asked := e.outbox(t, kafka.EventLiveRequested); len(asked) != 1 || asked[0]["action"] != "end" || asked[0]["reason"] != "host" {
		t.Fatalf("end request: %v", asked)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/end", nil); r.Status != 200 || len(e.outbox(t, kafka.EventLiveRequested)) != 0 {
		t.Fatalf("ending twice: %d", r.Status)
	}
	if r := e.call(t, stranger, "GET", "/live/"+id, nil); r.Status != 410 || r.errCode(t) != "live_ended" {
		t.Fatalf("a joiner of an ended stream: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, stranger, "POST", "/live/"+id+"/join", nil); r.Status != 410 {
		t.Fatalf("join an ended stream: %d", r.Status)
	}
	if r := e.call(t, host, "GET", "/live/"+id, nil); r.Status != 200 || r.json(t)["status"] != "ended" {
		t.Fatalf("the host reads the ended stream: %d %s", r.Status, r.Body)
	}
	r = e.call(t, host, "GET", "/live/"+id+"/summary", nil)
	sum := r.json(t)
	if r.Status != 200 || sum["status"] != "ended" || sum["peak_viewers"] != float64(2) || sum["unique_viewers"] != float64(2) ||
		sum["comment_count"] != float64(0) || sum["replay"].(map[string]any)["state"] != "none" || sum["reason"] != nil {
		t.Fatalf("summary: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, stranger, "GET", "/live/"+id+"/summary", nil); r.Status != 404 {
		t.Fatalf("someone else's summary: %d", r.Status)
	}

	// A second stream within the hour does not push again.
	id2 := e.goLive(t, host, "Encore")
	_ = id2
	if got := e.notes(t, fan, "live_started"); len(got) != 1 {
		t.Fatalf("a second stream within the hour pushed again: %v", got)
	}
	e.exec(t, `UPDATE live_stream SET followers_notified_at = now() - interval '2 hours' WHERE id = $1`, id)
	e.call(t, host, "POST", "/live/"+id2+"/end", nil)
	id3 := e.goLive(t, host, "Third")
	_ = id3
	if got := e.notes(t, fan, "live_started"); len(got) != 2 {
		t.Fatalf("an hour later the push goes out again: %v", got)
	}
}

func TestLiveComments(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	fan := e.shopper(t, "fan")
	pal := e.shopper(t, "pal")
	foe := e.shopper(t, "foe")
	id := e.goLive(t, host, "Chat")
	path := "/live/" + id + "/comments"

	post := func(who *service.Principal, body string) reply {
		return e.call(t, who, "POST", path, map[string]any{"body": body})
	}
	r := post(fan, "  Love the colours  ")
	c1 := r.json(t)
	if r.Status != 201 || c1["body"] != "Love the colours" || c1["author"].(map[string]any)["username"] != fan.Username || c1["pinned"] != false {
		t.Fatalf("comment: %d %s", r.Status, r.Body)
	}
	if r := post(fan, "again"); r.Status != 429 || r.Header.Get("Retry-After") == "" || r.errCode(t) != "rate_limited" {
		t.Fatalf("slow mode (3 s default): %d %s", r.Status, r.Body)
	}
	if r := post(host, "Welcome"); r.Status != 201 {
		t.Fatalf("the host is not slowed: %d", r.Status)
	}
	if r := post(host, "And again"); r.Status != 201 {
		t.Fatalf("the host is not slowed twice: %d", r.Status)
	}
	if r := post(pal, ""); r.Status != 422 {
		t.Fatalf("empty: %d", r.Status)
	}
	if r := post(pal, strings.Repeat("é", 201)); r.Status != 422 {
		t.Fatalf("201 characters: %d", r.Status)
	}
	if r := post(pal, strings.Repeat("é", 200)); r.Status != 201 {
		t.Fatalf("200 characters: %d %s", r.Status, r.Body)
	}
	for _, spam := range []string{"pay me at paypal.me/zainab", "send to cash.app/$x", "chat on wa.me/234800"} {
		if r := post(foe, spam); r.Status != 422 || r.detail(t, "reason") != "text_policy" {
			t.Fatalf("%q: %d %s", spam, r.Status, r.Body)
		}
	}
	if r := e.call(t, nil, "POST", path, map[string]any{"body": "hi"}); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}

	// Reading: oldest first, after a cursor, with the next id to poll from.
	r = e.call(t, pal, "GET", path+"?limit=2", nil)
	list := r.json(t)
	items := list["items"].([]any)
	if r.Status != 200 || len(items) != 2 || items[0].(map[string]any)["body"] != "Love the colours" || items[1].(map[string]any)["body"] != "Welcome" {
		t.Fatalf("list: %d %s", r.Status, r.Body)
	}
	next := list["next_cursor"].(string)
	r = e.call(t, pal, "GET", path+"?after="+next, nil)
	rest := r.json(t)["items"].([]any)
	if len(rest) != 2 || rest[0].(map[string]any)["body"] != "And again" {
		t.Fatalf("after the cursor: %s", r.Body)
	}
	last := r.json(t)["next_cursor"].(string)
	if r := e.call(t, pal, "GET", path+"?after="+last, nil); len(r.json(t)["items"].([]any)) != 0 || r.json(t)["next_cursor"] != last {
		t.Fatalf("nothing new keeps the cursor: %s", r.Body)
	}
	if r := e.call(t, pal, "GET", path+"?after=zzz", nil); r.Status != 422 {
		t.Fatalf("bad cursor: %d", r.Status)
	}

	// A person blocked either way, and a comment staff hid, are not shown.
	e.block(t, pal, fan)
	for _, b := range e.call(t, pal, "GET", path, nil).json(t)["items"].([]any) {
		if b.(map[string]any)["author"].(map[string]any)["username"] == fan.Username {
			t.Fatalf("a blocked author's comment is shown")
		}
	}
	e.exec(t, `UPDATE live_comment SET hidden_by_moderation = true WHERE body = 'Welcome'`)
	if r := e.call(t, foe, "GET", path, nil); contains(string(r.Body), "Welcome") {
		t.Fatalf("a hidden comment is shown")
	}

	// Pin: the host's, one at a time, a comment of this stream.
	var cid string
	for _, b := range e.call(t, foe, "GET", path, nil).json(t)["items"].([]any) {
		if m := b.(map[string]any); m["body"] == "And again" {
			cid = m["id"].(string)
		}
	}
	if r := e.call(t, fan, "POST", "/live/"+id+"/pin", map[string]any{"comment_id": cid}); r.Status != 404 {
		t.Fatalf("a viewer pins: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/pin", map[string]any{"comment_id": uuid.NewString()}); r.Status != 404 {
		t.Fatalf("pin an unknown comment: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/pin", map[string]any{"comment_id": cid}); r.Status != 204 {
		t.Fatalf("pin: %d %s", r.Status, r.Body)
	}
	other := e.text(t, `SELECT id::text FROM live_comment WHERE body = 'Love the colours'`)
	e.call(t, host, "POST", "/live/"+id+"/pin", map[string]any{"comment_id": other})
	if n := e.count(t, `SELECT count(*) FROM live_comment WHERE pinned`); n != 1 {
		t.Fatalf("%d pinned comments", n)
	}
	if e.text(t, `SELECT id::text FROM live_comment WHERE pinned`) != other {
		t.Fatalf("pinning another did not move the pin")
	}
	// Another stream's comment cannot be pinned here.
	id2 := e.goLive(t, e.designer(t, "host2", true), "Elsewhere")
	foreign := e.call(t, foe, "POST", "/live/"+id2+"/comments", map[string]any{"body": "there"}).json(t)["id"].(string)
	if r := e.call(t, host, "POST", "/live/"+id+"/pin", map[string]any{"comment_id": foreign}); r.Status != 404 {
		t.Fatalf("pin a comment of another stream: %d", r.Status)
	}

	// Slow mode: 0 to 30, the host's.
	for _, s := range []int{-1, 31} {
		if r := e.call(t, host, "POST", "/live/"+id+"/slow-mode", map[string]any{"seconds": s}); r.Status != 422 {
			t.Fatalf("slow mode %d: %d", s, r.Status)
		}
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/slow-mode", map[string]any{}); r.Status != 422 {
		t.Fatalf("slow mode without seconds: %d", r.Status)
	}
	if r := e.call(t, fan, "POST", "/live/"+id+"/slow-mode", map[string]any{"seconds": 0}); r.Status != 404 {
		t.Fatalf("a viewer sets slow mode: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/slow-mode", map[string]any{"seconds": 0}); r.Status != 204 {
		t.Fatalf("slow mode off: %d", r.Status)
	}
	// With slow mode off a person is held to 20 a minute.
	for i := 0; i < 20; i++ {
		if r := post(foe, fmt.Sprintf("hello %d", i)); r.Status != 201 {
			t.Fatalf("comment %d: %d %s", i, r.Status, r.Body)
		}
	}
	if r := post(foe, "one too many"); r.Status != 429 {
		t.Fatalf("21st comment in a minute: %d", r.Status)
	}
	if n := e.count(t, `SELECT comment_count FROM live_stream WHERE id = $1`, id); n != e.count(t, `SELECT count(*) FROM live_comment WHERE stream_id = $1`, id) {
		t.Fatalf("comment_count %d does not equal the rows", n)
	}
	var pings int
	for _, f := range e.rooms.Frames() {
		if f.Stream == id && f.Body["t"] == "live.comments" && f.Body["live_id"] == id {
			pings++
		}
	}
	if rows := e.count(t, `SELECT count(*) FROM live_comment WHERE stream_id = $1`, id); pings != rows || rows != 24 {
		t.Fatalf("%d live.comments pings for %d comments", pings, rows)
	}

	// After the end only the host (and staff) reads the comments.
	e.call(t, host, "POST", "/live/"+id+"/end", nil)
	if r := e.call(t, fan, "GET", path, nil); r.Status != 410 {
		t.Fatalf("comments of an ended stream: %d", r.Status)
	}
	if r := post(fan, "late"); r.Status != 410 {
		t.Fatalf("comment on an ended stream: %d", r.Status)
	}
	if r := e.call(t, host, "GET", path, nil); r.Status != 200 {
		t.Fatalf("the host reads comments after the end: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/slow-mode", map[string]any{"seconds": 5}); r.Status != 410 {
		t.Fatalf("slow mode after the end: %d", r.Status)
	}
}

func TestLiveCutByStaffAndByMedia(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	stranger := e.shopper(t, "stranger")

	id := e.goLive(t, host, "Risky")
	e.state(t, "", map[string]any{"stream_id": id, "state": "recording_ready", "recording": map[string]any{"bucket": "test", "key": "apparule/test/live/" + id + "/rec.mp4"}, "duration_s": 600})
	e.store.objects["apparule/test/live/"+id+"/rec.mp4"] = []byte("video")
	if e.text(t, `SELECT recording_object_key FROM live_stream WHERE id = $1`, id) == "" {
		t.Fatal("recording not stored")
	}
	e.outbox(t, kafka.EventLiveRequested)

	if r := e.call(t, stranger, "POST", "/moderation/live/"+id+"/cut", map[string]any{"reason": "x"}); r.Status != 403 {
		t.Fatalf("a non-staff cut: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/moderation/live/"+id+"/cut", nil); r.Status != 403 {
		t.Fatalf("the host cuts: %d", r.Status)
	}
	if r := e.call(t, staff, "POST", "/moderation/live/"+uuid.NewString()+"/cut", nil); r.Status != 404 {
		t.Fatalf("cut an unknown stream: %d", r.Status)
	}
	if r := e.call(t, staff, "POST", "/moderation/live/"+id+"/cut", map[string]any{"reason": "unsafe_frame"}); r.Status != 204 {
		t.Fatalf("cut: %d %s", r.Status, r.Body)
	}
	if asked := e.outbox(t, kafka.EventLiveRequested); len(asked) != 1 || asked[0]["action"] != "end" || asked[0]["reason"] != "staff" {
		t.Fatalf("a staff cut asks the provider to stop the channel: %v", asked)
	}
	if st := e.text(t, `SELECT status || '/' || ended_reason || '/' || cut_reason FROM live_stream WHERE id = $1`, id); st != "cut/cut/unsafe_frame" {
		t.Fatalf("row after cut: %s", st)
	}
	if n := e.count(t, `SELECT count(*) FROM account_strike WHERE account_id = $1 AND kind = 'live_cut' AND subject_id = $2`, host.AccountID, id); n != 1 {
		t.Fatalf("strikes: %d", n)
	}
	if n := e.count(t, `SELECT count(*) FROM account WHERE id = $1 AND live_suspended_until BETWEEN now() + interval '6 days 23 hours' AND now() + interval '7 days 1 hour'`, host.AccountID); n != 1 {
		t.Fatalf("a cut pauses hosting for 7 days")
	}
	if _, ok := e.store.objects["apparule/test/live/"+id+"/rec.mp4"]; ok || e.count(t, `SELECT count(*) FROM live_stream WHERE id = $1 AND recording_object_key IS NOT NULL`, id) != 0 {
		t.Fatalf("a cut stream's recording was kept")
	}
	if r := e.call(t, staff, "POST", "/moderation/live/"+id+"/cut", nil); r.Status != 204 || e.count(t, `SELECT count(*) FROM account_strike WHERE account_id = $1`, host.AccountID) != 1 {
		t.Fatalf("cutting twice records one strike: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live", map[string]any{"title": "Back"}); r.Status != 403 || r.detail(t, "reason") != "strike" {
		t.Fatalf("hosting after a cut: %d %s", r.Status, r.Body)
	}
	r := e.call(t, host, "GET", "/live/"+id+"/summary", nil)
	if m := r.json(t); r.Status != 200 || m["status"] != "cut" || m["reason"] != nil || contains(string(r.Body), "frame showed") {
		t.Fatalf("a cut summary shows no reason: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, stranger, "GET", "/live/"+id, nil); r.Status != 410 {
		t.Fatalf("a joiner of a cut stream: %d", r.Status)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/replay", map[string]any{}); r.Status != 409 || r.errCode(t) != "recording_unavailable" {
		t.Fatalf("replay of a cut stream: %d %s", r.Status, r.Body)
	}

	// The second cut within 90 days sends the account to staff review.
	e.exec(t, `UPDATE account SET live_suspended_until = NULL WHERE id = $1`, host.AccountID)
	e.exec(t, `DELETE FROM account_strike WHERE account_id = $1`, host.AccountID)
	e.exec(t, `INSERT INTO account_strike (account_id, kind, reason, created_at) VALUES ($1, 'live_cut', 'earlier', now() - interval '30 days')`, host.AccountID)
	id2 := e.goLive(t, host, "Again")
	e.state(t, "", map[string]any{"stream_id": id2, "state": "cut", "reason": "unsafe_frame"})
	if st := e.text(t, `SELECT status || '/' || cut_reason FROM live_stream WHERE id = $1`, id2); st != "cut/unsafe_frame" {
		t.Fatalf("media cut: %s", st)
	}
	if asked := e.outbox(t, kafka.EventLiveRequested); len(asked) != 0 {
		for _, a := range asked {
			if a["stream_id"] == id2 && a["action"] == "end" {
				t.Fatalf("a cut media already made asks nothing more: %v", asked)
			}
		}
	}
	if n := e.count(t, `SELECT count(*) FROM report WHERE source = 'system' AND reporter_id IS NULL AND subject_kind = 'account' AND subject_id = $1 AND status = 'open'`, host.AccountID); n != 1 {
		t.Fatalf("second cut in 90 days: %d staff-review reports", n)
	}
	e.exec(t, `UPDATE account SET live_suspended_until = NULL WHERE id = $1`, host.AccountID)
	if r := e.call(t, host, "POST", "/live", map[string]any{"title": "Third"}); r.Status != 403 || r.detail(t, "reason") != "strike" {
		t.Fatalf("two cuts in 90 days hold hosting until review: %d %s", r.Status, r.Body)
	}

	// A report holds a cut stream's recording.
	host2 := e.designer(t, "host2", true)
	id3 := e.goLive(t, host2, "Held")
	e.state(t, "", map[string]any{"stream_id": id3, "state": "recording_ready", "recording": map[string]any{"bucket": "test", "key": "apparule/test/live/" + id3 + "/rec.mp4"}})
	e.store.objects["apparule/test/live/"+id3+"/rec.mp4"] = []byte("video")
	e.exec(t, `INSERT INTO report (reporter_id, subject_kind, subject_id, subject_preview, reason) VALUES ($1, 'live', $2, '{}', 'inappropriate')`, stranger.AccountID, id3)
	if r := e.call(t, staff, "POST", "/moderation/live/"+id3+"/cut", nil); r.Status != 204 {
		t.Fatalf("cut: %d", r.Status)
	}
	if _, ok := e.store.objects["apparule/test/live/"+id3+"/rec.mp4"]; !ok || e.count(t, `SELECT count(*) FROM live_stream WHERE id = $1 AND recording_object_key IS NOT NULL`, id3) != 1 {
		t.Fatalf("a held recording was deleted")
	}
}

func TestLiveReplayPublishing(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	stranger := e.shopper(t, "stranger")
	id := e.goLive(t, host, "Runway Night")
	key := "apparule/test/live/" + id + "/rec.mp4"

	if r := e.call(t, host, "POST", "/live/"+id+"/replay", nil); r.Status != 409 || r.errCode(t) != "live_not_ended" {
		t.Fatalf("replay of a live stream: %d %s", r.Status, r.Body)
	}
	e.call(t, host, "POST", "/live/"+id+"/end", nil)
	if r := e.call(t, host, "POST", "/live/"+id+"/replay", nil); r.Status != 409 || r.errCode(t) != "recording_unavailable" {
		t.Fatalf("no recording yet: %d %s", r.Status, r.Body)
	}
	e.state(t, "", map[string]any{"stream_id": id, "state": "recording_ready", "recording": map[string]any{"bucket": "test", "key": key}, "duration_s": 754})
	if r := e.call(t, host, "GET", "/live/"+id+"/summary", nil); r.json(t)["replay"].(map[string]any)["state"] != "ready" {
		t.Fatalf("summary with a recording: %s", r.Body)
	}
	if r := e.call(t, stranger, "POST", "/live/"+id+"/replay", nil); r.Status != 404 {
		t.Fatalf("someone else publishes: %d", r.Status)
	}
	e.outbox(t, kafka.EventMediaTranscodeRequested)
	r := e.call(t, host, "POST", "/live/"+id+"/replay", map[string]any{"caption": "The whole show"})
	post := r.json(t)
	if r.Status != 202 || post["kind"] != "replay" || post["caption"] != "The whole show" || post["duration_ms"] != float64(754000) ||
		post["playback"].(map[string]any)["state"] != "processing" || post["playback"].(map[string]any)["manifest_url"] != nil {
		t.Fatalf("replay: %d %s", r.Status, r.Body)
	}
	jobs := e.outbox(t, kafka.EventMediaTranscodeRequested)
	if len(jobs) != 1 || jobs[0]["purpose"] != "replay" || jobs[0]["post_id"] != post["id"] || jobs[0]["owner_id"] != host.AccountID ||
		jobs[0]["source"].(map[string]any)["object"].(map[string]any)["key"] != key {
		t.Fatalf("transcode request: %v", jobs)
	}
	if n := e.count(t, `SELECT count(*) FROM media_job WHERE post_id = $1 AND state = 'queued' AND source_object_key = $2`, post["id"], key); n != 1 {
		t.Fatalf("media job rows: %d", n)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/replay", nil); r.Status != 202 || r.json(t)["id"] != post["id"] || len(e.outbox(t, kafka.EventMediaTranscodeRequested)) != 0 {
		t.Fatalf("asking twice returns the same post and queues nothing: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "GET", "/live/"+id+"/summary", nil); r.json(t)["replay"].(map[string]any)["state"] != "processing" {
		t.Fatalf("summary while processing: %s", r.Body)
	}
	// A replay that is not ready is not in the list; once ready it is, with a signed manifest.
	list := func(who *service.Principal) []any {
		return e.call(t, who, "GET", "/live", nil).json(t)["replays"].([]any)
	}
	if len(list(stranger)) != 0 {
		t.Fatalf("a replay still transcoding is listed")
	}
	e.exec(t, `UPDATE post SET playback_state = 'ready' WHERE id = $1`, post["id"])
	e.exec(t, `INSERT INTO post_media (post_id, position, object_key, alt_text, width, height, kind, duration_ms, poster_object_key, hls_prefix)
		VALUES ($1, 0, 'apparule/test/media/video/x/poster.jpg', 'Replay', 1080, 1920, 'video', 754000, 'apparule/test/media/video/x/poster.jpg', 'apparule/test/media/video/x/')`, post["id"])
	got := list(stranger)
	if len(got) != 1 {
		t.Fatalf("replays: %v", got)
	}
	pb := got[0].(map[string]any)["playback"].(map[string]any)
	if got[0].(map[string]any)["kind"] != "replay" || pb["state"] != "ready" || !contains(pb["manifest_url"].(string), "media/video/x/") || pb["poster_url"] == nil {
		t.Fatalf("ready replay: %v", got[0])
	}
	if r := e.call(t, host, "GET", "/live/"+id+"/summary", nil); r.json(t)["replay"].(map[string]any)["state"] != "published" {
		t.Fatalf("summary once published: %s", r.Body)
	}
	e.block(t, stranger, host)
	if len(list(stranger)) != 0 {
		t.Fatalf("a blocked host's replay is listed")
	}
}

func TestLiveListIsTheLiveRingAndTheRunwaysSection(t *testing.T) {
	e := socialSetup(t)
	viewer := e.shopper(t, "viewer")
	followed := e.designer(t, "followed", true)
	plain := e.designer(t, "plain", true)
	blockedHost := e.designer(t, "blockedhost", true)
	preparing := e.designer(t, "preparing", true)
	sched := e.designer(t, "sched", true)
	e.follow(t, viewer, followed)
	e.block(t, viewer, blockedHost)

	idPlain := e.goLive(t, plain, "Plain show")
	idFollowed := e.goLive(t, followed, "Followed show")
	e.goLive(t, blockedHost, "Hidden show")
	e.newLive(t, preparing, "Not yet", nil)
	e.newLive(t, sched, "Tomorrow", map[string]any{"scheduled_at": iso(e.clock.now().Add(5 * time.Hour))})
	for _, who := range []*service.Principal{e.shopper(t, "a"), e.shopper(t, "b"), e.shopper(t, "c")} {
		e.call(t, who, "POST", "/live/"+idPlain+"/join", nil)
	}

	r := e.call(t, viewer, "GET", "/live", nil)
	out := r.json(t)
	now, upcoming := out["now"].([]any), out["upcoming"].([]any)
	if r.Status != 200 || len(now) != 2 || len(upcoming) != 1 || out["replays"] == nil {
		t.Fatalf("live list: %d %s", r.Status, r.Body)
	}
	if first := now[0].(map[string]any); first["id"] != idFollowed || first["followed"] != true || first["viewers"] != float64(0) {
		t.Fatalf("a followed host comes first: %v", now)
	}
	if second := now[1].(map[string]any); second["id"] != idPlain || second["viewers"] != float64(3) {
		t.Fatalf("viewer count of the second: %v", second)
	}
	if up := upcoming[0].(map[string]any); up["title"] != "Tomorrow" || up["status"] != "scheduled" || up["playback"] != nil {
		t.Fatalf("upcoming: %v", up)
	}
	if contains(string(r.Body), "Hidden show") || contains(string(r.Body), "Not yet") {
		t.Fatalf("a blocked host's stream or a stream still preparing is listed: %s", r.Body)
	}
	if r := e.call(t, nil, "GET", "/live", nil); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
}

func TestLiveStateResultsOnlyMoveAStreamForward(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	id := e.goLive(t, host, "Show")
	e.state(t, "", map[string]any{"stream_id": id, "state": "ingest_lost", "at": iso(e.clock.now().Add(time.Second))})
	if r := e.call(t, host, "POST", "/live/"+id+"/end", nil); r.Status != 200 {
		t.Fatal(r.Status)
	}
	// Late and repeated results change nothing about an ended stream.
	e.state(t, "", map[string]any{"stream_id": id, "state": "ended", "reason": "idle"})
	e.state(t, "", map[string]any{"stream_id": id, "state": "cut", "reason": "unsafe_frame"})
	e.state(t, "", map[string]any{"stream_id": id, "state": "failed", "reason": "provider_error"})
	if st := e.text(t, `SELECT status || '/' || ended_reason FROM live_stream WHERE id = $1`, id); st != "ended/host" {
		t.Fatalf("an ended stream moved: %s", st)
	}
	if n := e.count(t, `SELECT count(*) FROM account_strike WHERE account_id = $1`, host.AccountID); n != 0 {
		t.Fatalf("a late cut struck the host of an ended stream")
	}
	// A result for a stream we do not hold is dropped, not retried forever.
	e.state(t, "", map[string]any{"stream_id": uuid.NewString(), "state": "ended", "reason": "host"})

	id2 := e.goLive(t, host, "Second")
	e.state(t, "", map[string]any{"stream_id": id2, "state": "ended", "reason": "idle"})
	if st := e.text(t, `SELECT status || '/' || ended_reason FROM live_stream WHERE id = $1`, id2); st != "ended/idle" {
		t.Fatalf("media ended: %s", st)
	}
	id3 := e.newLive(t, host, "Third", nil)
	e.state(t, "", map[string]any{"stream_id": id3, "state": "failed", "reason": "provider_error"})
	if st := e.text(t, `SELECT status || '/' || ended_reason FROM live_stream WHERE id = $1`, id3); st != "ended/provider_error" {
		t.Fatalf("channel failed: %s", st)
	}
	pings := 0
	for _, f := range e.rooms.Frames() {
		if f.Body["t"] == "live.state" && f.Body["live_id"] == id2 && f.Body["status"] == "ended" {
			pings++
		}
	}
	if pings != 1 {
		t.Fatalf("%d live.state pings for the end", pings)
	}
}

func TestLiveReactionsAddUpAndRideOnTheStream(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	fan := e.shopper(t, "fan")
	id := e.goLive(t, host, "Ankara Fittings Live")

	if r := e.call(t, fan, "POST", "/live/"+id+"/join", nil); r.Status != 200 {
		t.Fatalf("join: %d %s", r.Status, r.Body)
	}
	for _, c := range []struct {
		kind  string
		count int
	}{{"heart", 3}, {"heart", 2}, {"fire", 1}} {
		if r := e.call(t, fan, "POST", "/live/"+id+"/reactions", map[string]any{"kind": c.kind, "count": c.count}); r.Status != 204 {
			t.Fatalf("react %v: %d %s", c, r.Status, r.Body)
		}
	}
	r := e.call(t, fan, "GET", "/live/"+id, nil)
	totals, _ := r.json(t)["reactions"].(map[string]any)
	if totals["heart"] != float64(5) || totals["fire"] != float64(1) || totals["applause"] != nil {
		t.Fatalf("reactions on the stream: %s", r.Body)
	}
	for name, body := range map[string]map[string]any{
		"unknown kind": {"kind": "wow", "count": 1},
		"zero is one":  nil,
		"too many":     {"kind": "heart", "count": 21},
	} {
		got := e.call(t, fan, "POST", "/live/"+id+"/reactions", body)
		if name == "zero is one" {
			if got.Status != 422 {
				t.Fatalf("%s: a missing kind is refused: %d", name, got.Status)
			}
			continue
		}
		if got.Status != 422 {
			t.Fatalf("%s: %d %s", name, got.Status, got.Body)
		}
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/end", nil); r.Status != 200 {
		t.Fatalf("end: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, fan, "POST", "/live/"+id+"/reactions", map[string]any{"kind": "heart"}); r.Status != 410 {
		t.Fatalf("react after the end: %d %s", r.Status, r.Body)
	}
	sum := e.call(t, host, "GET", "/live/"+id+"/summary", nil)
	if sum.Status != 200 || sum.json(t)["heart_count"] != float64(6) {
		t.Fatalf("summary hearts: %d %s", sum.Status, sum.Body)
	}
}

func TestLiveLookCommentsSwitchAndNewFollowers(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	other := e.designer(t, "other", true)
	fan := e.shopper(t, "fan")
	late := e.shopper(t, "late")
	var mine, theirs string
	e.exec(t, `INSERT INTO post (designer_id, caption, turnaround_days) VALUES ($1, 'Ankara Suit', 14)`, *host.DesignerID)
	e.exec(t, `INSERT INTO post (designer_id, caption, turnaround_days) VALUES ($1, 'Not yours', 14)`, *other.DesignerID)
	mine = e.text(t, `SELECT id::text FROM post WHERE designer_id = $1 LIMIT 1`, *host.DesignerID)
	theirs = e.text(t, `SELECT id::text FROM post WHERE designer_id = $1 LIMIT 1`, *other.DesignerID)

	if r := e.call(t, host, "POST", "/live", map[string]any{"title": "Fittings", "look_post_id": theirs}); r.Status != 422 {
		t.Fatalf("pinning someone else's look: %d %s", r.Status, r.Body)
	}
	r := e.call(t, host, "POST", "/live", map[string]any{"title": "Fittings", "look_post_id": mine, "allow_comments": false})
	if m := r.json(t); r.Status != 201 || m["look_post_id"] != mine || m["comments_enabled"] != false {
		t.Fatalf("create with a look and the chat off: %d %s", r.Status, r.Body)
	}
	id := r.json(t)["id"].(string)
	e.channelReady(t, id, id+":create", "key-"+id[:8]+"-0123456789")
	e.state(t, "", map[string]any{"stream_id": id, "state": "ingest_connected"})
	if r := e.call(t, host, "POST", "/live/"+id+"/start", nil); r.Status != 200 {
		t.Fatalf("start: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, fan, "POST", "/live/"+id+"/join", nil); r.Status != 200 {
		t.Fatalf("join: %d %s", r.Status, r.Body)
	}
	if m := e.call(t, fan, "GET", "/live/"+id, nil).json(t); m["look_post_id"] != mine || m["comments_enabled"] != false {
		t.Fatalf("a viewer reads the pinned look and the chat switch: %v", m)
	}
	if r := e.call(t, fan, "POST", "/live/"+id+"/comments", map[string]any{"body": "hi"}); r.Status != 409 || r.errCode(t) != "comments_off" {
		t.Fatalf("a viewer comments with the chat off: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/comments", map[string]any{"body": "chat is off, ask me later"}); r.Status != 201 {
		t.Fatalf("the host can still write: %d %s", r.Status, r.Body)
	}

	e.follow(t, late, host)
	if r := e.call(t, host, "POST", "/live/"+id+"/end", nil); r.Status != 200 {
		t.Fatalf("end: %d %s", r.Status, r.Body)
	}
	sum := e.call(t, host, "GET", "/live/"+id+"/summary", nil)
	if m := sum.json(t); sum.Status != 200 || m["new_followers"] != float64(1) {
		t.Fatalf("summary new followers: %d %s", sum.Status, sum.Body)
	}
}

func TestLivePlaybackOfATestStreamIsMarkedUnavailable(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	fan := e.shopper(t, "fan")
	id := e.newLive(t, host, "Show", nil)
	e.state(t, "", map[string]any{"stream_id": id, "state": "channel_ready", "provider": "fake", "provider_channel": "fake-1",
		"ingest": map[string]any{"url": "rtmps://fake.example/live", "stream_key": "key-0123456789-abcdef"}, "playback_manifest": "https://fake.example/fake-1/manifest/video.m3u8"})
	e.state(t, "", map[string]any{"stream_id": id, "state": "ingest_connected"})
	if r := e.call(t, host, "POST", "/live/"+id+"/start", nil); r.Status != 200 {
		t.Fatalf("start: %d %s", r.Status, r.Body)
	}
	for _, who := range []*service.Principal{host, fan} {
		r := e.call(t, who, "POST", "/live/"+id+"/join", nil)
		pb, _ := r.json(t)["playback"].(map[string]any)
		if r.Status != 200 || pb["unavailable"] != true {
			t.Fatalf("join of a test stream: %d %s", r.Status, r.Body)
		}
	}
	other := e.goLive(t, e.designer(t, "real", true), "Real")
	e.exec(t, `UPDATE live_stream SET playback_manifest = 'https://stream.example.com/real/video.m3u8' WHERE id = $1`, other)
	if r := e.call(t, fan, "POST", "/live/"+other+"/join", nil); r.Status != 200 || strings.Contains(string(r.Body), "unavailable") {
		t.Fatalf("join of a real stream: %d %s", r.Status, r.Body)
	}
}

func TestLiveJoinPingsTheRoomOncePerViewer(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	fan := e.shopper(t, "fan")
	id := e.goLive(t, host, "Show")
	states := func() (n int, viewers any) {
		for _, f := range e.rooms.Frames() {
			if f.Stream == id && f.Body["t"] == "live.state" {
				n, viewers = n+1, f.Body["viewers"]
			}
		}
		return n, viewers
	}
	before, _ := states()
	e.call(t, fan, "POST", "/live/"+id+"/join", nil)
	e.call(t, fan, "POST", "/live/"+id+"/join", nil)
	if n, viewers := states(); n != before+1 || viewers != float64(1) {
		t.Fatalf("pings after two joins of one viewer: %d more, viewers %v", n-before, viewers)
	}
}

// An outage of the frame check cuts the stream (fail closed) and files the staff report, but it is not the host's
// fault: no strike, no 7-day pause, and the host can go live again at once.
func TestALiveCutForAnUnreachableFrameCheckIsNoStrike(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	id := e.goLive(t, host, "Outage")
	e.state(t, "", map[string]any{"stream_id": id, "state": "cut", "reason": "moderation_unreachable"})
	if st := e.text(t, `SELECT status || '/' || cut_reason FROM live_stream WHERE id = $1`, id); st != "cut/moderation_unreachable" {
		t.Fatalf("media cut: %s", st)
	}
	if n := e.count(t, `SELECT count(*) FROM account_strike WHERE account_id = $1`, host.AccountID); n != 0 {
		t.Fatalf("an outage cut recorded %d strikes", n)
	}
	if n := e.count(t, `SELECT count(*) FROM account WHERE id = $1 AND live_suspended_until > now()`, host.AccountID); n != 0 {
		t.Fatal("an outage cut paused hosting")
	}
	if n := e.count(t, `SELECT count(*) FROM report WHERE subject_id = $1 AND status = 'open'`, id); n != 1 {
		t.Fatalf("an outage cut filed %d staff reports", n)
	}
	if r := e.call(t, host, "POST", "/live", map[string]any{"title": "Back"}); r.Status != 201 && r.Status != 200 {
		t.Fatalf("hosting after an outage cut: %d %s", r.Status, r.Body)
	}
}

// A picture the platform cannot read is the host's doing (they can stream garbage on purpose): it is a normal cut with a
// strike, a 7-day pause and the staff report.
func TestALiveCutForAnUnreadablePictureIsAStrike(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	id := e.goLive(t, host, "Garbage")
	e.state(t, "", map[string]any{"stream_id": id, "state": "cut", "reason": "frame_unreadable"})
	if st := e.text(t, `SELECT status || '/' || cut_reason FROM live_stream WHERE id = $1`, id); st != "cut/frame_unreadable" {
		t.Fatalf("media cut: %s", st)
	}
	if n := e.count(t, `SELECT count(*) FROM account_strike WHERE account_id = $1 AND kind = 'live_cut' AND subject_id = $2`, host.AccountID, id); n != 1 {
		t.Fatalf("an unreadable-picture cut recorded %d strikes", n)
	}
	if n := e.count(t, `SELECT count(*) FROM account WHERE id = $1 AND live_suspended_until > now() + interval '6 days'`, host.AccountID); n != 1 {
		t.Fatal("an unreadable-picture cut did not pause hosting")
	}
	if n := e.count(t, `SELECT count(*) FROM report WHERE subject_id = $1 AND status = 'open'`, id); n != 1 {
		t.Fatalf("an unreadable-picture cut filed %d staff reports", n)
	}
}

// One host cut for an "outage" again and again is not believable as ours: the first two in 24 hours are waived, the third is
// a strike like any cut.
func TestTheThirdOutageCutOfAHostWithinADayIsAStrike(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	for i, wantStrikes := range []int{0, 0, 1} {
		id := e.goLive(t, host, "Outage")
		e.state(t, "", map[string]any{"stream_id": id, "state": "cut", "reason": "moderation_unreachable"})
		if n := e.count(t, `SELECT count(*) FROM account_strike WHERE account_id = $1`, host.AccountID); n != wantStrikes {
			t.Fatalf("after outage cut %d: %d strikes, want %d", i+1, n, wantStrikes)
		}
	}
	if n := e.count(t, `SELECT count(*) FROM account WHERE id = $1 AND live_suspended_until > now()`, host.AccountID); n != 1 {
		t.Fatal("the third outage cut did not pause hosting")
	}
}

// Outage cuts older than a day do not count against the host.
func TestOutageCutsOlderThanADayAreForgotten(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	for range 2 {
		id := e.goLive(t, host, "Outage")
		e.state(t, "", map[string]any{"stream_id": id, "state": "cut", "reason": "moderation_unreachable"})
		e.exec(t, `UPDATE live_stream SET ended_at = now() - interval '25 hours' WHERE id = $1`, id)
	}
	id := e.goLive(t, host, "Outage")
	e.state(t, "", map[string]any{"stream_id": id, "state": "cut", "reason": "moderation_unreachable"})
	if n := e.count(t, `SELECT count(*) FROM account_strike WHERE account_id = $1`, host.AccountID); n != 0 {
		t.Fatalf("old outage cuts counted: %d strikes", n)
	}
}

// Staff cut for their own reasons or an unsafe frame; the platform's own reasons are not theirs to name.
func TestStaffCannotCutWithAPlatformReason(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	id := e.goLive(t, host, "Risky")
	for _, reason := range []string{"moderation_unreachable", "frame_unreadable", "frame showed a minor"} {
		if r := e.call(t, staff, "POST", "/moderation/live/"+id+"/cut", map[string]any{"reason": reason}); r.Status != 422 {
			t.Fatalf("staff cut with %q: %d %s", reason, r.Status, r.Body)
		}
	}
	if st := e.text(t, `SELECT status FROM live_stream WHERE id = $1`, id); st == "cut" {
		t.Fatal("a refused reason still cut the stream")
	}
	if n := e.count(t, `SELECT count(*) FROM account_strike WHERE account_id = $1`, host.AccountID); n != 0 {
		t.Fatalf("a refused cut recorded %d strikes", n)
	}
	if r := e.call(t, staff, "POST", "/moderation/live/"+id+"/cut", map[string]any{"reason": "unsafe_frame"}); r.Status != 204 {
		t.Fatalf("staff cut as unsafe_frame: %d %s", r.Status, r.Body)
	}
}
