package service_test

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// wantCounts checks the rail counters of one post or Reel object; a negative
// repost skips the repost counter for shapes that do not carry it.
func wantCounts(t *testing.T, where string, got map[string]any, like, repost, save, share float64) {
	t.Helper()
	if got["like_count"] != like || got["save_count"] != save || got["share_count"] != share || (repost >= 0 && got["repost_count"] != repost) {
		t.Fatalf("%s: like %v repost %v save %v share %v, want like %v repost %v save %v share %v (object %v)", where,
			got["like_count"], got["repost_count"], got["save_count"], got["share_count"], like, repost, save, share, got)
	}
}

func itemFor(t *testing.T, where string, out map[string]any, id string) map[string]any {
	t.Helper()
	for _, it := range glueItems(t, out) {
		if it["id"] == id {
			return it
		}
	}
	t.Fatalf("%s does not list %s: %v", where, id, out)
	return nil
}

func TestSaveAndShareCountsOnPosts(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	rita := g.person(t, "rita")
	post := g.post(t, ada, "ankara dress", 2)

	detail := func(who *service.Principal) map[string]any {
		st, m := g.call(t, who, "GET", "/posts/"+post, nil)
		if st != 200 {
			t.Fatalf("post detail: %d %v", st, m)
		}
		return m
	}
	wantCounts(t, "a new post", detail(sam), 0, 0, 0, 0)

	if st, _ := g.call(t, sam, "POST", "/posts/"+post+"/save", nil); st != 204 {
		t.Fatalf("save: %d", st)
	}
	if st, _ := g.call(t, sam, "POST", "/posts/"+post+"/save", nil); st != 204 {
		t.Fatalf("a second save: %d", st)
	}
	got := detail(sam)
	wantCounts(t, "after one account saves twice", got, 0, 0, 1, 0)
	if got["saved"] != true {
		t.Fatalf("the saver sees saved: %v", got)
	}
	if got := detail(rita); got["saved"] != false {
		t.Fatalf("another account does not see the save as its own: %v", got)
	}
	g.call(t, rita, "POST", "/posts/"+post+"/save", nil)
	wantCounts(t, "two accounts saved", detail(rita), 0, 0, 2, 0)

	// Every shape a post comes in carries the count.
	_, feed := g.call(t, sam, "GET", "/feed?tab=for_you", nil)
	wantCounts(t, "the For You feed card", itemFor(t, "for_you", feed, post), 0, 0, 2, 0)
	_, saved := g.call(t, sam, "GET", "/me/saved", nil)
	wantCounts(t, "the saved list", itemFor(t, "saved", saved, post), 0, -1, 2, 0)
	_, grid := g.call(t, sam, "GET", "/profiles/"+ada.Username+"/posts", nil)
	wantCounts(t, "the profile grid", itemFor(t, "profile posts", grid, post), 0, -1, 2, 0)

	if st, _ := g.call(t, sam, "DELETE", "/posts/"+post+"/save", nil); st != 204 {
		t.Fatalf("unsave: %d", st)
	}
	if st, _ := g.call(t, sam, "DELETE", "/posts/"+post+"/save", nil); st != 204 {
		t.Fatalf("a second unsave: %d", st)
	}
	got = detail(sam)
	wantCounts(t, "after one unsave", got, 0, 0, 1, 0)
	if got["saved"] != false {
		t.Fatalf("the saver no longer sees saved: %v", got)
	}
	if n := g.count(t, `SELECT save_count FROM post WHERE id = $1`, post); n != 1 {
		t.Fatalf("save_count column is %d, want the 1 remaining row", n)
	}

	// Shares count distinct accounts and show on the same object.
	g.call(t, sam, "POST", "/posts/"+post+"/share", nil)
	g.call(t, sam, "POST", "/posts/"+post+"/share", nil)
	g.call(t, rita, "POST", "/posts/"+post+"/share", nil)
	wantCounts(t, "two accounts shared", detail(sam), 0, 0, 1, 2)

	// Like and repost refetch with the right numbers after a toggle.
	g.call(t, sam, "POST", "/posts/"+post+"/like", nil)
	g.call(t, rita, "POST", "/posts/"+post+"/like", nil)
	g.call(t, sam, "POST", "/posts/"+post+"/repost", nil)
	wantCounts(t, "likes and a repost", detail(sam), 2, 1, 1, 2)
	g.call(t, rita, "DELETE", "/posts/"+post+"/like", nil)
	g.call(t, sam, "DELETE", "/posts/"+post+"/repost", nil)
	wantCounts(t, "after an unlike and an unrepost", detail(sam), 1, 0, 1, 2)
}

