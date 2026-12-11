package service_test

import (
	"context"
	"slices"
	"testing"
)

// Typing reaches active members only: not the Requests folder, not a blocked
// pair, and nobody when the typist is not an active member.
func TestRealtimeAudienceIsActiveMembersWithoutBlocks(t *testing.T) {
	c := newChat(t)
	kiki, nneka, zed := c.user(t, "kiki"), c.user(t, "nneka"), c.user(t, "zed")
	c.adult(t, kiki, nneka, zed)
	conv := c.open(t, kiki, nneka, "hello")
	ctx := context.Background()

	c.sql(t, `UPDATE conversation_member SET state = 'requested' WHERE conversation_id = $1 AND account_id = $2`, conv, nneka.AccountID)
	got, err := c.s.RealtimeAudience(ctx, kiki.AccountID, conv)
	if err != nil || len(got) != 0 {
		t.Fatalf("a request waiting in Requests gets no typing: %v %v", got, err)
	}
	c.sql(t, `UPDATE conversation_member SET state = 'active' WHERE conversation_id = $1 AND account_id = $2`, conv, nneka.AccountID)
	got, err = c.s.RealtimeAudience(ctx, kiki.AccountID, conv)
	if err != nil || !slices.Equal(got, []string{nneka.AccountID}) {
		t.Fatalf("audience: %v %v", got, err)
	}
	if got, _ := c.s.RealtimeAudience(ctx, zed.AccountID, conv); len(got) != 0 {
		t.Fatalf("a stranger is not heard: %v", got)
	}
	if got, _ := c.s.RealtimeAudience(ctx, kiki.AccountID, "not-an-id"); len(got) != 0 {
		t.Fatalf("a bad id: %v", got)
	}
	c.sql(t, `INSERT INTO block (blocker_id, blocked_id) VALUES ($1, $2)`, nneka.AccountID, kiki.AccountID)
	if got, _ := c.s.RealtimeAudience(ctx, kiki.AccountID, conv); len(got) != 0 {
		t.Fatalf("a block hides typing: %v", got)
	}
}
