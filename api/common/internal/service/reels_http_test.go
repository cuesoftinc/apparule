package service_test

import (
	"context"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func TestReelLifecycleOverHTTP(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	kiki := e.user(t, "kiki")
	e.follow(t, kiki, ada)

	// A ticket for a Reel, the gate's event, then the post: 202 and processing.
	mediaID := e.upload(t, ada, "reel", 18_000)
	r := e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"kind": "reel", "caption": "Aso oke runway", "style_tags": []string{"Aso Oke"},
		"price": map[string]any{"amount_minor": 85_00, "currency": "NGN"}, "media": []any{map[string]any{"media_id": mediaID, "alt_text": "Runway"}}})
	if r.Status != http.StatusAccepted {
		t.Fatalf("post: %d %s", r.Status, r.Raw)
	}
	reel := r.json(t)
	id := reel["id"].(string)
	pb := reel["playback"].(map[string]any)
	price := reel["price"].(map[string]any)
	if reel["kind"] != "reel" || reel["duration_ms"].(float64) != 18000 || pb["state"] != "processing" || pb["manifest_url"] != nil ||
		price["amount_minor"].(float64) != 8500 || price["currency"] != "NGN" || reel["designer"].(map[string]any)["username"] != ada.Username {
		t.Fatalf("reel: %v", reel)
	}
	if !strings.HasPrefix(pb["poster_url"].(string), "https://signed.test/apparule/test/media/video/"+id+"/") {
		t.Fatalf("the author sees the poster while it processes: %v", pb)
	}
	// One transcode request, valid against the contract, keyed by the job.
	out := e.outbox(t, kafka.EventMediaTranscodeRequested)
	if len(out) != 1 || out[0]["post_id"] != id || out[0]["purpose"] != "reel" || out[0]["owner_id"] != ada.AccountID ||
		!strings.HasPrefix(out[0]["source"].(map[string]any)["object"].(map[string]any)["key"].(string), "apparule/test/media/source/"+id+"/") {
		t.Fatalf("transcode request: %v", out)
	}

	// Not ready: the author sees it, nobody else does, no feed carries it.
	if got := e.call(t, ada, "GET", "/api/v1/posts/"+id, nil); got.Status != 200 || got.json(t)["playback"].(map[string]any)["state"] != "processing" {
		t.Fatalf("author: %d %s", got.Status, got.Raw)
	}
	if got := e.call(t, kiki, "GET", "/api/v1/posts/"+id, nil); got.Status != 404 {
		t.Fatalf("a follower before it is ready: %d", got.Status)
	}
	for _, path := range []string{"/api/v1/reels", "/api/v1/reels/following", "/api/v1/profiles/" + ada.Username + "/reels", "/api/v1/feed", "/api/v1/explore"} {
		if got := e.call(t, kiki, "GET", path, nil); got.Status != 200 || len(got.items(t)) != 0 {
			t.Fatalf("%s lists a Reel that is not ready: %s", path, got.Raw)
		}
	}
	if mine := e.call(t, ada, "GET", "/api/v1/profiles/"+ada.Username+"/reels", nil).items(t); len(mine) != 1 {
		t.Fatalf("the author's grid shows the processing Reel: %v", mine)
	}
	if got := e.call(t, kiki, "POST", "/api/v1/posts/"+id+"/like", nil); got.Status != 404 {
		t.Fatalf("no like before it is ready: %d", got.Status)
	}

	// Ready: the first result wins; a repeat of the same request changes nothing.
	e.transcoded(t, id, "ready", "req-1")
	e.transcoded(t, id, "failed", "req-1")
	got := e.call(t, kiki, "GET", "/api/v1/posts/"+id, nil)
	if got.Status != 200 {
		t.Fatalf("ready: %d %s", got.Status, got.Raw)
	}
	pb = got.json(t)["playback"].(map[string]any)
	if pb["state"] != "ready" || pb["manifest_url"] != "https://signed.test/apparule/test/media/video/"+id+"/master.m3u8" || pb["poster_url"] == nil {
		t.Fatalf("playback: %v", pb)
	}
	if got.json(t)["duration_ms"].(float64) != 18000 {
		t.Fatalf("duration: %v", got.json(t)["duration_ms"])
	}
	for _, path := range []string{"/api/v1/reels/following", "/api/v1/profiles/" + ada.Username + "/reels"} {
		if got := e.call(t, kiki, "GET", path, nil).items(t); len(got) != 1 || got[0]["id"] != id {
			t.Fatalf("%s: %v", path, got)
		}
	}
	// Explore and a profile's Looks stay image-only; the feed (glue) carries the Reel as a Reel card.
	for _, path := range []string{"/api/v1/explore", "/api/v1/profiles/" + ada.Username + "/posts"} {
		if got := e.call(t, kiki, "GET", path, nil); len(got.items(t)) != 0 {
			t.Fatalf("%s carries a Reel: %s", path, got.Raw)
		}
	}
	feed := e.call(t, kiki, "GET", "/api/v1/feed", nil).items(t)
	if len(feed) != 1 || feed[0]["id"] != id || feed[0]["kind"] != "reel" {
		t.Fatalf("/api/v1/feed: %v", feed)
	}
	// The feed card plays the Reel inline: it carries the playlist, not only the poster.
	if fpb := feed[0]["playback"].(map[string]any); fpb["state"] != "ready" ||
		fpb["manifest_url"] != "https://signed.test/apparule/test/media/video/"+id+"/master.m3u8" || fpb["poster_url"] == nil {
		t.Fatalf("/api/v1/feed playback: %v", fpb)
	}
	if got := e.call(t, kiki, "POST", "/api/v1/posts/"+id+"/like", nil); got.Status != 204 {
		t.Fatalf("like: %d", got.Status)
	}
	if got := e.call(t, kiki, "GET", "/api/v1/posts/"+id, nil).json(t); got["like_count"].(float64) != 1 || got["liked"] != true {
		t.Fatalf("engagement: %v", got)
	}
	if n := e.scalar(t, `SELECT count(*) FROM media_job WHERE state = 'ready' AND finished_at IS NOT NULL`); n != 1 {
		t.Fatal("the job is ready")
	}

	// A blocked pair loses the Reel either way.
	e.block(t, kiki, ada)
	if got := e.call(t, kiki, "GET", "/api/v1/posts/"+id, nil); got.Status != 404 {
		t.Fatalf("blocked: %d", got.Status)
	}
	if got := e.call(t, kiki, "GET", "/api/v1/profiles/"+ada.Username+"/reels", nil); got.Status != 404 {
		t.Fatalf("a blocked profile's grid: %d", got.Status)
	}

	// A failed transcode shows the author the reason and nobody else anything.
	bad := e.reel(t, ada, "Broken", 15_000)
	e.transcoded(t, bad, "failed", "req-2")
	if got := e.call(t, ada, "GET", "/api/v1/posts/"+bad, nil).json(t)["playback"].(map[string]any); got["state"] != "failed" || got["error_code"] != "unsupported_codec" {
		t.Fatalf("failed: %v", got)
	}
	other := e.user(t, "other")
	if got := e.call(t, other, "GET", "/api/v1/posts/"+bad, nil); got.Status != 404 {
		t.Fatalf("a failed Reel to a stranger: %d", got.Status)
	}
}

