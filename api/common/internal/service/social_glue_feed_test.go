package service_test

import (
	"context"
	"fmt"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func TestAgeBandRoutesAndTheRulesAroundThem(t *testing.T) {
	g := glueSetup(t)
	p := g.signIn(t, "uid-age", "age@example.com")

	if st, _ := g.call(t, nil, "PUT", "/me/age-band", map[string]any{"band": "18_plus"}); st != 401 {
		t.Fatalf("no session: %d", st)
	}
	if st, me := g.call(t, p, "GET", "/me", nil); st != 200 || me["age_band"] != nil {
		t.Fatalf("a new account has no band and is held to the 13_17 rules: %d %v", st, me["age_band"])
	}
	if !p.Minor() {
		t.Fatal("no band means the 13_17 rules")
	}
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "21_plus"}); st != 422 || glueErrCode(body) != "validation_failed" {
		t.Fatalf("unknown band: %d %v", st, body)
	}
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17"}); st != 422 || glueErrCode(body) != "parent_consent_required" {
		t.Fatalf("13_17 needs consent: %d %v", st, body)
	}
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true}); st != 422 || glueErrCode(body) != "parent_email_required" {
		t.Fatalf("13_17 needs the parent's address: %d %v", st, body)
	}
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "parent-age@example.com"}); st != 200 || body["age_band"] != "13_17" {
		t.Fatalf("13_17 with consent: %d %v", st, body)
	}
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "parent-age@example.com"}); st != 200 || body["age_band"] != "13_17" {
		t.Fatalf("a repeat is fine: %d %v", st, body)
	}
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "18_plus"}); st != 409 || glueErrCode(body) != "age_band_locked" {
		t.Fatalf("13_17 cannot be raised by the account: %d %v", st, body)
	}
	if !g.refresh(t, p).Minor() {
		t.Fatal("a declared minor is held to the minor rules")
	}
	if n := g.count(t, `SELECT count(*) FROM account WHERE id = $1 AND age_checked_at IS NOT NULL`, p.AccountID); n != 1 {
		t.Fatalf("age_checked_at not set: %d", n)
	}

	adult := g.signIn(t, "uid-adult", "adult@example.com")
	if st, body := g.call(t, adult, "PUT", "/me/age-band", map[string]any{"band": "18_plus"}); st != 200 || body["age_band"] != "18_plus" {
		t.Fatalf("adult: %d %v", st, body)
	}
	if g.refresh(t, adult).Minor() {
		t.Fatal("18_plus is not held to the minor rules")
	}
	if st, body := g.call(t, adult, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "parent-adult@example.com"}); st != 200 || body["age_band"] != "13_17" {
		t.Fatalf("the safe direction is always allowed: %d %v", st, body)
	}
}

