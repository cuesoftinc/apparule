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
		_, feed := g.call(t, who, "GET", "/feed?tab=for_you", nil)
		for _, id := range glueIDs(glueItems(t, feed)) {
			for owner, post := range posts {
				if id == post && owner != who.AccountID {
					t.Errorf("%s's feed shows the other side's look %s", who.Username, id)
				}
			}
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