func TestReelRules(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	kiki := e.user(t, "kiki")

	// Reels are for designers: ticket and post.
	if got := e.call(t, kiki, "POST", "/api/v1/media/tickets", map[string]any{"kind": "reel", "count": 1}); got.Status != 403 || got.errReason(t) != "designer_required" {
		t.Fatalf("reel ticket: %d %s", got.Status, got.Raw)
	}
	if got := e.call(t, kiki, "POST", "/api/v1/posts", map[string]any{"kind": "reel", "caption": "x", "media": []any{map[string]any{"media_id": "00000000-0000-4000-8000-000000000000"}}}); got.Status != 403 || got.errReason(t) != "designer_required" {
		t.Fatalf("reel post: %d %s", got.Status, got.Raw)
	}
	// Tickets: stories for anyone, one item only, known kinds only.
	if got := e.call(t, kiki, "POST", "/api/v1/media/tickets", map[string]any{"kind": "story", "count": 1}); got.Status != 201 {
		t.Fatalf("story ticket: %d %s", got.Status, got.Raw)
	}
	for name, body := range map[string]any{"two stories": map[string]any{"kind": "story", "count": 2}, "two reels": map[string]any{"kind": "reel", "count": 2},
		"unknown": map[string]any{"kind": "live", "count": 1}} {
		if got := e.call(t, ada, "POST", "/api/v1/media/tickets", body); got.Status != 422 {
			t.Fatalf("%s: %d", name, got.Status)
		}
	}
	// Covers: one image, designers only; an event cover takes staff too.
	for _, kind := range []string{"event_cover", "live_cover"} {
		got := e.call(t, ada, "POST", "/api/v1/media/tickets", map[string]any{"kind": kind, "count": 1})
		if got.Status != 201 {
			t.Fatalf("%s ticket: %d %s", kind, got.Status, got.Raw)
		}
		upload := got.json(t)["upload"].(map[string]any)
		if claims := claimsOf(t, upload["ticket"].(string)); claims.Target.Kind != kind || claims.MaxFiles != 1 {
			t.Fatalf("%s ticket claims: %+v", kind, claims)
		}
		if got := e.call(t, kiki, "POST", "/api/v1/media/tickets", map[string]any{"kind": kind, "count": 1}); got.Status != 403 {
			t.Fatalf("%s ticket for a non-designer: %d", kind, got.Status)
		}
		if got := e.call(t, ada, "POST", "/api/v1/media/tickets", map[string]any{"kind": kind, "count": 2}); got.Status != 422 {
			t.Fatalf("two %s items: %d", kind, got.Status)
		}
	}
	if got := e.call(t, kiki, "POST", "/api/v1/media/tickets", map[string]any{"count": 1}); got.Status != 403 {
		t.Fatalf("a post ticket still needs a designer profile: %d", got.Status)
	}
	if got := e.call(t, ada, "POST", "/api/v1/media/tickets", map[string]any{"count": 2}); got.Status != 201 {
		t.Fatalf("a post ticket: %d", got.Status)
	}

	// Length: 3 to 20 seconds (ruling C64).
	short := e.postReel(t, ada, e.upload(t, ada, "reel", 2_999), "short")
	if short.Status != 422 || short.errCode(t) != "video_too_short" {
		t.Fatalf("2.999 s: %d %s", short.Status, short.Raw)
	}
	long := e.postReel(t, ada, e.upload(t, ada, "reel", 20_001), "long")
	if long.Status != 422 || long.errCode(t) != "video_too_long" {
		t.Fatalf("20.001 s: %d %s", long.Status, long.Raw)
	}
	if got := e.postReel(t, ada, e.upload(t, ada, "reel", 3_000), "edge"); got.Status != 202 {
		t.Fatalf("3 s: %d %s", got.Status, got.Raw)
	}
	if got := e.postReel(t, ada, e.upload(t, ada, "reel", 20_000), "edge"); got.Status != 202 {
		t.Fatalf("20 s: %d %s", got.Status, got.Raw)
	}
	// Media: a Reel's own, unused, one video, a caption, a known currency.
	m := e.upload(t, ada, "reel", 10_000)
	if got := e.postReel(t, kiki, m, "mine?"); got.Status != 403 {
		t.Fatalf("someone else's media: %d", got.Status)
	}
	other := e.designer(t, "bo")
	if got := e.postReel(t, other, m, "mine?"); got.Status != 422 {
		t.Fatalf("another designer's media: %d", got.Status)
	}
	if got := e.postReel(t, ada, e.upload(t, ada, "story", 0), "a story photo"); got.Status != 422 {
		t.Fatalf("a story upload is not a Reel: %d", got.Status)
	}
	if got := e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"kind": "reel", "caption": "", "media": []any{map[string]any{"media_id": m}}}); got.Status != 422 {
		t.Fatalf("no caption: %d", got.Status)
	}
	if got := e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"kind": "reel", "caption": "two", "media": []any{map[string]any{"media_id": m}, map[string]any{"media_id": m}}}); got.Status != 422 {
		t.Fatalf("two media: %d", got.Status)
	}
	for _, price := range []map[string]any{{"amount_minor": 100, "currency": "ZZZ"}, {"amount_minor": 0, "currency": "GBP"}, {"amount_minor": -5, "currency": "USD"}} {
		if got := e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"kind": "reel", "caption": "x", "price": price, "media": []any{map[string]any{"media_id": m}}}); got.Status != 422 {
			t.Fatalf("price %v: %d", price, got.Status)
		}
	}
	if got := e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"kind": "story", "caption": "x", "media": []any{map[string]any{"media_id": m}}}); got.Status != 422 {
		t.Fatalf("unknown kind: %d", got.Status)
	}
	if got := e.postReel(t, ada, m, "ok"); got.Status != 202 {
		t.Fatalf("the media was never used by the refusals: %d %s", got.Status, got.Raw)
	}
	if got := e.postReel(t, ada, m, "again"); got.Status != 422 {
		t.Fatalf("media used twice: %d", got.Status)
	}
	// The 20 posts a day count Reels too.
	e.exec(t, `INSERT INTO post (designer_id, caption, turnaround_days, created_at) SELECT $1, 'filler', 7, now() FROM generate_series(1, 20 - (SELECT count(*) FROM post WHERE designer_id = $1)::int)`, *ada.DesignerID)
	if got := e.postReel(t, ada, e.upload(t, ada, "reel", 10_000), "one too many"); got.Status != 429 {
		t.Fatalf("21st post of the day: %d %s", got.Status, got.Raw)
	}
}

