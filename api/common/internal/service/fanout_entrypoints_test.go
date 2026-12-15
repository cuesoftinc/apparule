package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"
)

// Every way to reach an account that does not follow the sender is counted for
// the fan-out flag (flows/trust-safety.md §3), because the count lives in `as`,
// which every service call runs through.
func TestEveryPathToAStrangerIsCountedForTheFanOutFlag(t *testing.T) {
	g := glueSetup(t)
	sender := g.person(t, "sender")
	reached := func(who string) int {
		return g.count(t, `SELECT count(DISTINCT target_id) FROM fanout_attempt WHERE sender_id = $1 AND target_id = $2`, sender.AccountID, who)
	}

	dm := g.person(t, "dm")
	if st, b := g.call(t, sender, "POST", "/conversations", map[string]any{"members": []string{dm.AccountID}, "message": map[string]any{"kind": "text", "body": "hello"}}); st != 201 {
		t.Fatalf("message to a stranger: %d %v", st, b)
	}
	author := g.maker(t, "author")
	story, _ := g.story(t, author, "everyone", 20)
	if st, b := g.call(t, sender, "POST", "/stories/"+story+"/reply", map[string]any{"body": "love it"}); st != 200 && st != 201 {
		t.Fatalf("story reply: %d %v", st, b)
	}
	m1, m2 := g.person(t, "m1"), g.person(t, "m2")
	if st, b := g.call(t, sender, "POST", "/conversations", map[string]any{"members": []string{m1.AccountID, m2.AccountID}, "title": "Group"}); st != 201 {
		t.Fatalf("group of strangers: %d %v", st, b)
	}
	for name, who := range map[string]string{"a direct message": dm.AccountID, "a story reply": author.AccountID, "a group member": m1.AccountID, "the other group member": m2.AccountID} {
		if reached(who) != 1 {
			t.Errorf("%s to a stranger was not counted", name)
		}
	}
}

// A request that is cancelled mid-flight, or a client that hangs up, cannot dodge the count.
func TestACancelledRequestStillRecordsWhoItReached(t *testing.T) {
	g := glueSetup(t)
	sender := g.person(t, "sender")
	target := g.person(t, "target")
	ctx, cancel := context.WithCancel(context.Background())
	_ = g.s.AsForTest(ctx, sender, func(tx pgx.Tx, note func(ids ...string)) error {
		note(target.AccountID)
		cancel()
		return ctx.Err() // the request is gone and the transaction rolls back
	})
	if n := g.count(t, `SELECT count(*) FROM fanout_attempt WHERE sender_id = $1 AND target_id = $2`, sender.AccountID, target.AccountID); n != 1 {
		t.Fatalf("a cancelled request left %d attempts, want 1", n)
	}
}
