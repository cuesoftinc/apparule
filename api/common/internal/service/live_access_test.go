package service_test

import (
	"context"
	"sync"
	"testing"
)

type goodbyes struct {
	mu   sync.Mutex
	sent [][]string
}

func (g *goodbyes) Ping(context.Context, []string, string, string) {}
func (g *goodbyes) Goodbye(_ context.Context, accounts []string) {
	g.mu.Lock()
	defer g.mu.Unlock()
	g.sent = append(g.sent, append([]string(nil), accounts...))
}

// api/realtime joins a socket to a room only where the room's own routes would
// let that account in, and a block made mid-stream sends both sides a goodbye.
func TestRealtimeLiveAccessFollowsTheRoomGate(t *testing.T) {
	e := socialSetup(t)
	bye := &goodbyes{}
	e.s.Pings = bye
	host := e.designer(t, "host", true)
	viewer := e.shopper(t, "viewer")
	walker := e.shopper(t, "walker")
	ctx := context.Background()
	id := e.goLive(t, host, "Open Night")

	allowed := func(account, live string) bool {
		t.Helper()
		ok, err := e.s.RealtimeLiveAccess(ctx, account, live)
		if err != nil {
			t.Fatal(err)
		}
		return ok
	}
	if !allowed(viewer.AccountID, id) || !allowed(host.AccountID, id) {
		t.Fatal("a viewer and the host may join an open room")
	}
	if allowed(viewer.AccountID, "not-an-id") || allowed(viewer.AccountID, "00000000-0000-4000-8000-000000000001") {
		t.Fatal("an unknown stream is refused")
	}
	if allowed("nope", id) {
		t.Fatal("a bad account id is refused")
	}

	e.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, walker.AccountID)
	if allowed(walker.AccountID, id) {
		t.Fatal("a suspended account is refused")
	}

	if err := e.s.SetBlock(ctx, viewer, host.Username, true); err != nil {
		t.Fatal(err)
	}
	if allowed(viewer.AccountID, id) {
		t.Fatal("a blocked pair is refused")
	}
	if len(bye.sent) != 1 || len(bye.sent[0]) != 2 {
		t.Fatalf("the block sends both sides a goodbye: %v", bye.sent)
	}
	if err := e.s.SetBlock(ctx, viewer, host.Username, true); err != nil || len(bye.sent) != 1 {
		t.Fatalf("blocking again changes nothing: %v %v", err, bye.sent)
	}

	e.exec(t, `UPDATE live_stream SET status = 'preparing' WHERE id = $1`, id)
	if allowed(walker.AccountID, id) || allowed(host.AccountID, id) != true {
		t.Fatal("a preparing stream is the host's alone")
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
	if ok, _ := e.s.RealtimeLiveAccess(ctx, walker.AccountID, id); ok {
		t.Fatal("no ticket, no room")
	}
	if ok, _ := e.s.RealtimeLiveAccess(ctx, buyer.AccountID, id); !ok {
		t.Fatal("a ticket holder is let in")
	}
}
