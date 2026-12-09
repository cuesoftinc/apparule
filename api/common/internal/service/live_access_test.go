package service_test

import (
	"context"
	"sync"
	"testing"

	"github.com/alicebob/miniredis/v2"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

type rechecks struct {
	mu   sync.Mutex
	sent [][]string
}

func (g *rechecks) Ping(context.Context, []string, string, string) {}
func (g *rechecks) Recheck(_ context.Context, accounts []string) {
	g.mu.Lock()
	defer g.mu.Unlock()
	g.sent = append(g.sent, append([]string(nil), accounts...))
}

// api/realtime joins a socket to a room only where the room's own routes would
// let that account in, and a block made mid-stream makes both sides' sockets
// ask again, without closing anything.
func TestRealtimeLiveAccessFollowsTheRoomGate(t *testing.T) {
	e := socialSetup(t)
	rc := &rechecks{}
	e.s.Pings = rc
	mr := miniredis.RunT(t)
	e.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	host := e.designer(t, "host", true)
	viewer := e.shopper(t, "viewer")
	walker := e.shopper(t, "walker")
	ctx := context.Background()
	id := e.goLive(t, host, "Open Night")

	access := func(account, live string) (bool, bool, string) {
		t.Helper()
		a, err := e.s.RealtimeLiveAccess(ctx, account, live)
		if err != nil {
			t.Fatal(err)
		}
		return a.Allowed, a.Hearts, a.Reason
	}
	if ok, hearts, _ := access(viewer.AccountID, id); !ok || !hearts {
		t.Fatal("a viewer may join an open room and send hearts")
	}
	if ok, hearts, _ := access(host.AccountID, id); !ok || !hearts {
		t.Fatal("the host may")
	}
	if ok, _, why := access(viewer.AccountID, "not-an-id"); ok || why != "not_found" {
		t.Fatalf("an unknown stream: %v %q", ok, why)
	}
	if ok, _, _ := access("nope", id); ok {
		t.Fatal("a bad account id is refused")
	}

	e.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, walker.AccountID)
	if ok, _, why := access(walker.AccountID, id); ok || why != "account_disabled" {
		t.Fatalf("a suspended account: %v %q", ok, why)
	}

	// Muted in the room, or paused from live: still in the room, no hearts.
	e.exec(t, `UPDATE account SET live_suspended_until = now() + interval '1 day' WHERE id = $1`, viewer.AccountID)
	if ok, hearts, why := access(viewer.AccountID, id); !ok || hearts || why != "live_suspended" {
		t.Fatalf("a live pause: %v %v %q", ok, hearts, why)
	}
	e.exec(t, `UPDATE account SET live_suspended_until = NULL WHERE id = $1`, viewer.AccountID)

	if err := e.s.SetBlock(ctx, viewer, host.Username, true); err != nil {
		t.Fatal(err)
	}
	if ok, _, _ := access(viewer.AccountID, id); ok {
		t.Fatal("a blocked pair is refused")
	}
	if len(rc.sent) != 1 || len(rc.sent[0]) != 2 {
		t.Fatalf("the block makes both sides recheck: %v", rc.sent)
	}
	// Flip it back and forth: signals are debounced per target, toggles bounded per pair.
	for i := 0; i < 20; i++ {
		_ = e.s.SetBlock(ctx, viewer, host.Username, i%2 == 1)
	}
	if len(rc.sent) > 1 {
		t.Fatalf("recheck signals are debounced: %d", len(rc.sent))
	}
	err := e.s.SetBlock(ctx, viewer, host.Username, true)
	if err == nil {
		t.Fatal("block toggles on one pair are bounded")
	}

	// Another person blocking the same host is a new pair: it always signals both sides.
	before := len(rc.sent)
	third := e.shopper(t, "third")
	if err := e.s.SetBlock(ctx, third, host.Username, true); err != nil {
		t.Fatal(err)
	}
	if len(rc.sent) != before+1 {
		t.Fatalf("a new pair must signal even inside another pair's debounce: %d then %d", before, len(rc.sent))
	}

	e.exec(t, `UPDATE live_stream SET status = 'ended', ended_at = now(), ended_reason = 'host' WHERE id = $1`, id)
	if ok, _, why := access(host.AccountID, id); ok || why != "not_live" {
		t.Fatalf("a room that is not live: %v %q", ok, why)
	}
}

func TestTicketedRoomNeedsATicketOverTheSocketToo(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "host", true)
	buyer := e.shopper(t, "buyer")
	walker := e.shopper(t, "walker")
	e.s.LiveTickets = holders{buyer.AccountID: true}
	id, _ := ticketedLive(t, e, host)
	ctx := context.Background()
	if a, _ := e.s.RealtimeLiveAccess(ctx, walker.AccountID, id); a.Allowed {
		t.Fatal("no ticket, no room")
	}
	if a, _ := e.s.RealtimeLiveAccess(ctx, buyer.AccountID, id); !a.Allowed {
		t.Fatal("a ticket holder is let in")
	}
}