// A designer's prices are in the currency their payouts are in (naira for ada, paid through Paystack): a price in
// another currency is refused naming the right one, and one that names none is filled in.
func TestImagePostPriceIsInTheDesignersPayoutCurrency(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	kiki := e.user(t, "kiki")
	post := func(price map[string]any) srReply {
		return e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"caption": "Linen set", "price": price,
			"media": []any{map[string]any{"media_id": e.upload2(t, ada), "alt_text": "Linen"}}})
	}
	for _, other := range []string{"EUR", "USD", "GBP"} {
		r := post(map[string]any{"amount_minor": 120_00, "currency": other})
		if r.Status != 422 || !strings.Contains(string(r.Raw), "price_currency_mismatch") || !strings.Contains(string(r.Raw), "NGN") {
			t.Fatalf("a price in %s: %d %s", other, r.Status, r.Raw)
		}
	}
	r := post(map[string]any{"amount_minor": 120_00})
	if r.Status != 201 || r.json(t)["currency"] != "NGN" || r.json(t)["base_price_cents"].(float64) != 12000 {
		t.Fatalf("a price with no currency: %d %s", r.Status, r.Raw)
	}
	if got := e.call(t, kiki, "GET", "/api/v1/posts/"+r.json(t)["id"].(string), nil); got.Status != 200 || got.json(t)["caption"] != "Linen set" {
		t.Fatalf("an image post keeps its shape: %d %s", got.Status, got.Raw)
	}
	// Editing the price is held to the same currency.
	id := r.json(t)["id"].(string)
	if got := e.call(t, ada, "PATCH", "/api/v1/posts/"+id, map[string]any{"price": map[string]any{"amount_minor": 99_00, "currency": "USD"}}); got.Status != 422 || !strings.Contains(string(got.Raw), "price_currency_mismatch") {
		t.Fatalf("editing to dollars: %d %s", got.Status, got.Raw)
	}
}

