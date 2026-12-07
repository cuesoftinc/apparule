package service_test

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// blockedPairCall is one thing a person may try on another's account or
// content. refused is the code every refusal answers with under a block.
type blockedPairCall struct {
	name    string
	refused string
	call    func(t *testing.T, g *glue, actor, owner *service.Principal, post string) (int, map[string]any)
}

// blockedPairCalls is the rule of flows/trust-safety.md §3 as one list: with a
// block either way, the actor cannot read the owner's profile, list or posts,
// cannot follow, like, save, share, repost, comment, request, report or
// message them, and every refusal reads as nothing there (a block is never
// revealed); messaging answers its one code.
var blockedPairCalls = []blockedPairCall{
	{"read the profile", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "GET", "/profiles/"+o.Username, nil)
	}},
	{"list the profile's looks", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "GET", "/profiles/"+o.Username+"/posts", nil)
	}},
	{"list the profile's followers", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "GET", "/profiles/"+o.Username+"/followers", nil)
	}},
	{"list the profile's reposts", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "GET", "/profiles/"+o.Username+"/reposts", nil)
	}},
	{"read a look", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "GET", "/posts/"+post, nil)
	}},
	{"read its comments", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "GET", "/posts/"+post+"/comments", nil)
	}},
	{"follow", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "POST", "/follows/"+o.Username, nil)
	}},
	{"like", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/like", nil)
	}},
	{"save", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/save", nil)
	}},
	{"share", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/share", nil)
	}},
	{"repost", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/repost", nil)
	}},
	{"comment", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/comments", map[string]any{"body": "lovely work"})
	}},
	{"request an outfit", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/posts/"+post+"/requests", map[string]any{
			"session_id": "00000000-0000-4000-8000-000000000001",
			"delivery": map[string]any{"recipient_name": "A", "phone": "+10000000000", "line1": "1 Road",
				"city": "City", "state": "State", "country": "US"},
		})
	}},
	{"report the account", "not_found", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "POST", "/reports", map[string]any{"subject_kind": "account", "subject_id": o.Username, "reason": "spam"})
	}},
	{"report a look", "not_found", func(t *testing.T, g *glue, a, _ *service.Principal, post string) (int, map[string]any) {
		return g.call(t, a, "POST", "/reports", map[string]any{"subject_kind": "post", "subject_id": post, "reason": "spam"})
	}},
	{"message", "messaging_unavailable", func(t *testing.T, g *glue, a, o *service.Principal, _ string) (int, map[string]any) {
		return g.call(t, a, "POST", "/conversations", map[string]any{"members": []string{o.AccountID}})
	}},
}

// TestABlockedPairCanDoNothingToEachOther runs every call of the rule both
// ways. Each call first answers something other than its refusal while the
// pair is clear, so a refusal later is the block and not a wrong route.
func TestABlockedPairCanDoNothingToEachOther(t *testing.T) {
	g := glueSetup(t)
	blocker := g.maker(t, "ada")
	blocked := g.maker(t, "bola")
	posts := map[string]string{
		blocker.AccountID: g.post(t, blocker, "ada look", 2),
		blocked.AccountID: g.post(t, blocked, "bola look", 1),
	}
	ways := []struct {
		name         string
		actor, owner *service.Principal
	}{
		{"the blocked account on the blocker", blocked, blocker},
		{"the blocker on the blocked account", blocker, blocked},
	}

	for _, w := range ways {
		for _, c := range blockedPairCalls {
			st, body := c.call(t, g, w.actor, w.owner, posts[w.owner.AccountID])
			if st == 404 || glueErrCode(body) == c.refused {
				t.Fatalf("%s, before any block, %s: %d %v", w.name, c.name, st, body)
			}
		}
	}
	// Before the block each side's feed lists the other's look, so its absence
	// later is the block and not a feed that never listed it.
	for _, who := range []*service.Principal{blocker, blocked} {
		if n := otherLooksIn(t, g, who, posts); n != 1 {
			t.Fatalf("%s's feed lists %d of the other side's looks before the block, want 1", who.Username, n)
		}
	}

	if st, body := g.call(t, blocker, "POST", "/blocks/"+blocked.Username, nil); st != 204 {
		t.Fatalf("block: %d %v", st, body)
	}
	checked := 0
	for _, w := range ways {
		for _, c := range blockedPairCalls {
			st, body := c.call(t, g, w.actor, w.owner, posts[w.owner.AccountID])
			if code := glueErrCode(body); code != c.refused {
				t.Errorf("%s, %s: %d %v, want %s", w.name, c.name, st, body, c.refused)
			}
			checked++
		}
	}
	if want := 2 * len(blockedPairCalls); checked != want || checked == 0 {
		t.Fatalf("checked %d calls, want %d", checked, want)
	}

	// Neither side's feed carries the other.
	for _, who := range []*service.Principal{blocker, blocked} {
		if n := otherLooksIn(t, g, who, posts); n != 0 {
			t.Errorf("%s's feed shows %d of the other side's looks", who.Username, n)
		}
	}

	if st, body := g.call(t, blocker, "DELETE", "/blocks/"+blocked.Username, nil); st != 204 {
		t.Fatalf("unblock: %d %v", st, body)
	}
	for _, w := range ways {
		if st, body := g.call(t, w.actor, "GET", "/profiles/"+w.owner.Username, nil); st != 200 {
			t.Errorf("%s, after the unblock, reads the profile: %d %v", w.name, st, body)
		}
	}
}

