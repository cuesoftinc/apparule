package service_test

import (
	"context"
	"testing"

	"github.com/alicebob/miniredis/v2"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The security review's findings on comments, shares, profiles and stories,
// each through the real router and the session middleware.

func (g *glue) comment(t *testing.T, who *service.Principal, post, body string, parent any) string {
	t.Helper()
	req := map[string]any{"body": body}
	if parent != nil {
		req["parent_id"] = parent
	}
	st, out := g.call(t, who, "POST", "/posts/"+post+"/comments", req)
	if st != 201 {
		t.Fatalf("comment: %d %v", st, out)
	}
	return out["id"].(string)
}

func (g *glue) blockPair(t *testing.T, a, b *service.Principal) {
	t.Helper()
	if err := g.s.SetBlock(context.Background(), a, b.Username, true); err != nil {
		t.Fatal(err)
	}
}

// Finding 21: a reply to a hidden, suspended or blocked author's comment is not found.
func TestSecurityReplyParentMustBeVisible(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	sam := g.person(t, "sam")
	rita := g.person(t, "rita")
	top := g.comment(t, sam, post, "does it come in my size?", nil)

	reply := func(who *service.Principal) int {
		st, _ := g.call(t, who, "POST", "/posts/"+post+"/comments", map[string]any{"body": "same here", "parent_id": top})
		return st
	}
	if st := reply(rita); st != 201 {
		t.Fatalf("a visible parent takes a reply: %d", st)
	}
	g.exec(t, `UPDATE comment SET hidden_by_moderation = true WHERE id = $1`, top)
	if st := reply(rita); st != 404 {
		t.Fatalf("a hidden parent: %d, want 404", st)
	}
	g.exec(t, `UPDATE comment SET hidden_by_moderation = false WHERE id = $1`, top)
	g.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, sam.AccountID)
	if st := reply(rita); st != 404 {
		t.Fatalf("a suspended author's parent: %d, want 404", st)
	}
	g.exec(t, `UPDATE account SET suspended_at = NULL WHERE id = $1`, sam.AccountID)
	g.blockPair(t, rita, sam)
	if st := reply(rita); st != 404 {
		t.Fatalf("a parent by an account the replier blocked: %d, want 404", st)
	}
	g.exec(t, `DELETE FROM block`)
	g.blockPair(t, sam, rita)
	if st := reply(rita); st != 404 {
		t.Fatalf("a parent by an account that blocked the replier: %d, want 404", st)
	}
}

// Finding 18: liking a comment follows the same visibility as reading it.
func TestSecurityCommentLikeFollowsCommentVisibility(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	sam := g.person(t, "sam")
	rita := g.person(t, "rita")
	top := g.comment(t, sam, post, "does it come in my size?", nil)
	like := func() int {
		st, _ := g.call(t, rita, "POST", "/comments/"+top+"/like", nil)
		return st
	}
	g.blockPair(t, sam, rita)
	if st := like(); st != 404 {
		t.Fatalf("a like on the comment of an account that blocked the liker: %d, want 404", st)
	}
	g.exec(t, `DELETE FROM block`)
	g.blockPair(t, rita, sam)
	if st := like(); st != 404 {
		t.Fatalf("a like on the comment of an account the liker blocked: %d, want 404", st)
	}
	g.exec(t, `DELETE FROM block`)
	g.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, sam.AccountID)
	if st := like(); st != 404 {
		t.Fatalf("a like on a suspended author's comment: %d, want 404", st)
	}
	if n := g.count(t, `SELECT count(*) FROM comment_like`); n != 0 {
		t.Fatalf("refused likes left %d rows", n)
	}
	if n := g.count(t, `SELECT like_count FROM comment WHERE id = $1`, top); n != 0 {
		t.Fatalf("refused likes moved like_count to %d", n)
	}
	g.exec(t, `UPDATE account SET suspended_at = NULL WHERE id = $1`, sam.AccountID)
	if st := like(); st != 200 {
		t.Fatalf("a visible comment takes the like: %d", st)
	}
}

// Finding 20: comment likes spend the same per-minute social allowance as post likes.
func TestSecurityCommentLikeIsRateLimited(t *testing.T) {
	g := glueSetup(t)
	mr := miniredis.RunT(t)
	g.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	sam := g.person(t, "sam")
	rita := g.person(t, "rita")
	top := g.comment(t, sam, post, "does it come in my size?", nil)
	limit := g.s.Config.Limits.SocialPerMin
	limited := 0
	for i := 0; i < limit+10; i++ {
		method := "POST"
		if i%2 == 1 {
			method = "DELETE"
		}
		if st, _ := g.call(t, rita, method, "/comments/"+top+"/like", nil); st == 429 {
			limited++
		}
	}
	if limited == 0 {
		t.Fatalf("%d comment-like toggles in a minute were never limited", limit+10)
	}
}

