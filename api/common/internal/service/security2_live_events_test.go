package service_test

import (
	"strings"
	"testing"
	"time"
)

// Round 2, live and events: each defect through the real router and session middleware.

// #5: the playback manifest reaches a viewer with POST /live/{id}/join and with
// no read of the stream: not the page, not the list.
func TestSecurity2ManifestIsHandedOutByJoin(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	stranger := e.shopper(t, "stranger")
	blocked := e.shopper(t, "blocked")
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	id := e.goLive(t, host, "Fittings")
	e.exec(t, `INSERT INTO block (blocker_id, blocked_id) VALUES ($1, $2)`, host.AccountID, blocked.AccountID)

	for _, path := range []string{"/live/" + id, "/live"} {
		r := e.call(t, stranger, "GET", path, nil)
		if r.Status != 200 || strings.Contains(string(r.Body), "manifest") {
			t.Fatalf("GET %s hands a viewer the manifest: %d %s", path, r.Status, r.Body)
		}
	}
	if r := e.call(t, blocked, "POST", "/live/"+id+"/join", nil); r.Status != 404 || strings.Contains(string(r.Body), "manifest") {
		t.Fatalf("a blocked viewer joins: %d %s", r.Status, r.Body)
	}
	r := e.call(t, stranger, "POST", "/live/"+id+"/join", nil)
	if r.Status != 200 || r.json(t)["playback"].(map[string]any)["manifest_url"] != "http://localhost:8888/live/"+id[:8]+"/" {
		t.Fatalf("join: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "GET", "/live/"+id, nil); !strings.Contains(string(r.Body), "manifest_url") {
		t.Fatalf("the host's own page lost its playback: %s", r.Body)
	}
	if r := e.call(t, staff, "GET", "/live/"+id, nil); !strings.Contains(string(r.Body), "manifest_url") {
		t.Fatalf("staff lost the playback: %s", r.Body)
	}
}

// #7 (live.state): a provider message names only objects under the stream's own
// prefix: a recording elsewhere is neither stored nor deleted, and a manifest
// that is not an address or one of the stream's keys ends the stream.
func TestSecurity2LiveStateStaysUnderTheStreamsPrefix(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)

	// A cut stream drops its recording, never an object elsewhere in the store.
	cut := e.goLive(t, host, "Risky")
	foreign := "apparule/test/captures/someone-elses-body-photo.jpg"
	e.store.objects[foreign] = []byte("photo")
	if r := e.call(t, staff, "POST", "/moderation/live/"+cut+"/cut", map[string]any{"reason": "x"}); r.Status != 204 && r.Status != 200 {
		t.Fatalf("cut: %d %s", r.Status, r.Body)
	}
	e.state(t, "", map[string]any{"stream_id": cut, "state": "recording_ready", "recording": map[string]any{"bucket": "test", "key": foreign}})
	if _, ok := e.store.objects[foreign]; !ok {
		t.Fatal("a recording message deleted an object outside the stream's prefix")
	}
	e.store.objects["apparule/test/live/"+cut+"/rec.mp4"] = []byte("video")
	e.state(t, "", map[string]any{"stream_id": cut, "state": "recording_ready", "recording": map[string]any{"bucket": "elsewhere", "key": "apparule/test/live/" + cut + "/rec.mp4"}})
	if _, ok := e.store.objects["apparule/test/live/"+cut+"/rec.mp4"]; !ok {
		t.Fatal("a recording message for another bucket deleted the stream's object")
	}

	// A live stream stores only its own recording.
	live := e.goLive(t, e.designer(t, "host2", true), "Show")
	e.state(t, "", map[string]any{"stream_id": live, "state": "recording_ready", "recording": map[string]any{"bucket": "test", "key": foreign}})
	if got := e.text(t, `SELECT coalesce(recording_object_key, '') FROM live_stream WHERE id = $1`, live); got != "" {
		t.Fatalf("a foreign recording key was stored: %q", got)
	}
	e.state(t, "", map[string]any{"stream_id": live, "state": "recording_ready", "recording": map[string]any{"bucket": "test", "key": "apparule/test/live/" + live + "/rec.mp4"}})
	if got := e.text(t, `SELECT coalesce(recording_object_key, '') FROM live_stream WHERE id = $1`, live); got == "" {
		t.Fatal("the stream's own recording was refused")
	}

	// A manifest that signs another object, or is no address, ends the stream; its own key or an address passes.
	for name, manifest := range map[string]string{
		"another object": foreign, "a script": "javascript:alert(1)", "credentials": "https://user:pw@evil.test/live/", "an escape": "apparule/test/live/../captures/x.jpg",
	} {
		h := e.designer(t, "m"+strings.ReplaceAll(name, " ", ""), true)
		id := e.newLive(t, h, name, nil)
		e.state(t, id+":create", map[string]any{"stream_id": id, "state": "channel_ready", "provider": "mediamtx", "provider_channel": "live/" + id[:8],
			"ingest": map[string]any{"url": "rtmp://localhost:1935/live/" + id[:8], "stream_key": "key-" + id[:8] + "-0123456789"}, "playback_manifest": manifest})
		if got := e.text(t, `SELECT status FROM live_stream WHERE id = $1`, id); got != "ended" {
			t.Errorf("%s: the stream is %q, want ended", name, got)
		}
		if n := e.count(t, `SELECT count(*) FROM live_stream WHERE id = $1 AND playback_manifest = $2`, id, manifest); n != 0 {
			t.Errorf("%s: the manifest was stored", name)
		}
	}
	own := e.designer(t, "ownkey", true)
	id := e.newLive(t, own, "Own key", nil)
	e.state(t, id+":create", map[string]any{"stream_id": id, "state": "channel_ready", "provider": "gcp", "provider_channel": "ch",
		"ingest": map[string]any{"url": "rtmps://ingest.example/live", "stream_key": "key-" + id[:8] + "-0123456789"}, "playback_manifest": "apparule/test/live/" + id + "/master.m3u8"})
	if got := e.text(t, `SELECT status FROM live_stream WHERE id = $1`, id); got == "ended" {
		t.Error("a manifest under the stream's own prefix ended the stream")
	}
}