func TestForYouAndFollowingReels(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	bo := e.designer(t, "bo")
	cy := e.designer(t, "cy")
	viewer := e.user(t, "viewer")
	e.exec(t, `UPDATE account SET age_band = '18_plus'`) // everyone here answered 18 or older (D72)
	e.follow(t, viewer, ada)
	e.follow(t, viewer, bo)
	mk := func(who *service.Principal, caption string, age time.Duration) string {
		id := e.reel(t, who, caption, 20_000)
		e.transcoded(t, id, "ready", "r-"+id)
		e.exec(t, `UPDATE post SET created_at = now() - make_interval(secs => $2) WHERE id = $1`, id, age.Seconds())
		return id
	}
	a1 := mk(ada, "ada 1h", time.Hour)
	b2 := mk(bo, "bo 2h", 2*time.Hour)
	c1 := mk(cy, "cy 30m", 30*time.Minute) // not followed
	a9 := mk(ada, "ada 9h", 9*time.Hour)
	_ = e.reel(t, ada, "still processing", 20_000)

	following := ids(e.call(t, viewer, "GET", "/api/v1/reels/following", nil).items(t))
	if len(following) != 3 || following[0] != a1 || following[1] != b2 || following[2] != a9 {
		t.Fatalf("Following is newest first from followed designers only: %v (want %v)", following, []string{a1, b2, a9})
	}
	forYou := ids(e.call(t, viewer, "GET", "/api/v1/reels", nil).items(t))
	if len(forYou) != 4 || !hasID(forYou, c1) || forYou[0] == c1 || forYou[len(forYou)-1] == a1 {
		t.Fatalf("For You: a followed Reel outranks a stranger's slightly newer one, and every ready Reel shows once: %v", forYou)
	}
	if own := ids(e.call(t, ada, "GET", "/api/v1/reels", nil).items(t)); hasID(own, a1) || hasID(own, a9) || len(own) != 2 {
		t.Fatalf("a designer's own Reels are not in her For You: %v", own)
	}
	// A repost by a followed account brings an unfollowed designer's Reel into Following, with reposted_by.
	e.exec(t, `INSERT INTO repost (post_id, account_id, created_at) VALUES ($1, $2, now() - interval '10 minutes'), ($1, $3, now() - interval '5 minutes')`, c1, ada.AccountID, bo.AccountID)
	e.exec(t, `UPDATE post SET repost_count = 2 WHERE id = $1`, c1)
	page := e.call(t, viewer, "GET", "/api/v1/reels/following", nil).items(t)
	if len(page) != 4 || page[0]["id"] != c1 {
		t.Fatalf("a followed account's repost surfaces the Reel: %v", ids(page))
	}
	by := page[0]["reposted_by"].(map[string]any)
	if by["account"].(map[string]any)["username"] != bo.Username || by["others"].(float64) != 1 || page[0]["repost_count"].(float64) != 2 {
		t.Fatalf("reposted_by names the latest followed reposter and counts the other: %v", by)
	}
	if page[1]["reposted_by"] != nil {
		t.Fatalf("an original Reel carries no reposted_by: %v", page[1])
	}
	// A reposter the viewer blocked is not named.
	// A block row with the follow left in place: the query itself must skip the reposter.
	e.exec(t, `INSERT INTO block (blocker_id, blocked_id) VALUES ($1, $2)`, viewer.AccountID, bo.AccountID)
	page = e.call(t, viewer, "GET", "/api/v1/reels/following", nil).items(t)
	by = page[0]["reposted_by"].(map[string]any)
	if by["account"].(map[string]any)["username"] != ada.Username || by["others"].(float64) != 0 {
		t.Fatalf("with bo blocked: %v", by)
	}
}