func TestBlocksListHideAndUnblock(t *testing.T) {
	g := glueSetup(t)
	me := g.person(t, "me")
	ada := g.maker(t, "ada")
	bola := g.maker(t, "bola")
	g.follow(t, me, ada)
	g.post(t, ada, "ada look", 2)
	g.post(t, bola, "bola look", 1)

	if st, body := g.call(t, me, "POST", "/blocks/"+me.Username, nil); st != 422 {
		t.Fatalf("blocking yourself: %d %v", st, body)
	}
	if st, _ := g.call(t, me, "POST", "/blocks/no.such.account", nil); st != 404 {
		t.Fatalf("blocking nobody: %d", st)
	}
	if st, _ := g.call(t, me, "POST", "/blocks/"+ada.Username, nil); st != 204 {
		t.Fatalf("block by username: %d", st)
	}
	if st, _ := g.call(t, me, "POST", "/blocks/"+bola.AccountID, nil); st != 204 {
		t.Fatalf("block by id: %d", st)
	}
	if st, _ := g.call(t, me, "POST", "/blocks/"+bola.AccountID, nil); st != 204 {
		t.Fatalf("blocking twice is a no-op: %d", st)
	}
	if n := g.count(t, `SELECT count(*) FROM follow WHERE follower_id = $1`, me.AccountID); n != 0 {
		t.Fatalf("a block drops the follow: %d", n)
	}

	st, list := g.call(t, me, "GET", "/blocks?limit=1", nil)
	got := glueItems(t, list)
	if st != 200 || len(got) != 1 || list["next_cursor"] == nil {
		t.Fatalf("first page: %d %v", st, list)
	}
	acct := got[0]["account"].(map[string]any)
	if acct["username"] != bola.Username || acct["is_designer"] != true || got[0]["blocked_at"] == nil {
		t.Fatalf("newest block first: %v", got[0])
	}
	st, list = g.call(t, me, "GET", "/blocks?limit=1&cursor="+list["next_cursor"].(string), nil)
	got = glueItems(t, list)
	if st != 200 || len(got) != 1 || got[0]["account"].(map[string]any)["username"] != ada.Username || list["next_cursor"] != nil {
		t.Fatalf("second page: %d %v", st, list)
	}
	if _, other := g.call(t, ada, "GET", "/blocks", nil); len(glueItems(t, other)) != 0 {
		t.Fatalf("a blocked account sees nobody in its own list: %v", other)
	}

	// Blocked either way: neither feed carries the other's looks.
	for _, tab := range []string{"for_you", "following"} {
		if _, feed := g.call(t, me, "GET", "/feed?tab="+tab, nil); len(glueItems(t, feed)) != 0 {
			t.Fatalf("%s shows a blocked designer: %v", tab, feed)
		}
		if _, feed := g.call(t, ada, "GET", "/feed?tab="+tab, nil); tab == "for_you" && len(glueItems(t, feed)) != 1 {
			t.Fatalf("ada sees bola and not the blocker's account: %v", glueIDs(glueItems(t, feed)))
		}
	}

	if st, _ := g.call(t, me, "DELETE", "/blocks/"+ada.Username, nil); st != 204 {
		t.Fatalf("unblock: %d", st)
	}
	if st, _ := g.call(t, me, "DELETE", "/blocks/"+ada.Username, nil); st != 204 {
		t.Fatalf("unblocking twice: %d", st)
	}
	if _, feed := g.call(t, me, "GET", "/feed?tab=for_you", nil); len(glueItems(t, feed)) != 1 {
		t.Fatalf("ada's look is back after the unblock: %v", feed)
	}
}

func TestRepostToggleAndItsVisibilityRules(t *testing.T) {
	g := glueSetup(t)
	me := g.person(t, "me")
	ada := g.maker(t, "ada")
	stranger := g.person(t, "stranger")
	post := g.post(t, ada, "ankara dress", 3)

	if st, _ := g.call(t, nil, "POST", "/posts/"+post+"/repost", nil); st != 401 {
		t.Fatalf("no session: %d", st)
	}
	st, body := g.call(t, me, "POST", "/posts/"+post+"/repost", nil)
	if st != 200 || body["reposted"] != true || body["repost_count"] != float64(1) {
		t.Fatalf("repost: %d %v", st, body)
	}
	if _, body = g.call(t, me, "POST", "/posts/"+post+"/repost", nil); body["repost_count"] != float64(1) {
		t.Fatalf("idempotent: %v", body)
	}
	if _, body = g.call(t, stranger, "POST", "/posts/"+post+"/repost", nil); body["repost_count"] != float64(2) {
		t.Fatalf("a second account counts: %v", body)
	}
	if n := g.count(t, `SELECT repost_count FROM post WHERE id = $1`, post); n != 2 {
		t.Fatalf("stored count: %d", n)
	}
	if _, body = g.call(t, me, "DELETE", "/posts/"+post+"/repost", nil); body["reposted"] != false || body["repost_count"] != float64(1) {
		t.Fatalf("remove: %v", body)
	}
	if _, body = g.call(t, me, "DELETE", "/posts/"+post+"/repost", nil); body["repost_count"] != float64(1) {
		t.Fatalf("removing twice never goes below the real count: %v", body)
	}
	if n := g.count(t, `SELECT count(*) FROM repost WHERE post_id = $1`, post); n != 1 {
		t.Fatalf("rows: %d", n)
	}

	for name, id := range map[string]string{"unknown": "5f3b3c1e-0000-4000-8000-000000000001", "not a uuid": "nope"} {
		if st, b := g.call(t, me, "POST", "/posts/"+id+"/repost", nil); st != 404 || glueErrCode(b) != "not_found" {
			t.Fatalf("%s: %d %v", name, st, b)
		}
	}
	held := g.post(t, ada, "held look", 1)
	g.exec(t, `UPDATE post SET hidden_at = now() WHERE id = $1`, held)
	processing := g.post(t, ada, "processing reel", 1)
	g.reel(t, processing, "processing")
	failed := g.post(t, ada, "failed reel", 1)
	g.reel(t, failed, "failed")
	for name, id := range map[string]string{"held": held, "processing reel": processing, "failed reel": failed} {
		if st, b := g.call(t, me, "POST", "/posts/"+id+"/repost", nil); st != 404 {
			t.Fatalf("%s must be not_found: %d %v", name, st, b)
		}
	}
	ready := g.post(t, ada, "ready reel", 1)
	g.reel(t, ready, "ready")
	if st, b := g.call(t, me, "POST", "/posts/"+ready+"/repost", nil); st != 200 || b["repost_count"] != float64(1) {
		t.Fatalf("a ready Reel can be reposted: %d %v", st, b)
	}

	// Blocked either way is not_found, so a block is never revealed.
	g.call(t, ada, "POST", "/blocks/"+stranger.Username, nil)
	if st, _ := g.call(t, stranger, "POST", "/posts/"+post+"/repost", nil); st != 404 {
		t.Fatalf("the blocked account reposting: %d", st)
	}
	if st, _ := g.call(t, stranger, "DELETE", "/posts/"+post+"/repost", nil); st != 404 {
		t.Fatalf("the blocked account removing: %d", st)
	}
	other := g.person(t, "other")
	g.call(t, other, "POST", "/blocks/"+ada.Username, nil)
	if st, _ := g.call(t, other, "POST", "/posts/"+post+"/repost", nil); st != 404 {
		t.Fatalf("reposting a blocked designer's look: %d", st)
	}
	g.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, ada.AccountID)
	if st, _ := g.call(t, me, "POST", "/posts/"+post+"/repost", nil); st != 404 {
		t.Fatalf("a suspended author's post: %d", st)
	}
}

