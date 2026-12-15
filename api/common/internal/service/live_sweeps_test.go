package service_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

func TestLiveReaper(t *testing.T) {
	e := socialSetup(t)
	ctx := context.Background()
	sweep := func() {
		t.Helper()
		if err := e.s.LiveReaper(ctx); err != nil {
			t.Fatal(err)
		}
	}
	status := func(id string) string {
		return e.text(t, `SELECT status || '/' || coalesce(ended_reason, '') FROM live_stream WHERE id = $1`, id)
	}

	// A scheduled stream opens its channel 30 minutes before the start: not before.
	sched := e.designer(t, "sched", true)
	far := e.newLive(t, sched, "Tomorrow", map[string]any{"scheduled_at": iso(e.clock.now().Add(5 * time.Hour))})
	near := e.newLive(t, e.designer(t, "near", true), "Soon", map[string]any{"scheduled_at": iso(e.clock.now().Add(3 * time.Hour))})
	e.exec(t, `UPDATE live_stream SET scheduled_at = $2 WHERE id = $1`, near, e.clock.now().Add(20*time.Minute))
	sweep()
	if status(far) != "scheduled/" || status(near) != "preparing/" {
		t.Fatalf("channel opening: far %s near %s", status(far), status(near))
	}
	asked := e.outbox(t, kafka.EventLiveRequested)
	if len(asked) != 1 || asked[0]["stream_id"] != near || asked[0]["action"] != "create" || asked[0]["max_seconds"] != float64(14400) {
		t.Fatalf("channel request: %v", asked)
	}
	sweep()
	if n := len(e.outbox(t, kafka.EventLiveRequested)); n != 0 {
		t.Fatalf("a second sweep asked %d more times", n)
	}
	// A host with a stream already open waits.
	busy := e.designer(t, "busy", true)
	open := e.newLive(t, busy, "Open now", nil)
	waiting := e.newLive(t, busy, "Next", map[string]any{"scheduled_at": iso(e.clock.now().Add(3 * time.Hour))})
	e.exec(t, `UPDATE live_stream SET scheduled_at = $2 WHERE id = $1`, waiting, e.clock.now().Add(10*time.Minute))
	sweep()
	if status(waiting) != "scheduled/" || status(open) != "preparing/" {
		t.Fatalf("a busy host: %s %s", status(waiting), status(open))
	}
	e.exec(t, `UPDATE live_stream SET status = 'ended', ended_at = now(), ended_reason = 'host' WHERE id = $1`, open)
	sweep()
	if status(waiting) != "preparing/" {
		t.Fatalf("after the first ended: %s", status(waiting))
	}
	e.outbox(t, kafka.EventLiveRequested)

	// Never started within 30 minutes, past the 4 hour cap, and an encoder gone for 5 minutes all end.
	never := e.newLive(t, e.designer(t, "never", true), "Never", nil)
	e.exec(t, `UPDATE live_stream SET created_at = now() - interval '31 minutes' WHERE id = $1`, never)
	young := e.newLive(t, e.designer(t, "young", true), "Young", nil)
	e.exec(t, `UPDATE live_stream SET created_at = now() - interval '29 minutes' WHERE id = $1`, young)
	capped := e.goLive(t, e.designer(t, "capped", true), "Capped")
	e.exec(t, `UPDATE live_stream SET started_at = now() - interval '4 hours 1 minute' WHERE id = $1`, capped)
	fresh := e.goLive(t, e.designer(t, "fresh", true), "Fresh")
	e.exec(t, `UPDATE live_stream SET started_at = now() - interval '3 hours 59 minutes' WHERE id = $1`, fresh)
	// The encoder connected 20 minutes ago (goLive stamps it now).
	connectedEarlier := func(id string) {
		e.exec(t, `UPDATE live_stream SET ingest_connected_at = $2 WHERE id = $1`, id, e.clock.now().Add(-20*time.Minute))
	}
	lost := e.goLive(t, e.designer(t, "lost", true), "Lost")
	connectedEarlier(lost)
	e.state(t, "", map[string]any{"stream_id": lost, "state": "ingest_lost", "at": iso(e.clock.now().Add(-6 * time.Minute))})
	blip := e.goLive(t, e.designer(t, "blip", true), "Blip")
	connectedEarlier(blip)
	e.state(t, "", map[string]any{"stream_id": blip, "state": "ingest_lost", "at": iso(e.clock.now().Add(-6 * time.Minute))})
	e.state(t, "", map[string]any{"stream_id": blip, "state": "ingest_connected", "at": iso(e.clock.now().Add(-5 * time.Minute))})
	short := e.goLive(t, e.designer(t, "short", true), "Short")
	connectedEarlier(short)
	e.state(t, "", map[string]any{"stream_id": short, "state": "ingest_lost", "at": iso(e.clock.now().Add(-4 * time.Minute))})
	e.outbox(t, kafka.EventLiveRequested)
	sweep()
	for id, want := range map[string]string{never: "ended/idle", young: "preparing/", capped: "ended/cap", fresh: "live/", lost: "ended/idle", blip: "live/", short: "live/"} {
		if got := status(id); got != want {
			t.Fatalf("%s: %s, want %s", id, got, want)
		}
	}
	reasons := map[string]string{}
	for _, a := range e.outbox(t, kafka.EventLiveRequested) {
		if a["action"] == "end" {
			reasons[a["stream_id"].(string)] = a["reason"].(string)
		}
	}
	if len(reasons) != 3 || reasons[never] != "reaper" || reasons[capped] != "cap" || reasons[lost] != "idle" {
		t.Fatalf("end requests: %v", reasons)
	}
	if n := e.count(t, `SELECT count(*) FROM account_strike`); n != 0 {
		t.Fatalf("an idle end struck a host")
	}

	// The minute flush stores the peak and unique viewers.
	for i, who := range []string{"v1", "v2", "v3"} {
		if r := e.call(t, e.shopper(t, who), "POST", "/live/"+fresh+"/join", nil); r.Status != 200 {
			t.Fatalf("join %d: %d", i, r.Status)
		}
	}
	sweep()
	if got := e.count(t, `SELECT peak_viewers * 10 + unique_viewers FROM live_stream WHERE id = $1`, fresh); got != 33 {
		t.Fatalf("flushed peak and unique: %d", got)
	}
	e.clock.advance(time.Hour) // the viewers fall out of the window; the peak stays
	sweep()
	if got := e.count(t, `SELECT peak_viewers * 10 + unique_viewers FROM live_stream WHERE id = $1`, fresh); got != 33 {
		t.Fatalf("the peak went down: %d", got)
	}
}

