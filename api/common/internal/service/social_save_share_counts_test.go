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