func TestRepostsTabListsNewestFirstAndHidesWhatTheViewerCannotSee(t *testing.T) {
	g := glueSetup(t)
	viewer := g.person(t, "viewer")
	fan := g.person(t, "fan")
	ada := g.maker(t, "ada")
	bola := g.maker(t, "bola")
	var posts []string
	for i := 0; i < 5; i++ {
		id := g.post(t, ada, fmt.Sprintf("look %d", i), float64(10+i))
		posts = append(posts, id)
		if st, _ := g.call(t, fan, "POST", "/posts/"+id+"/repost", nil); st != 200 {
			t.Fatal(st)
		}
		g.exec(t, `UPDATE repost SET created_at = now() - make_interval(mins => $3) WHERE post_id = $1 AND account_id = $2`, id, fan.AccountID, 50-i*10)
	}
	// Newest repost first: look 4 was reposted last.
	st, page := g.call(t, viewer, "GET", "/profiles/"+fan.Username+"/reposts?limit=2", nil)
	got := glueItems(t, page)
	if st != 200 || len(got) != 2 || got[0]["id"] != posts[4] || got[1]["id"] != posts[3] || page["next_cursor"] == nil {
		t.Fatalf("page 1: %d %v", st, glueIDs(got))
	}
	var all []string
	cursor := ""
	for {
		_, page = g.call(t, viewer, "GET", "/profiles/"+fan.Username+"/reposts?limit=2&cursor="+cursor, nil)
		all = append(all, glueIDs(glueItems(t, page))...)
		if page["next_cursor"] == nil {
			break
		}
		cursor = page["next_cursor"].(string)
	}
	if len(all) != 5 || all[0] != posts[4] || all[4] != posts[0] {
		t.Fatalf("every repost once, newest first: %v", all)
	}
	if got[0]["reposted_by"] != nil {
		t.Fatalf("the tab carries no attribution: %v", got[0])
	}

	// A repost goes when its post is hidden, and a block hides the author.
	g.exec(t, `UPDATE post SET hidden_at = now() WHERE id = $1`, posts[4])
	if _, page = g.call(t, viewer, "GET", "/profiles/"+fan.Username+"/reposts", nil); len(glueItems(t, page)) != 4 {
		t.Fatalf("hidden post still listed: %v", glueIDs(glueItems(t, page)))
	}
	g.call(t, viewer, "POST", "/blocks/"+ada.Username, nil)
	if _, page = g.call(t, viewer, "GET", "/profiles/"+fan.Username+"/reposts", nil); len(glueItems(t, page)) != 0 {
		t.Fatalf("a blocked author's looks must not show: %v", glueIDs(glueItems(t, page)))
	}
	if st, _ := g.call(t, viewer, "GET", "/profiles/nobody.here/reposts", nil); st != 404 {
		t.Fatalf("missing profile: %d", st)
	}
	g.call(t, fan, "POST", "/blocks/"+viewer.Username, nil)
	if st, _ := g.call(t, viewer, "GET", "/profiles/"+fan.Username+"/reposts", nil); st != 404 {
		t.Fatalf("a profile that blocked the viewer: %d", st)
	}
	if st, page := g.call(t, bola, "GET", "/profiles/"+bola.Username+"/reposts", nil); st != 200 || len(glueItems(t, page)) != 0 {
		t.Fatalf("an account with no reposts has an empty list, not null: %d %v", st, page)
	}
	g.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, bola.AccountID)
	if st, _ := g.call(t, ada, "GET", "/profiles/"+bola.Username+"/reposts", nil); st != 404 {
		t.Fatalf("a suspended profile: %d", st)
	}
}