// otherLooksIn counts the looks of posts not by [who] that [who]'s For You
// feed lists.
func otherLooksIn(t *testing.T, g *glue, who *service.Principal, posts map[string]string) int {
	t.Helper()
	st, feed := g.call(t, who, "GET", "/feed?tab=for_you", nil)
	if st != 200 {
		t.Fatalf("%s's feed: %d %v", who.Username, st, feed)
	}
	n := 0
	for _, id := range glueIDs(glueItems(t, feed)) {
		for owner, post := range posts {
			if id == post && owner != who.AccountID {
				n++
			}
		}
	}
	return n
}

// blockRows reads the staff queue's blocked rows on [subject].
func blockRows(t *testing.T, g *glue, staff *service.Principal, subject string) []map[string]any {
	t.Helper()
	st, q := g.call(t, staff, "GET", "/moderation/queue?subject_kind=account&limit=100", nil)
	if st != 200 {
		t.Fatalf("queue: %d %v", st, q)
	}
	var rows []map[string]any
	for _, it := range glueItems(t, q) {
		if it["reason"] == "blocked" && it["subject_id"] == subject {
			rows = append(rows, it)
		}
	}
	return rows
}

// TestABlockTellsStaffAndNotTheBlockedAccount: Apple 1.2 asks that a block
// notifies the developer. A new block files one row in the staff queue (who
// blocked whom, from which content); the blocked account is told nothing and
// the blocker's own reads do not change.
func TestABlockTellsStaffAndNotTheBlockedAccount(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	bola := g.maker(t, "bola")
	cara := g.maker(t, "cara")
	staff := g.staff(t)
	look := g.post(t, bola, "bola look", 1)
	notes := func(who *service.Principal) int {
		return g.count(t, `SELECT count(*) FROM notification WHERE account_id = $1`, who.AccountID)
	}
	before := notes(bola)
	if n := len(blockRows(t, g, staff, bola.AccountID)); n != 0 {
		t.Fatalf("no block yet, %d rows", n)
	}

	if st, b := g.call(t, ada, "POST", "/blocks/"+bola.Username, map[string]any{"from_kind": "post", "from_id": look}); st != 204 {
		t.Fatalf("block: %d %v", st, b)
	}
	rows := blockRows(t, g, staff, bola.AccountID)
	if len(rows) != 1 {
		t.Fatalf("one block files one staff row, got %v", rows)
	}
	row := rows[0]
	reporter, _ := row["reporter"].(map[string]any)
	if reporter == nil || reporter["username"] != ada.Username || row["source"] != "user" || row["status"] != "open" ||
		row["detail"] != "Blocked from post "+look {
		t.Fatalf("the row names who blocked whom and from where: %v", row)
	}
	if got := notes(bola); got != before {
		t.Fatalf("the blocked account is told nothing: %d notifications, had %d", got, before)
	}
	// The blocker's own list is the block alone.
	_, list := g.call(t, ada, "GET", "/blocks", nil)
	if items := glueItems(t, list); len(items) != 1 {
		t.Fatalf("the blocker's list is the one block: %v", items)
	}

	// The same block again, or a re-block while the row is open, adds nothing.
	g.call(t, ada, "POST", "/blocks/"+bola.Username, nil)
	g.call(t, ada, "DELETE", "/blocks/"+bola.Username, nil)
	g.call(t, ada, "POST", "/blocks/"+bola.Username, nil)
	if n := len(blockRows(t, g, staff, bola.AccountID)); n != 1 {
		t.Fatalf("one open row per pair, got %d", n)
	}

	// The row is not a report the blocker made: after an unblock, a report on
	// the account is filed as its own row.
	g.call(t, ada, "DELETE", "/blocks/"+bola.Username, nil)
	st, rep := g.call(t, ada, "POST", "/reports", map[string]any{"subject_kind": "account", "subject_id": bola.Username, "reason": "spam"})
	if st != 201 || rep["reason"] != "spam" {
		t.Fatalf("a report after the block is its own: %d %v", st, rep)
	}

	// A block with no body names no source; an unknown source is left out.
	if st, b := g.call(t, cara, "POST", "/blocks/"+bola.Username, nil); st != 204 {
		t.Fatalf("block without a source: %d %v", st, b)
	}
	if st, b := g.call(t, ada, "POST", "/blocks/"+cara.Username, map[string]any{"from_kind": "nonsense", "from_id": "x"}); st != 204 {
		t.Fatalf("block with an unknown source: %d %v", st, b)
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE reason = 'blocked' AND detail = 'Blocked'`); n != 2 {
		t.Fatalf("two blocks with no source the queue can name, got %d", n)
	}
}