// Finding 10: the suggested designers filter fails closed on a missing age band.
func TestSecuritySuggestedDesignersExcludeUnbanded(t *testing.T) {
	g := glueSetup(t)
	viewer := g.person(t, "viewer")
	adult := g.maker(t, "adultd")
	minor := g.maker(t, "minord")
	none := g.maker(t, "noned")
	g.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, minor.AccountID)
	g.exec(t, `UPDATE account SET age_band = NULL WHERE id = $1`, none.AccountID)
	st, out := g.call(t, viewer, "GET", "/designers/suggested", nil)
	if st != 200 {
		t.Fatalf("suggested: %d %v", st, out)
	}
	got := map[string]bool{}
	for _, it := range glueItems(t, out) {
		got[it["username"].(string)] = true
	}
	if !got[adult.Username] || got[minor.Username] || got[none.Username] {
		t.Fatalf("suggested designers %v: want only the 18 and over designer", got)
	}
}

// A designer who asked to be deleted leaves the designer lists at once, as her profile does.
func TestDesignerListsHideDeletionPending(t *testing.T) {
	g := glueSetup(t)
	viewer := g.person(t, "viewer")
	staying := g.maker(t, "stayingd")
	leaving := g.maker(t, "leavingd")
	g.exec(t, `UPDATE account SET deletion_state = 'deletion_pending', deletion_requested_at = now() WHERE id = $1`, leaving.AccountID)
	for _, path := range []string{"/designers/suggested", "/designers?q=ingd"} {
		st, out := g.call(t, viewer, "GET", path, nil)
		if st != 200 {
			t.Fatalf("%s: %d %v", path, st, out)
		}
		got := map[string]bool{}
		for _, it := range glueItems(t, out) {
			got[it["username"].(string)] = true
		}
		if !got[staying.Username] || got[leaving.Username] {
			t.Fatalf("%s %v: want the staying designer only", path, got)
		}
	}
}

// Finding 17: a public profile shows a city for an adult designer, nothing for
// anyone else, and the full location only to its owner.
func TestSecurityProfileLocation(t *testing.T) {
	g := glueSetup(t)
	viewer := g.person(t, "viewer")
	at := func(p *service.Principal, location string) {
		g.exec(t, `UPDATE account SET profile_location = $2::jsonb WHERE id = $1`, p.AccountID, location)
	}
	const abuja = `{"city":"Abuja","state":"FCT","country":"NG"}`
	plain := g.person(t, "plain")
	at(plain, abuja)
	adult := g.maker(t, "adultd")
	at(adult, abuja)
	minor := g.maker(t, "minord")
	at(minor, abuja)
	g.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, minor.AccountID)
	none := g.maker(t, "noned")
	at(none, abuja)
	g.exec(t, `UPDATE account SET age_band = NULL WHERE id = $1`, none.AccountID)

	loc := func(who *service.Principal, of *service.Principal) map[string]any {
		st, out := g.call(t, who, "GET", "/profiles/"+of.Username, nil)
		if st != 200 {
			t.Fatalf("profile: %d %v", st, out)
		}
		for _, k := range []string{"account", "designer"} {
			if m, ok := out[k].(map[string]any); ok {
				l, _ := m["location"].(map[string]any)
				return l
			}
		}
		t.Fatalf("no profile body: %v", out)
		return nil
	}
	if l := loc(viewer, plain); l != nil {
		t.Fatalf("a regular account's location reached a stranger: %v", l)
	}
	if l := loc(viewer, minor); l != nil {
		t.Fatalf("a 13 to 17 designer's location reached a stranger: %v", l)
	}
	if l := loc(viewer, none); l != nil {
		t.Fatalf("an unbanded designer's location reached a stranger: %v", l)
	}
	l := loc(viewer, adult)
	if l["city"] != "Abuja" || l["state"] != "" || l["country"] != "" {
		t.Fatalf("an adult designer shows the city only: %v", l)
	}
	if l := loc(plain, plain); l["city"] != "Abuja" || l["state"] != "FCT" || l["country"] != "NG" {
		t.Fatalf("the owner reads the full location: %v", l)
	}
	if l := loc(adult, adult); l["state"] != "FCT" || l["country"] != "NG" {
		t.Fatalf("a designer reads their own full location: %v", l)
	}
}