func TestFollowingCarriesRepostsOnceWithAttributionAndForYouNeverDoes(t *testing.T) {
	g := glueSetup(t)
	me := g.person(t, "me")
	ada := g.maker(t, "ada")   // followed, posts
	kola := g.maker(t, "kola") // followed, reposts
	tolu := g.maker(t, "tolu") // followed, reposts
	zed := g.maker(t, "zed")   // not followed, authors the reposted look
	g.follow(t, me, ada)
	g.follow(t, me, kola)
	g.follow(t, me, tolu)

	own := g.post(t, ada, "ada own look", 5)
	reposted := g.post(t, zed, "zed look", 30)
	reel := g.post(t, zed, "zed reel", 40)
	g.reel(t, reel, "ready")
	unreposted := g.post(t, zed, "zed other look", 20)
	_ = unreposted

	for _, step := range []struct {
		who  *service.Principal
		post string
		mins int
	}{{kola, reposted, 60}, {tolu, reposted, 30}, {kola, reel, 90}, {tolu, own, 10}} {
		if st, _ := g.call(t, step.who, "POST", "/posts/"+step.post+"/repost", nil); st != 200 {
			t.Fatal(st)
		}
		g.exec(t, `UPDATE repost SET created_at = now() - make_interval(mins => $3) WHERE post_id = $1 AND account_id = $2`, step.post, step.who.AccountID, step.mins)
	}

	_, feed := g.call(t, me, "GET", "/feed?tab=following", nil)
	got := glueItems(t, feed)
	if gotIDs := glueIDs(got); len(gotIDs) != 3 {
		t.Fatalf("own look, one repost of the look and one of the Reel, each once: %v", gotIDs)
	}
	byID := map[string]map[string]any{}
	for _, it := range got {
		byID[it["id"].(string)] = it
	}
	by := byID[reposted]["reposted_by"].(map[string]any)
	if by["account"].(map[string]any)["username"] != tolu.Username || by["others"] != float64(1) {
		t.Fatalf("the latest followed reposter plus one other: %v", by)
	}
	if byID[reposted]["repost_count"] != float64(2) || byID[reposted]["kind"] != "image" {
		t.Fatalf("counts and kind: %v", byID[reposted])
	}
	rb := byID[reel]["reposted_by"].(map[string]any)
	if rb["account"].(map[string]any)["username"] != kola.Username || rb["others"] != float64(0) || byID[reel]["kind"] != "reel" {
		t.Fatalf("a reposted Reel: %v", byID[reel])
	}
	if pb, _ := byID[reel]["playback"].(map[string]any); pb == nil || pb["state"] != "ready" {
		t.Fatalf("a Reel card carries its playback state: %v", byID[reel])
	}
	// Newest effective time first: the repost 30 minutes ago, the Reel 90 minutes ago, ada's own look 5 hours ago.
	if want := []string{reposted, reel, own}; fmt.Sprint(glueIDs(got)) != fmt.Sprint(want) {
		t.Fatalf("order: %v want %v", glueIDs(got), want)
	}
	if byID[own]["reposted_by"].(map[string]any)["account"].(map[string]any)["username"] != tolu.Username {
		t.Fatalf("a followed designer's look reposted by another followed designer is attributed: %v", byID[own])
	}
	if byID[own]["reposted"] != false {
		t.Fatalf("viewer's own repost state: %v", byID[own])
	}

	// The viewer's own repost state is per viewer.
	g.call(t, me, "POST", "/posts/"+reposted+"/repost", nil)
	_, feed = g.call(t, me, "GET", "/feed?tab=following", nil)
	for _, it := range glueItems(t, feed) {
		if it["id"] == reposted && it["reposted"] != true {
			t.Fatalf("reposted flag: %v", it)
		}
	}

	// For You never attributes a repost, and never lists the viewer's own looks.
	_, fy := g.call(t, me, "GET", "/feed?tab=for_you", nil)
	for _, it := range glueItems(t, fy) {
		if it["reposted_by"] != nil {
			t.Fatalf("For You carries a repost attribution: %v", it)
		}
	}
	if len(glueItems(t, fy)) != 4 {
		t.Fatalf("For You is every visible look of someone else: %v", glueIDs(glueItems(t, fy)))
	}

	// A blocked reposter takes their repost out of Following.
	g.call(t, me, "POST", "/blocks/"+tolu.Username, nil)
	g.call(t, me, "POST", "/blocks/"+kola.Username, nil)
	_, feed = g.call(t, me, "GET", "/feed?tab=following", nil)
	if len(glueItems(t, feed)) != 1 || glueItems(t, feed)[0]["id"] != own {
		t.Fatalf("only ada's own look is left: %v", glueIDs(glueItems(t, feed)))
	}
}

