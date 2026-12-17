package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// A profile and its looks read without a session, for accounts anyone may
// read and no others, with no viewer state; a signed-in reader is unchanged.

func TestProfileIsReadableWithoutSigningIn(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	first := g.post(t, ada, "ankara dress", 3)
	g.postMedia(t, first)
	second := g.post(t, ada, "aso oke cape", 2)
	g.postMedia(t, second)
	g.follow(t, sam, ada)
	for _, path := range []string{"/posts/" + first + "/like", "/posts/" + first + "/save"} {
		if st, b := g.call(t, sam, "POST", path, nil); st != 204 {
			t.Fatalf("%s: %d %v", path, st, b)
		}
	}

	// The signed-in reader sees their own state.
	if st, b := g.call(t, sam, "GET", "/profiles/"+ada.Username, nil); st != 200 || b["viewer_follows"] != true {
		t.Fatalf("signed in profile: %d %v", st, b)
	}
	st, mine := g.call(t, sam, "GET", "/profiles/"+ada.Username+"/posts", nil)
	if items := glueItems(t, mine); st != 200 || len(items) != 2 || items[1]["liked"] != true || items[1]["saved"] != true {
		t.Fatalf("signed in looks: %d %v", st, mine)
	}

	st, b := g.call(t, nil, "GET", "/profiles/"+ada.Username, nil)
	if st != 200 || b["kind"] != "designer" || b["viewer_is_self"] != false {
		t.Fatalf("anonymous profile: %d %v", st, b)
	}
	if _, has := b["viewer_follows"]; has {
		t.Fatalf("follow state leaked: %v", b)
	}
	d := b["designer"].(map[string]any)
	if d["display_name"] != "Ada" || d["followers_count"] != float64(1) || d["posts_count"] != float64(2) {
		t.Fatalf("designer header: %v", d)
	}
	if pa, _ := d["payout_account"].(map[string]any); pa["account_last4"] != nil || pa["bank_name"] != nil || pa["provider_ref"] != nil {
		t.Fatalf("payout details are not public: %v", pa)
	}

	st, c := g.call(t, nil, "GET", "/profiles/"+ada.Username+"/posts", nil)
	items := glueItems(t, c)
	if st != 200 || len(items) != 2 || items[0]["id"] != second || items[1]["id"] != first {
		t.Fatalf("anonymous looks: %d %v", st, c)
	}
	for _, it := range items {
		if it["liked"] != false || it["saved"] != false {
			t.Fatalf("viewer state leaked: %v", it)
		}
		if media, _ := it["media"].([]any); len(media) != 1 || media[0].(map[string]any)["url"] == "" {
			t.Fatalf("media is signed for the reader: %v", it["media"])
		}
	}
	if items[1]["like_count"] != float64(1) || items[1]["save_count"] != float64(1) {
		t.Fatalf("public counts: %v", items[1])
	}
}

func TestProfileOfARegularAccountIsReadableWithoutSigningIn(t *testing.T) {
	g := glueSetup(t)
	sam := g.person(t, "sam")
	st, b := g.call(t, nil, "GET", "/profiles/"+sam.Username, nil)
	if st != 200 || b["kind"] != "user" {
		t.Fatalf("anonymous regular profile: %d %v", st, b)
	}
	if a := b["account"].(map[string]any); a["username"] != sam.Username || a["location"] != nil {
		t.Fatalf("account header: %v", a)
	}
	st, c := g.call(t, nil, "GET", "/profiles/"+sam.Username+"/posts", nil)
	if items := glueItems(t, c); st != 200 || len(items) != 0 {
		t.Fatalf("a regular account has no looks: %d %v", st, c)
	}
}

func TestProfileRefusesWhatIsNotPublic(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	g.post(t, ada, "ankara dress", 2)
	for _, c := range []struct{ name, change string }{
		{"private account", `UPDATE account SET is_private = true WHERE id = $1`},
		{"suspended account", `UPDATE account SET suspended_at = now() WHERE id = $1`},
		{"account being deleted", `UPDATE account SET deletion_state = 'deletion_pending' WHERE id = $1`},
	} {
		for _, who := range []string{ada.Username, sam.Username} {
			target := ada.AccountID
			if who == sam.Username {
				target = sam.AccountID
			}
			g.exec(t, c.change, target)
			for _, path := range []string{"/profiles/" + who, "/profiles/" + who + "/posts"} {
				if st, b := g.call(t, nil, "GET", path, nil); st != 404 || glueErrCode(b) != "not_found" {
					t.Errorf("%s, anonymous %s: %d %v", c.name, path, st, b)
				}
			}
			g.exec(t, `UPDATE account SET is_private = false, suspended_at = NULL, deletion_state = 'active' WHERE id = $1`, target)
		}
	}
	for _, name := range []string{"nobody.here", "not a name"} {
		for _, path := range []string{"/profiles/" + name, "/profiles/" + name + "/posts"} {
			if st, b := g.call(t, nil, "GET", path, nil); st != 404 || glueErrCode(b) != "not_found" {
				t.Errorf("unknown name, anonymous %s: %d %v", path, st, b)
			}
		}
	}
}