// Finding 6: a story view is recorded only for a story the viewer could open on
// the author's profile (blocks, audience, minors), and every other id is ignored.
func TestSecurityStoryViewsOnlyVisibleStories(t *testing.T) {
	e := srSetup(t)
	author := e.designer(t, "author")
	e.adult(t, author)
	stranger := e.user(t, "stranger")
	e.adult(t, stranger)
	follower := e.user(t, "follower")
	e.adult(t, follower)
	e.follow(t, follower, author)
	blocked := e.user(t, "blocked")
	e.adult(t, blocked)
	e.follow(t, blocked, author)
	e.block(t, author, blocked)

	followersOnly := e.story(t, author, "followers", 0)
	public := e.story(t, author, "everyone", 0)
	seen := func(storyID string) int {
		return e.scalar(t, `SELECT count(*) FROM story_view WHERE story_id = $1`, storyID)
	}
	post := func(who *service.Principal, ids ...string) {
		if r := e.call(t, who, "POST", "/api/v1/stories/views", map[string]any{"ids": ids}); r.Status != 204 && r.Status != 200 {
			t.Fatalf("views: %d %s", r.Status, r.Raw)
		}
	}
	post(stranger, followersOnly, public)
	if seen(followersOnly) != 0 {
		t.Fatalf("a stranger's view of a followers-only story was recorded")
	}
	if seen(public) != 1 {
		t.Fatalf("a stranger's view of a public story was not recorded")
	}
	post(blocked, followersOnly, public)
	if n := e.scalar(t, `SELECT count(*) FROM story_view WHERE viewer_id = $1`, blocked.AccountID); n != 0 {
		t.Fatalf("a blocked account recorded %d views", n)
	}
	post(follower, followersOnly)
	if seen(followersOnly) != 1 {
		t.Fatalf("a follower's view was not recorded")
	}
	// A story whose author is a minor, or has no band, is for followers only (D72).
	e.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, author.AccountID)
	late := stranger
	if r := e.call(t, late, "GET", "/api/v1/profiles/"+author.Username+"/stories", nil); r.Status != 404 {
		t.Fatalf("a minor author's public story reached a stranger's profile read: %d", r.Status)
	}
	before := seen(public)
	e.exec(t, `DELETE FROM story_view WHERE viewer_id = $1`, stranger.AccountID)
	post(stranger, public)
	if n := e.scalar(t, `SELECT count(*) FROM story_view WHERE viewer_id = $1`, stranger.AccountID); n != 0 {
		t.Fatalf("a stranger's view of a minor author's story was recorded (before %d)", before)
	}
	e.exec(t, `UPDATE account SET age_band = NULL WHERE id = $1`, author.AccountID)
	post(stranger, public)
	if n := e.scalar(t, `SELECT count(*) FROM story_view WHERE viewer_id = $1`, stranger.AccountID); n != 0 {
		t.Fatalf("a stranger's view of an unbanded author's story was recorded")
	}
}

func TestDeleteCommentByAuthorOrPostOwnerOnly(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	sam := g.person(t, "sam")
	rita := g.person(t, "rita")
	top := g.comment(t, sam, post, "does it come in my size?", nil)
	g.comment(t, rita, post, "same question", top)
	if st, _ := g.call(t, rita, "DELETE", "/comments/"+top, nil); st != 403 {
		t.Fatalf("a stranger deleting a comment: %d, want 403", st)
	}
	if st, _ := g.call(t, sam, "DELETE", "/comments/"+top, nil); st != 204 {
		t.Fatalf("the author deleting a comment: %d, want 204", st)
	}
	if n := g.count(t, `SELECT count(*) FROM comment`); n != 0 {
		t.Fatalf("the comment and its reply left %d rows", n)
	}
	if n := g.count(t, `SELECT comment_count FROM post WHERE id = $1`, post); n != 0 {
		t.Fatalf("comment_count is %d after deleting both, want 0", n)
	}
	own := g.comment(t, rita, post, "lovely", nil)
	if st, _ := g.call(t, ada, "DELETE", "/comments/"+own, nil); st != 204 {
		t.Fatalf("the post owner deleting a comment: %d, want 204", st)
	}
	if st, _ := g.call(t, ada, "DELETE", "/comments/"+own, nil); st != 404 {
		t.Fatalf("a deleted comment: %d, want 404", st)
	}
}

func TestUpdatePostIsTheAuthorsAlone(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	sam := g.person(t, "sam")
	if st, _ := g.call(t, sam, "PATCH", "/posts/"+post, map[string]any{"caption": "mine now"}); st != 403 && st != 404 {
		t.Fatalf("a stranger editing a post: %d, want 403 or 404", st)
	}
	st, out := g.call(t, ada, "PATCH", "/posts/"+post, map[string]any{
		"caption": " Kente gown ", "turnaround_days": 21, "price": map[string]any{"amount_minor": 450000, "currency": "NGN"},
	})
	if st != 200 || out["caption"] != "Kente gown" || out["turnaround_days"] != float64(21) || out["base_price_cents"] != float64(450000) {
		t.Fatalf("author edit: %d %v", st, out)
	}
	if st, _ := g.call(t, ada, "PATCH", "/posts/"+post, map[string]any{"caption": ""}); st != 422 {
		t.Fatalf("an empty caption: %d, want 422", st)
	}
	st, out = g.call(t, ada, "PATCH", "/posts/"+post, map[string]any{"clear_price": true})
	if st != 200 || out["base_price_cents"] != nil || out["caption"] != "Kente gown" {
		t.Fatalf("clearing the price: %d %v", st, out)
	}
}