func TestFeedTabsPagingAndTheReadyRule(t *testing.T) {
	g := glueSetup(t)
	me := g.person(t, "me")
	ada := g.maker(t, "ada")
	g.follow(t, me, ada)
	var posts []string
	for i := 0; i < 7; i++ {
		posts = append(posts, g.post(t, ada, fmt.Sprintf("look %d", i), float64(i+1)))
	}
	proc := g.post(t, ada, "processing", 0.5)
	g.reel(t, proc, "processing")
	mine := g.post(t, g.maker(t, "zed"), "zed look", 100)
	_ = mine

	if st, b := g.call(t, me, "GET", "/feed?tab=popular", nil); st != 422 || glueErrCode(b) != "validation_failed" {
		t.Fatalf("unknown tab: %d %v", st, b)
	}
	// The default tab is For You: it includes the unfollowed designer; Following does not.
	_, fy := g.call(t, me, "GET", "/feed", nil)
	_, fo := g.call(t, me, "GET", "/feed?tab=following", nil)
	if len(glueItems(t, fy)) != 8 || len(glueItems(t, fo)) != 7 {
		t.Fatalf("for_you %d, following %d", len(glueItems(t, fy)), len(glueItems(t, fo)))
	}
	for _, it := range append(glueItems(t, fy), glueItems(t, fo)...) {
		if it["id"] == proc {
			t.Fatal("a Reel that is not ready is in a feed")
		}
	}
	if glueItems(t, fo)[0]["id"] != posts[0] {
		t.Fatalf("Following is newest first: %v", glueIDs(glueItems(t, fo)))
	}

	// Cursor: the rank is frozen, so a post added mid-scroll never shifts a page.
	_, p1 := g.call(t, me, "GET", "/feed?tab=following&limit=3", nil)
	g.post(t, ada, "brand new", 0)
	_, p2 := g.call(t, me, "GET", "/feed?tab=following&limit=3&cursor="+p1["next_cursor"].(string), nil)
	_, p3 := g.call(t, me, "GET", "/feed?tab=following&limit=3&cursor="+p2["next_cursor"].(string), nil)
	got := append(append(glueIDs(glueItems(t, p1)), glueIDs(glueItems(t, p2))...), glueIDs(glueItems(t, p3))...)
	if len(got) != 7 || p3["next_cursor"] != nil {
		t.Fatalf("pages: %v", got)
	}
	seen := map[string]bool{}
	for _, id := range got {
		if seen[id] {
			t.Fatalf("duplicate across pages: %v", got)
		}
		seen[id] = true
	}
	// A cursor made on one tab starts over on the other.
	_, other := g.call(t, me, "GET", "/feed?tab=for_you&limit=3&cursor="+p1["next_cursor"].(string), nil)
	if len(glueItems(t, other)) != 3 {
		t.Fatalf("a foreign cursor starts a fresh scroll: %v", glueIDs(glueItems(t, other)))
	}
	if st, b := g.call(t, nil, "GET", "/feed", nil); st != 401 {
		t.Fatalf("no session: %d %v", st, b)
	}
}

// slotter hands out sponsored cards and records what it was asked.
type slotter struct {
	items  []model.FeedItem
	err    error
	asked  int
	viewer string
}

func (s *slotter) Slot(_ context.Context, viewer *service.Principal, placement string, organic int) ([]model.FeedItem, error) {
	s.asked++
	s.viewer = viewer.AccountID
	if placement != "feed" {
		return nil, fmt.Errorf("placement %q", placement)
	}
	return s.items, s.err
}