func TestProfileLooksLeaveOutWhatIsNotPublic(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	shown := g.post(t, ada, "ankara dress", 5)
	hiddenByStaff := g.post(t, ada, "hidden by moderation", 4)
	reel := g.post(t, ada, "a reel", 3)
	g.exec(t, `UPDATE post SET hidden_at = now() WHERE id = $1`, hiddenByStaff)
	g.reel(t, reel, "ready")
	st, c := g.call(t, nil, "GET", "/profiles/"+ada.Username+"/posts", nil)
	items := glueItems(t, c)
	if st != 200 || len(items) != 1 || items[0]["id"] != shown {
		t.Fatalf("anonymous looks: %d %v", st, c)
	}
}

func TestProfileOfAPrivateAccountIsStillReadableToSignedInReaders(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	g.post(t, ada, "ankara dress", 2)
	g.exec(t, `UPDATE account SET is_private = true WHERE id = $1`, ada.AccountID)
	for _, path := range []string{"/profiles/" + ada.Username, "/profiles/" + ada.Username + "/posts"} {
		if st, b := g.call(t, nil, "GET", path, nil); st != 404 {
			t.Fatalf("anonymous %s: %d %v", path, st, b)
		}
		for _, who := range []string{"ada", "sam"} {
			p := ada
			if who == "sam" {
				p = sam
			}
			if st, b := g.call(t, p, "GET", path, nil); st != 200 {
				t.Fatalf("signed in %s %s: %d %v", who, path, st, b)
			}
		}
	}
}

func TestBlocksStillApplyToASignedInReaderOfAProfile(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	g.post(t, ada, "ankara dress", 2)
	if st, b := g.call(t, sam, "POST", "/blocks/"+ada.Username, nil); st != 204 {
		t.Fatalf("block: %d %v", st, b)
	}
	for _, path := range []string{"/profiles/" + ada.Username, "/profiles/" + ada.Username + "/posts"} {
		if st, b := g.call(t, sam, "GET", path, nil); st != 404 || glueErrCode(b) != "not_found" {
			t.Errorf("the blocker reads %s: %d %v", path, st, b)
		}
		if st, b := g.call(t, ada, "GET", path, nil); st != 200 {
			t.Errorf("the blocked reads their own %s: %d %v", path, st, b)
		}
		if st, b := g.call(t, nil, "GET", path, nil); st != 200 {
			t.Errorf("a reader who is not signed in reads %s: %d %v", path, st, b)
		}
	}
}

// The sitemap index names every address anyone may open and no other: a private account, its looks and a draft
// event stay out, and a reader with no session gets the same answer a signed-in one does.
func TestPublicIndexListsWhatAnyoneMayOpen(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	kemi := g.maker(t, "kemi")
	open := g.post(t, ada, "ankara dress", 3)
	g.postMedia(t, open)
	closed := g.post(t, kemi, "aso oke cape", 2)
	g.postMedia(t, closed)
	g.exec(t, `UPDATE account SET is_private = true WHERE id = $1`, kemi.AccountID)

	st, b := g.call(t, nil, "GET", "/public/index", nil)
	if st != 200 {
		t.Fatalf("anonymous index: %d %v", st, b)
	}
	keys := func(list string) map[string]bool {
		out := map[string]bool{}
		items, _ := b[list].([]any)
		for _, it := range items {
			out[it.(map[string]any)["key"].(string)] = true
		}
		return out
	}
	if profiles := keys("profiles"); !profiles[ada.Username] || profiles[kemi.Username] {
		t.Fatalf("profiles: %v", b["profiles"])
	}
	if posts := keys("posts"); !posts[open] || posts[closed] {
		t.Fatalf("posts: %v", b["posts"])
	}
	if _, ok := b["events"].([]any); !ok {
		t.Fatalf("events must be a list: %v", b)
	}

	// An organiser's event follows its organiser's account, and a minor's pages are never offered to a crawler.
	event := func(host *service.Principal, title string) string {
		var id string
		g.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `INSERT INTO event (organiser_id, created_by, kind, title, starts_at, ends_at, timezone, online, status)
				VALUES ($1, $1, 'launch', $2, now() + interval '1 day', now() + interval '2 days', 'UTC', true, 'published') RETURNING id::text`,
				host.AccountID, title).Scan(&id)
		})
		return id
	}
	sam := g.person(t, "sam")
	openEvent, closedEvent := event(sam, "Open launch"), event(kemi, "Private launch")
	minorEvent := event(g.person(t, "teen"), "Minor launch")
	g.exec(t, `UPDATE account SET age_band = '13_17' WHERE username = 'teen'`)
	_, b = g.call(t, nil, "GET", "/public/index", nil)
	events := keys("events")
	if !events[openEvent] || events[closedEvent] || events[minorEvent] {
		t.Fatalf("events: %v", b["events"])
	}
	g.exec(t, `UPDATE account SET age_band = '13_17' WHERE id = $1`, ada.AccountID)
	_, b = g.call(t, nil, "GET", "/public/index", nil)
	if keys("profiles")[ada.Username] || keys("posts")[open] {
		t.Fatalf("a minor is listed: %v", b)
	}
}