func TestSaveAndShareCountsOnReels(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	rita := g.person(t, "rita")
	reel := g.post(t, ada, "aso oke runway", 2)
	g.reel(t, reel, "ready")

	detail := func(who *service.Principal) map[string]any {
		st, m := g.call(t, who, "GET", "/posts/"+reel, nil)
		if st != 200 || m["kind"] != "reel" {
			t.Fatalf("reel detail: %d %v", st, m)
		}
		return m
	}
	wantCounts(t, "a new Reel", detail(sam), 0, 0, 0, 0)

	g.call(t, sam, "POST", "/posts/"+reel+"/save", nil)
	g.call(t, rita, "POST", "/posts/"+reel+"/save", nil)
	g.call(t, rita, "POST", "/posts/"+reel+"/save", nil)
	g.call(t, sam, "POST", "/posts/"+reel+"/share", nil)
	g.call(t, sam, "POST", "/posts/"+reel+"/share", nil)
	g.call(t, rita, "POST", "/posts/"+reel+"/share", nil)
	g.call(t, sam, "POST", "/posts/"+reel+"/like", nil)
	g.call(t, rita, "POST", "/posts/"+reel+"/repost", nil)
	got := detail(sam)
	wantCounts(t, "Reel detail", got, 1, 1, 2, 2)
	if got["saved"] != true || got["liked"] != true || got["reposted"] != false {
		t.Fatalf("the caller's own flags: %v", got)
	}

	_, rail := g.call(t, sam, "GET", "/reels", nil)
	wantCounts(t, "For You Reels", itemFor(t, "reels", rail, reel), 1, 1, 2, 2)
	_, grid := g.call(t, sam, "GET", "/profiles/"+ada.Username+"/reels", nil)
	wantCounts(t, "profile Reels", itemFor(t, "profile reels", grid, reel), 1, 1, 2, 2)
	_, feed := g.call(t, sam, "GET", "/feed?tab=for_you", nil)
	wantCounts(t, "the feed card of a Reel", itemFor(t, "for_you", feed, reel), 1, 1, 2, 2)

	g.call(t, sam, "DELETE", "/posts/"+reel+"/save", nil)
	_, rail = g.call(t, sam, "GET", "/reels", nil)
	got = itemFor(t, "reels", rail, reel)
	wantCounts(t, "For You Reels after an unsave", got, 1, 1, 1, 2)
	if got["saved"] != false {
		t.Fatalf("saved is cleared for the caller: %v", got)
	}
}

func TestSaveAndShareCountsOnReplays(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	replay := g.post(t, ada, "fashion week replay", 2)
	g.reel(t, replay, "ready")
	g.exec(t, `UPDATE post SET kind = 'replay' WHERE id = $1`, replay)

	g.call(t, sam, "POST", "/posts/"+replay+"/save", nil)
	g.call(t, sam, "POST", "/posts/"+replay+"/share", nil)
	st, live := g.call(t, sam, "GET", "/live", nil)
	if st != 200 {
		t.Fatalf("live: %d %v", st, live)
	}
	var found map[string]any
	for _, r := range live["replays"].([]any) {
		if m := r.(map[string]any); m["id"] == replay {
			found = m
		}
	}
	if found == nil {
		t.Fatalf("the replay is not listed: %v", live)
	}
	wantCounts(t, "a listed replay", found, 0, 0, 1, 1)
}