func TestReelPagesAreFrozenAndEnd(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	viewer := e.user(t, "viewer")
	e.follow(t, viewer, ada)
	var want []string
	for i := 0; i < 5; i++ {
		id := e.reel(t, ada, "r", 10_000)
		e.transcoded(t, id, "ready", "r-"+id)
		e.exec(t, `UPDATE post SET created_at = now() - make_interval(mins => $2) WHERE id = $1`, id, 60-i*10)
		want = append(want, id)
	}
	for _, base := range []string{"/api/v1/reels/following", "/api/v1/reels"} {
		first := e.call(t, viewer, "GET", base+"?limit=2", nil)
		cursor, _ := first.json(t)["next_cursor"].(string)
		if len(first.items(t)) != 2 || cursor == "" {
			t.Fatalf("%s first page: %s", base, first.Raw)
		}
		// A Reel posted between the pages joins neither page.
		late := e.reel(t, ada, "late", 10_000)
		e.transcoded(t, late, "ready", "r-"+late)
		got := ids(first.items(t))
		for cursor != "" {
			next := e.call(t, viewer, "GET", base+"?limit=2&cursor="+cursor, nil)
			got = append(got, ids(next.items(t))...)
			cursor, _ = next.json(t)["next_cursor"].(string)
		}
		if len(got) != 5 || hasID(got, late) {
			t.Fatalf("%s: the scroll is frozen at its first page: %v", base, got)
		}
		seen := map[string]bool{}
		for _, id := range got {
			if seen[id] {
				t.Fatalf("%s: %s twice", base, id)
			}
			seen[id] = true
		}
		e.exec(t, `DELETE FROM post WHERE id = $1`, late)
	}
	if got := ids(e.call(t, viewer, "GET", "/api/v1/reels/following", nil).items(t)); got[0] != want[4] {
		t.Fatalf("newest first: %v", got)
	}
	// A cursor belongs to its caller and its list.
	cur, _ := e.call(t, viewer, "GET", "/api/v1/reels/following?limit=1", nil).json(t)["next_cursor"].(string)
	other := e.user(t, "other")
	e.follow(t, other, ada)
	if got := e.call(t, other, "GET", "/api/v1/reels/following?limit=1&cursor="+cur, nil); len(got.items(t)) != 1 {
		t.Fatalf("a borrowed cursor starts a fresh scroll: %s", got.Raw)
	}
	if got := e.call(t, viewer, "GET", "/api/v1/reels?cursor=garbage", nil); got.Status != 200 {
		t.Fatalf("a garbage cursor: %d", got.Status)
	}
}

