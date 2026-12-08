package service_test

import (
	"sort"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// D72 discovery: an account that answered 18 or older, or has not answered,
// does not come across a 13 to 17 account, or one with no band, through
// search, Explore, For You, Reels, reposts, tags, a story's look card or
// someone else's follow lists, unless it follows them or shares an order with
// them. A viewer who answered 13 to 17, and the owner of a list, see what they
// saw before.
func TestAnAdultDoesNotDiscoverATeenItHasNoTieTo(t *testing.T) {
	g := glueSetup(t)
	adult := g.person(t, "adult")
	ada := g.maker(t, "ada")
	bola := g.person(t, "bola")
	kemi, look := g.approvedTeen(t, "kemi")
	tobi, _ := g.approvedTeen(t, "tobi")
	unanswered := g.signIn(t, "uid-fresh", "fresh@example.com")
	reel := g.post(t, kemi, "kemi reel", 2)
	g.reel(t, reel, "ready")
	g.follow(t, kemi, ada)
	g.follow(t, bola, kemi)
	g.follow(t, adult, ada)
	g.follow(t, tobi, ada)
	g.follow(t, unanswered, ada)
	for _, post := range []string{look, reel} {
		g.exec(t, `INSERT INTO repost (post_id, account_id) VALUES ($1, $2)`, post, ada.AccountID)
	}
	g.exec(t, `INSERT INTO post_tag (post_id, account_id) VALUES ($1, $2)`, look, ada.AccountID)
	// Ada, an adult, tags the teen's look on a story open to everyone.
	story, _ := g.story(t, ada, "everyone", 10)
	g.exec(t, `UPDATE story_item SET look_post_id = $1 WHERE id = $2`, look, story)

	has := func(who *service.Principal, path, want string) bool {
		t.Helper()
		st, out := g.call(t, who, "GET", path, nil)
		if st != 200 {
			t.Fatalf("%s: %d %v", path, st, out)
		}
		for _, it := range glueItems(t, out) {
			if it["id"] == want || it["username"] == want {
				return true
			}
		}
		return false
	}
	surfaces := map[string]func(who *service.Principal) bool{
		"designer search":     func(w *service.Principal) bool { return has(w, "/designers?q=kemi", kemi.Username) },
		"explore":             func(w *service.Principal) bool { return has(w, "/explore", look) },
		"explore search":      func(w *service.Principal) bool { return has(w, "/explore?q=kemi", look) },
		"for you":             func(w *service.Principal) bool { return has(w, "/feed?tab=for_you", look) },
		"following reposts":   func(w *service.Principal) bool { return has(w, "/feed?tab=following", look) },
		"reels":               func(w *service.Principal) bool { return has(w, "/reels", reel) },
		"reels following":     func(w *service.Principal) bool { return has(w, "/reels/following", reel) },
		"followers of ada":    func(w *service.Principal) bool { return has(w, "/profiles/"+ada.Username+"/followers", kemi.Username) },
		"following of bola":   func(w *service.Principal) bool { return has(w, "/profiles/"+bola.Username+"/following", kemi.Username) },
		"reposts of ada":      func(w *service.Principal) bool { return has(w, "/profiles/"+ada.Username+"/reposts", look) },
		"ada is tagged in":    func(w *service.Principal) bool { return has(w, "/profiles/"+ada.Username+"/tagged", look) },
		"suggested designers": func(w *service.Principal) bool { return has(w, "/designers/suggested", kemi.Username) },
		"story look": func(w *service.Principal) bool {
			t.Helper()
			st, out := g.call(t, w, "GET", "/profiles/"+ada.Username+"/stories", nil)
			if st != 200 || !strings.Contains(stringOf(out), story) {
				t.Fatalf("ada's story: %d %v", st, out)
			}
			return strings.Contains(stringOf(out), look)
		},
	}
	names := make([]string, 0, len(surfaces))
	for name := range surfaces {
		names = append(names, name)
	}
	sort.Strings(names)
	seen := func(who *service.Principal) (found, hidden []string) {
		t.Helper()
		for _, name := range names {
			if surfaces[name](who) {
				found = append(found, name)
			} else {
				hidden = append(hidden, name)
			}
		}
		return found, hidden
	}
	// Suggested designers leave out every 13 to 17 account for everyone (D72).
	everyoneElse := func(found []string) []string {
		var out []string
		for _, f := range found {
			if f != "suggested designers" {
				out = append(out, f)
			}
		}
		return out
	}

	if found, _ := seen(adult); len(found) != 0 {
		t.Fatalf("an adult with no tie to the teen finds them through: %s", strings.Join(found, ", "))
	}
	if found, _ := seen(unanswered); len(found) != 0 {
		t.Fatalf("an account that has not answered finds the teen through: %s", strings.Join(found, ", "))
	}
	if _, hidden := seen(tobi); len(everyoneElse(hidden)) != 0 || len(hidden) != 1 {
		t.Fatalf("another 13 to 17 account loses: %s", strings.Join(hidden, ", "))
	}
	// The owner of a list keeps it whole.
	for _, path := range []string{"/profiles/" + ada.Username + "/followers", "/profiles/" + ada.Username + "/reposts", "/profiles/" + ada.Username + "/tagged"} {
		want := look
		if strings.HasSuffix(path, "/followers") {
			want = kemi.Username
		}
		if !has(ada, path, want) {
			t.Fatalf("ada's own %s leaves out the teen", path)
		}
	}
	if !has(bola, "/profiles/"+bola.Username+"/following", kemi.Username) {
		t.Fatal("bola's own following list leaves out the teen it follows")
	}

	// An adult who follows the teen finds them again everywhere but suggestions.
	g.follow(t, adult, kemi)
	if _, hidden := seen(adult); len(hidden) != 1 || hidden[0] != "suggested designers" {
		t.Fatalf("an adult who follows the teen still misses: %s", strings.Join(hidden, ", "))
	}
	g.exec(t, `DELETE FROM follow WHERE follower_id = $1 AND designer_id = $2`, adult.AccountID, *kemi.DesignerID)
	if found, _ := seen(adult); len(found) != 0 {
		t.Fatalf("unfollowed, the adult still finds the teen through: %s", strings.Join(found, ", "))
	}

	// So does one who shares an order with them.
	g.exec(t, `INSERT INTO request (post_caption, customer_account_id, designer_id, designer_account_id, delivery, snapshot, currency)
		VALUES ('A gown', $1, $2, $3, '{}', '{}', 'NGN')`, adult.AccountID, *kemi.DesignerID, kemi.AccountID)
	for _, name := range []string{"designer search", "explore", "followers of ada", "reels", "story look"} {
		if !surfaces[name](adult) {
			t.Fatalf("an adult with an order from the teen misses them in %s", name)
		}
	}
}

// Event lists and a fashion week's page leave out an event a teen hosts for an
// adult with no tie and for a signed-out visitor; the event itself, opened by
// its link, still shows and can be reported.
func TestAnAdultDoesNotDiscoverATeensEvent(t *testing.T) {
	g := glueSetup(t)
	adult := g.person(t, "adult")
	tobi, _ := g.approvedTeen(t, "tobi")
	kemi, _ := g.approvedTeen(t, "kemi")
	event := g.event(t, kemi, "published")
	g.exec(t, `INSERT INTO fashion_week (slug, name, city, country, starts_on, ends_on, source_url)
		VALUES ('teen-fw', 'Teen Week', 'Town', 'NG', current_date, current_date + 5, 'https://example.com')`)
	g.exec(t, `UPDATE event SET fashion_week_id = (SELECT id FROM fashion_week WHERE slug = 'teen-fw') WHERE id = $1`, event)

	listed := func(who *service.Principal) (list, week bool) {
		t.Helper()
		if who != nil {
			st, out := g.call(t, who, "GET", "/events", nil)
			if st != 200 {
				t.Fatalf("events: %d %v", st, out)
			}
			list = strings.Contains(stringOf(out), event)
		}
		st, out := g.call(t, who, "GET", "/fashion-weeks/teen-fw", nil)
		if st != 200 {
			t.Fatalf("fashion week: %d %v", st, out)
		}
		return list, strings.Contains(stringOf(out), event)
	}
	if l, w := listed(adult); l || w {
		t.Fatalf("an adult with no tie finds the teen's event: list %v, week %v", l, w)
	}
	if _, w := listed(nil); w {
		t.Fatal("a signed-out visitor finds the teen's event on the fashion week page")
	}
	if l, w := listed(g.signIn(t, "uid-fresh", "fresh@example.com")); l || w {
		t.Fatalf("an account that has not answered finds the teen's event: list %v, week %v", l, w)
	}
	if l, w := listed(tobi); !l || !w {
		t.Fatalf("another 13 to 17 account loses the event: list %v, week %v", l, w)
	}
	if st, out := g.call(t, adult, "GET", "/events/"+event, nil); st != 200 {
		t.Fatalf("the event's own link: %d %v", st, out)
	}
	if st, out := g.call(t, adult, "POST", "/reports", map[string]any{"subject_kind": "event", "subject_id": event, "reason": "spam"}); st != 201 {
		t.Fatalf("reporting the event from its link: %d %v", st, out)
	}
	g.follow(t, adult, kemi)
	if l, w := listed(adult); !l || !w {
		t.Fatalf("an adult who follows the host misses the event: list %v, week %v", l, w)
	}
}

// An account with no band is held to the 13 to 17 rules both ways: an adult,
// or another account that has not answered, does not find it, and only an
// account that answered 13 to 17 does.
func TestAnAdultDoesNotDiscoverAnUnbandedDesigner(t *testing.T) {
	g := glueSetup(t)
	adult := g.person(t, "adult")
	tobi, _ := g.approvedTeen(t, "tobi")
	none := g.maker(t, "noned")
	look := g.post(t, none, "noned look", 1)
	g.exec(t, `UPDATE account SET age_band = NULL WHERE id = $1`, none.AccountID)
	unanswered := g.signIn(t, "uid-fresh", "fresh@example.com")

	find := func(who *service.Principal) (search, explore bool) {
		t.Helper()
		_, out := g.call(t, who, "GET", "/designers?q=noned", nil)
		search = strings.Contains(stringOf(out), none.Username)
		_, out = g.call(t, who, "GET", "/explore", nil)
		explore = strings.Contains(stringOf(out), look)
		return search, explore
	}
	if s, e := find(adult); s || e {
		t.Fatalf("an adult finds an unbanded designer: search %v, explore %v", s, e)
	}
	if s, e := find(unanswered); s || e {
		t.Fatalf("an account that has not answered finds an unbanded designer: search %v, explore %v", s, e)
	}
	if s, e := find(tobi); !s || !e {
		t.Fatalf("a 13 to 17 account loses an unbanded designer: search %v, explore %v", s, e)
	}
}
