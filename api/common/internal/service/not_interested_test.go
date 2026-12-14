package service_test

import (
	"slices"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func styled(t *testing.T, g *glue, id string, tags ...string) {
	t.Helper()
	g.exec(t, `UPDATE post SET style_tags = $2 WHERE id = $1`, id, tags)
}

func getIDs(t *testing.T, g *glue, who *service.Principal, path string) []string {
	t.Helper()
	st, out := g.call(t, who, "GET", path, nil)
	if st != 200 {
		t.Fatalf("GET %s: %d %v", path, st, out)
	}
	return glueIDs(glueItems(t, out))
}

func TestNotInterestedIsIdempotentStoredPerViewerAndUndoable(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam, rita := g.person(t, "sam"), g.person(t, "rita")
	post := g.post(t, ada, "ankara dress", 2)
	styled(t, g, post, "ankara", "gown")

	if st, _ := g.call(t, nil, "POST", "/posts/"+post+"/not-interested", nil); st != 401 {
		t.Fatalf("signed out: %d", st)
	}
	for i := 0; i < 3; i++ {
		if st, body := g.call(t, sam, "POST", "/posts/"+post+"/not-interested", nil); st != 204 {
			t.Fatalf("repeat %d: %d %v", i, st, body)
		}
	}
	if n := g.count(t, `SELECT count(*) FROM post_not_interested WHERE account_id = $1 AND post_id = $2`, sam.AccountID, post); n != 1 {
		t.Fatalf("three taps store one row: %d", n)
	}
	if n := g.count(t, `SELECT count(*) FROM post_not_interested WHERE account_id = $1`, rita.AccountID); n != 0 {
		t.Fatalf("another viewer is untouched: %d", n)
	}
	if n := g.count(t, `SELECT cardinality(style_tags) FROM post_not_interested WHERE account_id = $1 AND designer_id = $2`, sam.AccountID, *ada.DesignerID); n != 2 {
		t.Fatalf("the designer and both style tags are kept: %d", n)
	}
	if got := getIDs(t, g, sam, "/feed?tab=for_you"); len(got) != 0 {
		t.Fatalf("hidden from For You: %v", got)
	}
	if got := getIDs(t, g, rita, "/feed?tab=for_you"); len(got) != 1 {
		t.Fatalf("another viewer still sees it: %v", got)
	}

	for i := 0; i < 3; i++ {
		if st, body := g.call(t, sam, "DELETE", "/posts/"+post+"/not-interested", nil); st != 204 {
			t.Fatalf("undo %d: %d %v", i, st, body)
		}
	}
	if n := g.count(t, `SELECT count(*) FROM post_not_interested`); n != 0 {
		t.Fatalf("undo leaves none: %d", n)
	}
	if got := getIDs(t, g, sam, "/feed?tab=for_you"); len(got) != 1 {
		t.Fatalf("undo brings it back: %v", got)
	}
	for _, id := range []string{"00000000-0000-0000-0000-000000000000", "nope"} {
		if st, _ := g.call(t, sam, "POST", "/posts/"+id+"/not-interested", nil); st != 404 {
			t.Fatalf("a post that is not there (%s): %d", id, st)
		}
	}
}

func TestNotInterestedHidesTheExactPostEverywhereButKeepsFollowedDesigners(t *testing.T) {
	g := glueSetup(t)
	ada, bo := g.maker(t, "ada"), g.maker(t, "bo")
	me := g.person(t, "me")
	g.follow(t, me, ada)
	hidden, other := g.post(t, ada, "hidden look", 3), g.post(t, ada, "other ada look", 2)
	bos := g.post(t, bo, "bo look", 1)
	reel := g.post(t, ada, "ada reel", 4)
	g.reel(t, reel, "ready")

	for _, id := range []string{hidden, reel} {
		if st, _ := g.call(t, me, "POST", "/posts/"+id+"/not-interested", nil); st != 204 {
			t.Fatalf("tap %s: %d", id, st)
		}
	}
	following := getIDs(t, g, me, "/feed?tab=following")
	if slices.Contains(following, hidden) || !slices.Contains(following, other) {
		t.Fatalf("Following keeps the followed designer's other post and drops the exact one: %v", following)
	}
	for _, path := range []string{"/feed?tab=for_you", "/explore"} {
		got := getIDs(t, g, me, path)
		if slices.Contains(got, hidden) || !slices.Contains(got, bos) {
			t.Fatalf("%s drops the exact post and keeps the rest: %v", path, got)
		}
	}
	for _, path := range []string{"/reels", "/reels/following"} {
		if got := getIDs(t, g, me, path); slices.Contains(got, reel) {
			t.Fatalf("%s still shows the hidden reel: %v", path, got)
		}
	}
}

func TestNotInterestedDropsAPostHiddenAfterTheFirstPage(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	me := g.person(t, "me")
	g.post(t, ada, "a", 1)
	b, c := g.post(t, ada, "b", 2), g.post(t, ada, "c", 3)
	st, first := g.call(t, me, "GET", "/feed?tab=for_you&limit=1", nil)
	cursor, _ := first["next_cursor"].(string)
	if st != 200 || cursor == "" {
		t.Fatalf("expected a next page: %d %v", st, first)
	}
	for _, id := range []string{b, c} {
		g.call(t, me, "POST", "/posts/"+id+"/not-interested", nil)
	}
	next := getIDs(t, g, me, "/feed?tab=for_you&limit=5&cursor="+cursor)
	if slices.Contains(next, b) || slices.Contains(next, c) {
		t.Fatalf("the frozen page still carries a post hidden since: %v", next)
	}
}

// A tap lowers the designer and the style in For You, and the lowering fades with age.
func TestNotInterestedLowersSimilarLooksInForYouAndFades(t *testing.T) {
	g := glueSetup(t)
	ada, bo, cy := g.maker(t, "ada"), g.maker(t, "bo"), g.maker(t, "cy")
	me := g.person(t, "me")
	tapped := g.post(t, ada, "ada kaftan", 6)
	sameDesigner := g.post(t, ada, "ada bridal", 1)
	sameStyle := g.post(t, bo, "bo kaftan", 2)
	unrelated := g.post(t, cy, "cy suit", 3)
	styled(t, g, tapped, "kaftan", "casual")
	styled(t, g, sameDesigner, "bridal")
	styled(t, g, sameStyle, "kaftan", "casual")
	styled(t, g, unrelated, "suit")
	byAge := []string{sameDesigner, sameStyle, unrelated}

	if got := getIDs(t, g, me, "/feed?tab=for_you"); !slices.Equal(got, append([]string{}, append(byAge, tapped)...)) {
		t.Fatalf("before the tap, newest first: %v", got)
	}
	g.call(t, me, "POST", "/posts/"+tapped+"/not-interested", nil)
	if got := getIDs(t, g, me, "/feed?tab=for_you"); !slices.Equal(got, []string{unrelated, sameDesigner, sameStyle}) {
		t.Fatalf("the same designer and the same style rank below an unrelated look: %v", got)
	}

	g.exec(t, `UPDATE post_not_interested SET created_at = now() - interval '70 days' WHERE account_id = $1`, me.AccountID)
	if got := getIDs(t, g, me, "/feed?tab=for_you"); !slices.Equal(got, byAge) {
		t.Fatalf("past 60 days only the exact post stays hidden and the ranking is back: %v", got)
	}
}

func TestNotInterestedLowersSimilarReelsToo(t *testing.T) {
	g := glueSetup(t)
	ada, cy := g.maker(t, "ada"), g.maker(t, "cy")
	me := g.person(t, "me")
	tapped, sameDesigner, unrelated := g.post(t, ada, "ada reel 1", 6), g.post(t, ada, "ada reel 2", 1), g.post(t, cy, "cy reel", 3)
	for _, id := range []string{tapped, sameDesigner, unrelated} {
		g.reel(t, id, "ready")
	}
	if got := getIDs(t, g, me, "/reels"); got[0] != sameDesigner {
		t.Fatalf("before the tap the newest leads: %v", got)
	}
	g.call(t, me, "POST", "/posts/"+tapped+"/not-interested", nil)
	if got := getIDs(t, g, me, "/reels"); !slices.Equal(got, []string{unrelated, sameDesigner}) {
		t.Fatalf("the designer's other Reel ranks below an unrelated one: %v", got)
	}
}