func TestReelViewsCountOncePerDay(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	kiki := e.user(t, "kiki")
	id := e.reel(t, ada, "r", 20_000)
	e.transcoded(t, id, "ready", "r-"+id)
	views := func(who *service.Principal, vs ...map[string]any) int {
		return e.call(t, who, "POST", "/api/v1/posts/"+id+"/views", map[string]any{"views": vs}).Status
	}
	count := func() int { return e.scalar(t, `SELECT view_count FROM post WHERE id = $1`, id) }
	v := func(post string, watched, dur int) map[string]any {
		return map[string]any{"post_id": post, "watched_ms": watched, "duration_ms": dur}
	}
	if views(kiki, v(id, 2_500, 20_000)) != 204 || count() != 0 {
		t.Fatalf("2.5 s of a minute is not a view: %d", count())
	}
	if views(kiki, v(id, 3_000, 20_000)) != 204 || count() != 1 {
		t.Fatalf("3 s is a view: %d", count())
	}
	if views(kiki, v(id, 20_000, 20_000)) != 204 || count() != 1 {
		t.Fatalf("a second view in 24 hours is the same view: %d", count())
	}
	e.exec(t, `UPDATE reel_view SET viewed_at = now() - interval '25 hours'`)
	if views(kiki, v(id, 10_000, 20_000)) != 204 || count() != 2 {
		t.Fatalf("a day later counts again: %d", count())
	}
	short := e.reel(t, ada, "s", 4_000)
	e.transcoded(t, short, "ready", "r-"+short)
	other := e.user(t, "other")
	if views(other, v(short, 2_000, 4_000)) != 204 || e.scalar(t, `SELECT view_count FROM post WHERE id = $1`, short) != 1 {
		t.Fatal("half of a 4 s clip is a view")
	}
	// The client's claimed duration is not trusted; the author's own views never count.
	third := e.user(t, "third")
	if views(third, v(id, 3_100, 1)) != 204 || count() != 3 {
		t.Fatalf("a qualifying watch counts whatever the client says the clip lasts: %d", count())
	}
	if views(ada, v(id, 20_000, 20_000)) != 204 || count() != 3 {
		t.Fatalf("the author's own view: %d", count())
	}
	// Batches: two Reels in one call, a repeated id once, unknown ids and bad bodies still 204.
	if views(e.user(t, "batcher"), v(id, 17_000, 20_000), v(short, 4_000, 4_000), v(short, 4_000, 4_000), v("nope", 9, 9),
		v("00000000-0000-4000-8000-000000000000", 9_000, 9_000)) != 204 || count() != 4 || e.scalar(t, `SELECT view_count FROM post WHERE id = $1`, short) != 2 {
		t.Fatalf("batch: %d", count())
	}
	for name, body := range map[string]any{"garbage": "not json", "empty": map[string]any{}, "empty list": map[string]any{"views": []any{}}} {
		if got := e.call(t, kiki, "POST", "/api/v1/posts/"+id+"/views", body); got.Status != 204 {
			t.Fatalf("%s: %d", name, got.Status)
		}
	}
	// A Reel not ready or hidden from the viewer counts nothing.
	hidden := e.reel(t, ada, "p", 10_000)
	if views(e.user(t, "late"), v(hidden, 9_000, 10_000)) != 204 || e.scalar(t, `SELECT view_count FROM post WHERE id = $1`, hidden) != 0 {
		t.Fatal("a Reel still processing counts no view")
	}
	e.block(t, kiki, ada)
	if views(kiki, v(short, 4_000, 4_000)) != 204 || e.scalar(t, `SELECT view_count FROM post WHERE id = $1`, short) != 2 {
		t.Fatal("a blocked viewer counts no view")
	}
	if got := e.call(t, nil, "POST", "/api/v1/posts/"+id+"/views", map[string]any{"views": []any{}}); got.Status != 401 {
		t.Fatalf("signed out: %d", got.Status)
	}
}

