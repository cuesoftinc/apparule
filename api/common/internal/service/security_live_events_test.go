package service_test

import (
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Finding 11 and 11b: a host who is suspended, paused or struck cannot start or
// take the key, a cut or a suspension ends the host's other streams, and the
// reaper never opens a channel for a host who may no longer go live.
func TestSecurityLiveHostMustStayEligible(t *testing.T) {
	e := socialSetup(t)

	// Struck or paused between creating and starting: start and ingest refuse.
	host := e.designer(t, "host", true)
	id := e.newLive(t, host, "Fittings", nil)
	e.channelReady(t, id, id+":create", "key-"+id[:8]+"-0123456789")
	e.state(t, "", map[string]any{"stream_id": id, "state": "ingest_connected"})
	e.exec(t, `UPDATE account SET live_suspended_until = now() + interval '3 days' WHERE id = $1`, host.AccountID)
	if r := e.call(t, host, "POST", "/live/"+id+"/start", nil); r.Status != 403 || r.detail(t, "reason") != "strike" {
		t.Fatalf("a paused host starts: %d %s", r.Status, r.Body)
	}
	if r := e.call(t, host, "POST", "/live/"+id+"/ingest", nil); r.Status != 403 {
		t.Fatalf("a paused host reads the key: %d %s", r.Status, r.Body)
	}
	e.exec(t, `UPDATE account SET live_suspended_until = NULL, suspended_at = now() WHERE id = $1`, host.AccountID)
	if r := e.call(t, host, "POST", "/live/"+id+"/start", nil); r.Status == 200 {
		t.Fatalf("a suspended host starts: %d %s", r.Status, r.Body)
	}
	if got := e.text(t, `SELECT status FROM live_stream WHERE id = $1`, id); got == "live" {
		t.Fatalf("a suspended host's stream went live")
	}

	// A staff cut ends the host's other open and scheduled streams.
	cutHost := e.designer(t, "cuthost", true)
	staff := e.shopper(t, "staff")
	e.makeStaff(t, staff)
	live := e.goLive(t, cutHost, "Show")
	later := e.call(t, cutHost, "POST", "/live", map[string]any{"title": "Later", "scheduled_at": iso(e.clock.now().Add(3 * time.Hour))})
	if later.Status != 201 {
		t.Fatalf("scheduled: %d %s", later.Status, later.Body)
	}
	laterID := later.json(t)["id"].(string)
	if r := e.call(t, staff, "POST", "/moderation/live/"+live+"/cut", map[string]any{"reason": "unsafe_frame"}); r.Status != 204 && r.Status != 200 {
		t.Fatalf("cut: %d %s", r.Status, r.Body)
	}
	if got := e.text(t, `SELECT status FROM live_stream WHERE id = $1`, laterID); got != "ended" {
		t.Fatalf("a cut host's scheduled stream is %q, want ended", got)
	}

	// The reaper ends a scheduled stream of a host who may no longer go live.
	sched := e.designer(t, "sched", true)
	r := e.call(t, sched, "POST", "/live", map[string]any{"title": "Soon", "scheduled_at": iso(e.clock.now().Add(2 * time.Hour))})
	if r.Status != 201 {
		t.Fatalf("scheduled: %d %s", r.Status, r.Body)
	}
	sid := r.json(t)["id"].(string)
	e.exec(t, `INSERT INTO account_strike (account_id, kind, reason) VALUES ($1, 'live_cut', 'x'), ($1, 'live_cut', 'y')`, sched.AccountID)
	e.exec(t, `UPDATE live_stream SET scheduled_at = now() + interval '10 minutes' WHERE id = $1`, sid)
	e.outbox(t, kafka.EventLiveRequested)
	if err := e.s.LiveReaper(t.Context()); err != nil {
		t.Fatal(err)
	}
	if got := e.text(t, `SELECT status FROM live_stream WHERE id = $1`, sid); got != "ended" {
		t.Fatalf("the reaper left an ineligible host's stream %q", got)
	}
	for _, m := range e.outbox(t, kafka.EventLiveRequested) {
		if m["stream_id"] == sid && m["action"] == "create" {
			t.Fatalf("the reaper asked for a channel for an ineligible host: %v", m)
		}
	}
}

// Finding 5: a blocked pair, a suspended host and a stream still preparing are
// not found on every live and event read, and a not-found answer carries no manifest.
func TestSecurityLiveAndEventReadsAreHiddenFromBlockedPairs(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	blocked := e.shopper(t, "blocked")
	blocker := e.shopper(t, "blocker")
	e.block(t, host, blocked)
	e.block(t, blocker, host)
	id := e.goLive(t, host, "Show")
	ev := e.publishedEvent(t, host, e.clock.now().Add(48*time.Hour), nil)
	for name, p := range map[string]*service.Principal{"blocked by the host": blocked, "blocking the host": blocker} {
		for _, path := range []string{"GET /live/" + id, "POST /live/" + id + "/join", "GET /live/" + id + "/comments", "GET /events/" + ev} {
			parts := strings.SplitN(path, " ", 2)
			r := e.call(t, p, parts[0], parts[1], nil)
			if r.Status != 404 || strings.Contains(string(r.Body), "manifest") {
				t.Fatalf("%s: %s -> %d %s", name, path, r.Status, r.Body)
			}
		}
		if r := e.call(t, p, "POST", "/live/"+id+"/comments", map[string]any{"body": "hello"}); r.Status != 404 {
			t.Fatalf("%s comments: %d", name, r.Status)
		}
	}
	e.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, host.AccountID)
	stranger := e.shopper(t, "stranger")
	for _, path := range []string{"/live/" + id, "/live/" + id + "/comments", "/events/" + ev} {
		if r := e.call(t, stranger, "GET", path, nil); r.Status != 404 {
			t.Fatalf("a suspended host's %s -> %d", path, r.Status)
		}
	}
	if r := e.call(t, nil, "GET", "/events/"+ev, nil); strings.Contains(string(r.Body), "manifest") {
		t.Fatalf("an event page carries a manifest: %s", r.Body)
	}
}