func TestLiveCommentsAreKeptSevenDaysUnlessHeld(t *testing.T) {
	e := socialSetup(t)
	ctx := context.Background()
	host := e.designer(t, "host", true)
	fan := e.shopper(t, "fan")
	old, held, recent := e.goLive(t, host, "Old"), "", ""
	e.call(t, fan, "POST", "/live/"+old+"/comments", map[string]any{"body": "old hello"})
	e.call(t, host, "POST", "/live/"+old+"/end", nil)
	host2 := e.designer(t, "host2", true)
	held = e.goLive(t, host2, "Held")
	e.call(t, fan, "POST", "/live/"+held+"/comments", map[string]any{"body": "held hello"})
	e.call(t, host2, "POST", "/live/"+held+"/end", nil)
	host3 := e.designer(t, "host3", true)
	recent = e.goLive(t, host3, "Recent")
	e.call(t, fan, "POST", "/live/"+recent+"/comments", map[string]any{"body": "recent hello"})
	e.call(t, host3, "POST", "/live/"+recent+"/end", nil)
	e.exec(t, `UPDATE live_stream SET ended_at = now() - interval '8 days' WHERE id IN ($1, $2)`, old, held)
	e.exec(t, `UPDATE live_stream SET ended_at = now() - interval '6 days' WHERE id = $1`, recent)
	e.exec(t, `INSERT INTO report (reporter_id, subject_kind, subject_id, subject_preview, reason) VALUES ($1, 'live', $2, '{}', 'harassment')`, fan.AccountID, held)

	if err := e.s.LiveReaper(ctx); err != nil {
		t.Fatal(err)
	}
	for id, want := range map[string]int{old: 0, held: 1, recent: 1} {
		if got := e.count(t, `SELECT count(*) FROM live_comment WHERE stream_id = $1`, id); got != want {
			t.Fatalf("comments of %s: %d, want %d", id, got, want)
		}
	}
}

// docs/flows/trust-safety.md §5: the live provider sleeps between requests, so common asks it once a minute to sample the
// streams that are open, and never wakes it for a minute with none.
func TestLiveSampleAsksTheProviderOnlyWhileAStreamIsOpen(t *testing.T) {
	e := socialSetup(t)
	ctx := context.Background()
	asked := 0
	e.s.LiveSweep = func(context.Context) error { asked++; return nil }
	if err := e.s.LiveSample(ctx); err != nil || asked != 0 {
		t.Fatalf("no stream open: asked %d, err %v", asked, err)
	}
	e.goLive(t, e.designer(t, "sampled", true), "On air")
	if err := e.s.LiveSample(ctx); err != nil || asked != 1 {
		t.Fatalf("a stream is live: asked %d, err %v", asked, err)
	}
	e.s.LiveSweep = func(context.Context) error { return errors.New("provider unreachable") }
	if err := e.s.LiveSample(ctx); err == nil {
		t.Fatal("a provider that could not be reached was not reported as a failing sweep")
	}
}