func TestTranscodeJobsAreResentWithBackoffThenFailAndLateResultRevives(t *testing.T) {
	e := srSetup(t)
	ctx := context.Background()
	ada := e.designer(t, "ada")
	id := e.reel(t, ada, "r", 20_000)
	first := e.outbox(t, kafka.EventMediaTranscodeRequested)
	if len(first) != 1 {
		t.Fatalf("one request: %v", first)
	}
	var requestID string
	age := func(interval string) {
		e.exec(t, `UPDATE media_job SET created_at = now() - $2::interval WHERE post_id = $1`, id, interval)
	}
	sweepOnce := func() { // the sweeper reads the clock of the database
		if err := e.sweeper().Media(ctx); err != nil {
			t.Fatal(err)
		}
	}
	sweepOnce()
	if got := e.outbox(t, kafka.EventMediaTranscodeRequested); len(got) != 0 {
		t.Fatalf("a young job is not resent: %v", got)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT request_id FROM media_job WHERE post_id = $1`, id).Scan(&requestID)
	})
	age("11 minutes")
	sweepOnce()
	again := e.outbox(t, kafka.EventMediaTranscodeRequested)
	if len(again) != 1 || again[0]["job_id"] != first[0]["job_id"] {
		t.Fatalf("an old job is sent again: %v", again)
	}
	if n := e.scalar(t, `SELECT count(*) FROM outbox WHERE event = $1 AND request_id = $2`, kafka.EventMediaTranscodeRequested, requestID); n != 2 {
		t.Fatalf("the request id is kept on re-send: %d rows carry it", n)
	}
	// The wait doubles with each send: eleven minutes is not enough for the second re-send.
	age("11 minutes")
	sweepOnce()
	if got := e.outbox(t, kafka.EventMediaTranscodeRequested); len(got) != 0 {
		t.Fatalf("a job is not resent before its backed-off wait: %v", got)
	}
	// Eight sends in all fit in the window; each wait is capped at two hours.
	for send := 3; send <= 8; send++ {
		age("3 hours")
		sweepOnce()
		if got := e.outbox(t, kafka.EventMediaTranscodeRequested); len(got) != 1 {
			t.Fatalf("send %d: %v", send, got)
		}
	}
	if pb := e.call(t, ada, "GET", "/api/v1/posts/"+id, nil).json(t)["playback"].(map[string]any); pb["state"] != "processing" {
		t.Fatalf("a job still being sent is processing: %v", pb)
	}
	age("3 hours")
	sweepOnce()
	if got := e.outbox(t, kafka.EventMediaTranscodeRequested); len(got) != 0 {
		t.Fatalf("no send beyond the last: %v", got)
	}
	pb := e.call(t, ada, "GET", "/api/v1/posts/"+id, nil).json(t)["playback"].(map[string]any)
	if pb["state"] != "failed" || pb["error_code"] != "provider_unavailable" {
		t.Fatalf("a job sent eight times fails: %v", pb)
	}
	// A late ready result revives a job that failed only because the provider was away.
	e.transcoded(t, id, "ready", "late")
	if pb := e.call(t, ada, "GET", "/api/v1/posts/"+id, nil).json(t)["playback"].(map[string]any); pb["state"] != "ready" || pb["error_code"] != nil {
		t.Fatalf("a late ready result: %v", pb)
	}

	// A late failed result changes nothing, and a job that failed for its own reason stays failed.
	bad := e.reel(t, ada, "r3", 20_000)
	e.transcoded(t, bad, "failed", "bad1")
	e.transcoded(t, bad, "ready", "bad2")
	if pb := e.call(t, ada, "GET", "/api/v1/posts/"+bad, nil).json(t)["playback"].(map[string]any); pb["state"] != "failed" || pb["error_code"] == "provider_unavailable" {
		t.Fatalf("a job that failed for its own reason is not revived: %v", pb)
	}

	// A ready job's source video goes a day later.
	ok := e.reel(t, ada, "r2", 20_000)
	e.transcoded(t, ok, "ready", "ok-1")
	var source string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT source_object_key FROM media_job WHERE post_id = $1`, ok).Scan(&source)
	})
	sweepOnce()
	if _, there := e.store.objects[source]; !there {
		t.Fatal("the source stays for a day")
	}
	e.exec(t, `UPDATE media_job SET finished_at = now() - interval '25 hours' WHERE post_id = $1`, ok)
	sweepOnce()
	if _, there := e.store.objects[source]; there {
		t.Fatal("the source is deleted a day after ready")
	}
	if n := e.scalar(t, `SELECT count(*) FROM media_job WHERE post_id = $1 AND source_deleted_at IS NOT NULL`, ok); n != 1 {
		t.Fatal("the deletion is recorded")
	}
}