// Finding 12: no value can start a new calendar field, whatever line break it holds.
func TestSecurityEventCalendarCannotBeInjected(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	start := e.clock.now().Add(48 * time.Hour)
	for name, extra := range map[string]map[string]any{
		"a CR in the title":      {"title": "Show\rATTENDEE:mailto:evil@x.co"},
		"a LF in the title":      {"title": "Show\nURL:https://evil.test"},
		"a control in the venue": {"venue": map[string]any{"name": "Eko\x0bHotel", "city": "Lagos", "country": "Nigeria"}},
		"a CR in the city":       {"venue": map[string]any{"name": "Eko", "city": "Lagos\rX-EVIL:1", "country": "Nigeria"}},
		"a control in the notes": {"description": "Doors at 6\x07pm"},
	} {
		if r := e.call(t, host, "POST", "/events", e.eventBody(start, extra)); r.Status != http.StatusUnprocessableEntity {
			t.Errorf("%s: %d %s, want 422", name, r.Status, r.Body)
		}
	}
	// A description keeps its line breaks, and a stored lone CR still cannot break the calendar.
	id := e.publishedEvent(t, host, start, map[string]any{"description": "Line one\r\nLine two\nLine three"})
	e.exec(t, `UPDATE event SET description = E'Doors\rATTENDEE:mailto:evil@x.co', title = E'Show\rSUMMARY:evil' WHERE id = $1`, id)
	r := e.call(t, nil, "GET", "/events/"+id+".ics", nil)
	if r.Status != 200 {
		t.Fatalf("ics: %d", r.Status)
	}
	summaries := 0
	for _, line := range strings.Split(strings.ReplaceAll(string(r.Body), "\r\n", "\n"), "\n") {
		if strings.HasPrefix(line, "SUMMARY:") {
			summaries++
		}
		if strings.HasPrefix(line, "ATTENDEE") || strings.HasPrefix(line, "X-EVIL") {
			t.Fatalf("a field was injected into the calendar: %q\n%s", line, r.Body)
		}
	}
	if summaries != 1 {
		t.Fatalf("%d SUMMARY fields in the calendar\n%s", summaries, r.Body)
	}
	if strings.Contains(string(r.Body), "\r") && strings.Contains(strings.ReplaceAll(string(r.Body), "\r\n", ""), "\r") {
		t.Fatalf("a bare CR is left in the calendar: %q", r.Body)
	}
}
