package service_test

import (
	"sort"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// A block hides the other account from every list that names other people's
// content, either way round: their looks and Reels in For You, Following,
// Explore and Reels, their story, their comment under a third person's look,
// their name in search, suggestions, follow lists and the notifications they
// caused. Unblock brings back what the block itself did not delete (a follow
// is dropped by a block and stays dropped).
func TestABlockHidesTheOtherAccountFromEverySurface(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	bola := g.maker(t, "bola")
	cara := g.maker(t, "cara")

	type content struct{ look, reel, story, comment string }
	caraLook := g.post(t, cara, "cara look", 4)
	made := map[string]content{}
	for _, o := range []*service.Principal{ada, bola} {
		c := content{look: g.post(t, o, o.Username+" look", 3), reel: g.post(t, o, o.Username+" reel", 2)}
		g.reel(t, c.reel, "ready")
		c.story, _ = g.story(t, o, "everyone", 10)
		c.comment = g.comment(t, o, caraLook, o.Username+" says hello", nil)
		g.follow(t, o, cara)
		g.follow(t, cara, o)
		made[o.AccountID] = c
	}
	g.follow(t, ada, bola)
	g.follow(t, bola, ada)
	// Each likes the other's look, so each has a notification naming the other.
	for _, pair := range [][2]*service.Principal{{ada, bola}, {bola, ada}} {
		if st, body := g.call(t, pair[0], "POST", "/posts/"+made[pair[1].AccountID].look+"/like", nil); st != 200 && st != 201 && st != 204 {
			t.Fatalf("like: %d %v", st, body)
		}
	}

	type surface struct {
		name string
		path string
		want func(c content, o *service.Principal) string
		// followBound surfaces list only people the viewer follows, and a block drops that follow for good.
		followBound bool
	}
	surfaces := []surface{
		{"designer search", "/designers?q=%s", func(_ content, o *service.Principal) string { return o.Username }, false},
		{"explore", "/explore", func(c content, _ *service.Principal) string { return c.look }, false},
		{"explore search", "/explore?q=%s", func(c content, _ *service.Principal) string { return c.look }, false},
		{"for you", "/feed?tab=for_you", func(c content, _ *service.Principal) string { return c.look }, false},
		{"following", "/feed?tab=following", func(c content, _ *service.Principal) string { return c.look }, true},
		{"reels", "/reels", func(c content, _ *service.Principal) string { return c.reel }, false},
		{"reels following", "/reels/following", func(c content, _ *service.Principal) string { return c.reel }, true},
		{"story tray", "/stories/tray", func(_ content, o *service.Principal) string { return o.Username }, true},
		{"comments under a third look", "/posts/" + caraLook + "/comments", func(c content, _ *service.Principal) string { return c.comment }, false},
		{"a third person's followers", "/profiles/" + cara.Username + "/followers", func(_ content, o *service.Principal) string { return o.Username }, false},
		{"a third person's following", "/profiles/" + cara.Username + "/following", func(_ content, o *service.Principal) string { return o.Username }, false},
		{"notifications", "/notifications", func(_ content, o *service.Principal) string { return o.Username }, false},
	}
	sort.Slice(surfaces, func(i, j int) bool { return surfaces[i].name < surfaces[j].name })

	listed := func(viewer, other *service.Principal, s surface) bool {
		t.Helper()
		path := s.path
		if strings.Contains(path, "%s") {
			path = strings.Replace(path, "%s", other.Username, 1)
		}
		st, out := g.call(t, viewer, "GET", path, nil)
		if st != 200 {
			t.Fatalf("%s as %s: %d %v", s.name, viewer.Username, st, out)
		}
		return holdsValue(out, s.want(made[other.AccountID], other))
	}
	sweep := func(want bool, only func(surface) bool) {
		t.Helper()
		checked := 0
		for _, pair := range [][2]*service.Principal{{ada, bola}, {bola, ada}} {
			for _, s := range surfaces {
				if only != nil && !only(s) {
					continue
				}
				checked++
				if got := listed(pair[0], pair[1], s); got != want {
					t.Errorf("%s lists %s through %q: %v, want %v", pair[0].Username, pair[1].Username, s.name, got, want)
				}
			}
		}
		if checked == 0 {
			t.Fatal("no surface was read")
		}
	}

	// Suggestions leave out whoever the viewer follows, so a viewer with no follows reads them.
	dana := g.person(t, "dana")
	suggests := func() bool {
		t.Helper()
		st, out := g.call(t, dana, "GET", "/designers/suggested", nil)
		if st != 200 {
			t.Fatalf("suggested: %d %v", st, out)
		}
		return holdsValue(out, bola.Username)
	}
	if !suggests() {
		t.Fatal("before the block, suggestions list bola")
	}
	if st, body := g.call(t, dana, "POST", "/blocks/"+bola.Username, nil); st != 204 {
		t.Fatalf("dana's block: %d %v", st, body)
	}
	if suggests() {
		t.Error("after the block, suggestions still list bola")
	}

	sweep(true, nil)
	if st, body := g.call(t, ada, "POST", "/blocks/"+bola.Username, nil); st != 204 {
		t.Fatalf("block: %d %v", st, body)
	}
	sweep(false, nil)
	if st, body := g.call(t, ada, "DELETE", "/blocks/"+bola.Username, nil); st != 204 {
		t.Fatalf("unblock: %d %v", st, body)
	}
	sweep(true, func(s surface) bool { return !s.followBound })
}

// holdsValue reports whether any string in the answer equals want: a username
// or an id, never a stretch of some other text (an id's hex digits can spell a
// short username).
func holdsValue(v any, want string) bool {
	switch x := v.(type) {
	case string:
		return x == want
	case map[string]any:
		for _, e := range x {
			if holdsValue(e, want) {
				return true
			}
		}
	case []any:
		for _, e := range x {
			if holdsValue(e, want) {
				return true
			}
		}
	}
	return false
}