func sponsoredItem(id string) model.FeedItem {
	return model.FeedItem{Post: model.Post{ID: id}, Kind: "image", Sponsored: &model.Sponsored{ServeID: "serve-" + id, Label: "Sponsored", ExpiresAt: time.Now().Add(time.Minute)}}
}

func TestSponsoredCardsAreInterleavedAfterTheThirdAndEveryFifthAndNeverForMinors(t *testing.T) {
	g := glueSetup(t)
	me := g.person(t, "me")
	ada := g.maker(t, "ada")
	g.follow(t, me, ada)
	for i := 0; i < 12; i++ {
		g.post(t, ada, fmt.Sprintf("look %d", i), float64(i+1))
	}
	sl := &slotter{items: []model.FeedItem{sponsoredItem("ad1"), sponsoredItem("ad2"), sponsoredItem("ad3")}}
	g.s.Slotter = sl

	_, p1 := g.call(t, me, "GET", "/feed?tab=following&limit=10", nil)
	got := glueItems(t, p1)
	pos := map[string]int{}
	for i, it := range got {
		if it["sponsored"] != nil {
			pos[it["id"].(string)] = i
		}
	}
	// Organic cards 0..9: ad1 after the 3rd (index 3), ad2 after the 8th (index 9 once ad1 is in).
	if len(got) != 12 || pos["ad1"] != 3 || pos["ad2"] != 9 || len(pos) != 2 {
		t.Fatalf("positions %v in %v", pos, glueIDs(got))
	}
	if s := got[3]["sponsored"].(map[string]any); s["label"] != "Sponsored" || s["serve_id"] != "serve-ad1" {
		t.Fatalf("sponsored object: %v", s)
	}
	if got[0]["sponsored"] != nil || got[1]["sponsored"] != nil || got[2]["sponsored"] != nil {
		t.Fatal("never in the first 3 cards")
	}
	// Page two continues the pattern: organic 10 and 11 hold no slot (the next is after card 13).
	_, p2 := g.call(t, me, "GET", "/feed?tab=following&limit=10&cursor="+p1["next_cursor"].(string), nil)
	if got2 := glueItems(t, p2); len(got2) != 2 || got2[0]["sponsored"] != nil || got2[1]["sponsored"] != nil {
		t.Fatalf("page 2: %v", glueIDs(got2))
	}

	// The ads domain failing closed is no sponsored cards, and the feed still serves.
	sl.err = fmt.Errorf("redis away")
	if _, fe := g.call(t, me, "GET", "/feed?tab=following&limit=10", nil); len(glueItems(t, fe)) != 10 {
		t.Fatalf("an unavailable slotter must not break the feed: %d", len(glueItems(t, fe)))
	}
	sl.err = nil

	// A minor or unknown-age viewer never reaches the slotter at all.
	minor := g.signIn(t, "uid-minor", "minor@example.com")
	g.call(t, minor, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "parent-minor@example.com"})
	g.exec(t, `UPDATE account SET parent_consent_state = 'approved' WHERE id = $1`, minor.AccountID)
	g.follow(t, minor, ada)
	before := sl.asked
	_, mf := g.call(t, minor, "GET", "/feed?tab=following&limit=10", nil)
	unknown := g.signIn(t, "uid-unknown", "unknown@example.com")
	g.follow(t, unknown, ada)
	_, uf := g.call(t, unknown, "GET", "/feed?tab=following&limit=10", nil)
	for _, f := range []map[string]any{mf, uf} {
		if len(glueItems(t, f)) != 10 {
			t.Fatalf("organic only: %v", glueIDs(glueItems(t, f)))
		}
		for _, it := range glueItems(t, f) {
			if it["sponsored"] != nil {
				t.Fatalf("a sponsored card reached a minor: %v", it)
			}
		}
	}
	if sl.asked != before {
		t.Fatalf("the slotter was asked for a minor or unknown-age viewer %d times", sl.asked-before)
	}
}

func TestSponsoredSlotsPerPage(t *testing.T) {
	for _, c := range []struct {
		offset, n int
		want      []int
	}{
		{0, 3, []int{3}}, {0, 2, nil}, {0, 10, []int{3, 8}}, {3, 5, []int{5}}, {10, 10, []int{3, 8}}, {4, 4, []int{4}}, {8, 5, []int{5}},
	} {
		got := service.SponsoredSlots(c.offset, c.n)
		if fmt.Sprint(got) != fmt.Sprint(c.want) {
			t.Errorf("offset %d n %d: got %v want %v", c.offset, c.n, got, c.want)
		}
	}
}