// #12: U+2028 and U+2029 start no calendar field: refused on write, and a
// stored one is escaped in the calendar.
func TestSecurity2CalendarSeparatorsStartNoField(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	start := e.clock.now().Add(48 * time.Hour)
	for name, extra := range map[string]map[string]any{
		"U+2028 in the title":       {"title": "Show SUMMARY:evil"},
		"U+2029 in the title":       {"title": "Show SUMMARY:evil"},
		"U+2028 in the notes":       {"description": "Doors at 6 ATTENDEE:mailto:evil@x.co"},
		"U+2029 in the venue name":  {"venue": map[string]any{"name": "Eko X-EVIL:1", "city": "Lagos", "country": "Nigeria"}},
		"U+2028 in the venue city":  {"venue": map[string]any{"name": "Eko", "city": "Lagos X-EVIL:1", "country": "Nigeria"}},
		"U+0085 in the venue place": {"venue": map[string]any{"name": "Eko", "city": "Lagos", "country": "Nigeria\u0085X-EVIL:1"}},
	} {
		if r := e.call(t, host, "POST", "/events", e.eventBody(start, extra)); r.Status != 422 {
			t.Errorf("%s: %d %s, want 422", name, r.Status, r.Body)
		}
	}
	id := e.publishedEvent(t, host, start, nil)
	e.exec(t, `UPDATE event SET title = E'Show SUMMARY:evil', description = E'Doors ATTENDEE:mailto:evil@x.co' WHERE id = $1`, id)
	r := e.call(t, nil, "GET", "/events/"+id+".ics", nil)
	if r.Status != 200 {
		t.Fatalf("ics: %d", r.Status)
	}
	if strings.ContainsAny(string(r.Body), "  ") {
		t.Fatalf("a line separator is left in the calendar: %q", r.Body)
	}
	for _, line := range strings.FieldsFunc(string(r.Body), func(r rune) bool { return r == '\n' || r == '\r' || r == ' ' || r == ' ' }) {
		if strings.HasPrefix(line, "ATTENDEE") || strings.HasPrefix(line, "X-EVIL") || (strings.HasPrefix(line, "SUMMARY:evil")) {
			t.Fatalf("a field was injected into the calendar: %q", line)
		}
	}
}