func TestDeletingAReelRemovesItsFiles(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	kiki := e.user(t, "kiki")
	id := e.reel(t, ada, "r", 10_000)
	e.transcoded(t, id, "ready", "d-"+id)
	e.store.objects["apparule/test/media/video/"+id+"/master.m3u8"] = []byte("m")
	e.store.objects["apparule/test/media/video/"+id+"/seg00.ts"] = []byte("s")
	if got := e.call(t, kiki, "DELETE", "/api/v1/posts/"+id, nil); got.Status != 403 {
		t.Fatalf("a stranger deletes: %d", got.Status)
	}
	if got := e.call(t, ada, "DELETE", "/api/v1/posts/"+id, nil); got.Status != 204 {
		t.Fatalf("delete: %d %s", got.Status, got.Raw)
	}
	for k := range e.store.objects {
		if strings.Contains(k, id) {
			t.Fatalf("%s survived the delete", k)
		}
	}
	if n := e.scalar(t, `SELECT count(*) FROM media_job WHERE post_id = $1`, id); n != 0 {
		t.Fatal("the job goes with the Reel")
	}
	if got := e.call(t, kiki, "GET", "/api/v1/posts/"+id, nil); got.Status != 404 {
		t.Fatalf("gone: %d", got.Status)
	}
}
