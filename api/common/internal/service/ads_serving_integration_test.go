package service_test

import (
	"context"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/testredis"
)

func (a *adsEnv) sql(t *testing.T, sql string, args ...any) {
	t.Helper()
	a.system(t, func(ctx context.Context, tx pgx.Tx) error { _, err := tx.Exec(ctx, sql, args...); return err })
}

func TestAdsServeToWhomD77And72Allow(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Adire shirt", "adire")
	id := a.running(t, d, campaignBody(post, nil))

	adult := a.viewer(t)
	got := a.slot(t, adult, "feed", 10)
	if len(got) != 1 || got[0].Label != "Sponsored" || got[0].CampaignID != id || got[0].PostID != post || got[0].Advertiser.Username != d.Username || got[0].AfterOrganic != 5 || got[0].ServeID == "" {
		t.Fatalf("adult served: %+v", got)
	}
	// Slots: one for every 5 organic items, never among the first 3.
	for organic, want := range map[int]int{0: 0, 3: 0, 4: 0, 5: 1, 9: 1, 10: 1} {
		a.counters.Down = false
		if n := len(a.slot(t, a.viewer(t), "feed", organic)); n != want {
			t.Fatalf("%d organic items: %d ads, want %d", organic, n, want)
		}
	}
	if n := len(a.slot(t, a.viewer(t), "story", 10)); n != 0 {
		t.Fatalf("a feed-only campaign served in stories")
	}

	never := map[string]*service.Principal{
		"a minor":                 a.person(t, "13_17", false),
		"no age band":             a.person(t, "", false),
		"the advertiser's own":    d,
		"a blocked viewer":        a.viewer(t),
		"a viewer who blocked":    a.viewer(t),
		"a viewer who hid it":     a.viewer(t),
		"a suspended viewer":      a.viewer(t),
		"a pending-deletion user": a.viewer(t),
	}
	if err := a.s.SetBlock(context.Background(), d, never["a blocked viewer"].Username, true); err != nil {
		t.Fatal(err)
	}
	if err := a.s.SetBlock(context.Background(), never["a viewer who blocked"], d.Username, true); err != nil {
		t.Fatal(err)
	}
	hider := never["a viewer who hid it"]
	hidden := a.slot(t, hider, "feed", 5)
	if len(hidden) != 1 {
		t.Fatalf("hider not served first: %v", hidden)
	}
	a.must(t, a.call(t, hider, "POST", "/ads/serves/"+hidden[0].ServeID+"/hide", map[string]any{"reason": "not for me"}), 204)
	a.sql(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, never["a suspended viewer"].AccountID)
	a.sql(t, `UPDATE account SET deletion_state = 'deletion_pending' WHERE id = $1`, never["a pending-deletion user"].AccountID)
	for who, p := range never {
		t.Run(who, func(t *testing.T) {
			if got := a.slot(t, p, "feed", 10); len(got) != 0 {
				t.Fatalf("%s was served an ad: %+v", who, got)
			}
		})
	}
	// Hiding is for good: still nothing after more tries, and one more hide changes nothing.
	a.must(t, a.call(t, hider, "POST", "/ads/serves/"+hidden[0].ServeID+"/hide", nil), 204)
	if n := a.count(t, `SELECT count(*) FROM ad_hide WHERE account_id = $1`, hider.AccountID); n != 1 {
		t.Fatalf("%d hides, want 1", n)
	}
	if len(a.slot(t, hider, "feed", 10)) != 0 {
		t.Fatalf("a hidden campaign returned")
	}

	// Fails closed on state: not active, budget used, unknown commerce state, ended, unpaid, creative not approved, advertiser gone.
	states := map[string]string{
		"paused":               `status = 'paused', paused_reason = 'advertiser'`,
		"budget used":          `status = 'budget_used'`,
		"commerce says none":   `commerce_state = 'none'`,
		"commerce budget used": `commerce_state = 'budget_used'`,
		"ended by clock":       `starts_at = now() - interval '3 days', ends_at = now() - interval '1 minute'`,
		"spent to the budget":  `spent_minor = budget_minor`,
		"scheduled":            `status = 'scheduled', starts_at = now() + interval '1 hour', ends_at = now() + interval '2 days'`,
	}
	reset := `UPDATE ad_campaign SET status = 'active', paused_reason = NULL, commerce_state = 'active', spent_minor = 0,
		starts_at = now() - interval '1 hour', ends_at = now() + interval '3 days' WHERE id = $1`
	for name, set := range states {
		a.sql(t, `UPDATE ad_campaign SET `+set+` WHERE id = $1`, id)
		if got := a.slot(t, a.viewer(t), "feed", 10); len(got) != 0 {
			t.Fatalf("%s: served %+v", name, got)
		}
		a.sql(t, reset, id)
	}
	a.sql(t, `UPDATE ad_creative SET review_state = 'pending' WHERE campaign_id = $1`, id)
	if len(a.slot(t, a.viewer(t), "feed", 10)) != 0 {
		t.Fatalf("an unreviewed creative was served")
	}
	a.sql(t, `UPDATE ad_creative SET review_state = 'approved' WHERE campaign_id = $1`, id)
	a.sql(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, d.AccountID)
	if len(a.slot(t, a.viewer(t), "feed", 10)) != 0 {
		t.Fatalf("a suspended advertiser's ad was served")
	}
	a.sql(t, `UPDATE account SET suspended_at = NULL WHERE id = $1`, d.AccountID)
	a.sql(t, `UPDATE post SET hidden_at = now() WHERE id = $1`, post)
	if len(a.slot(t, a.viewer(t), "feed", 10)) != 0 {
		t.Fatalf("a hidden post was promoted")
	}
	a.sql(t, `UPDATE post SET hidden_at = NULL WHERE id = $1`, post)
	if len(a.slot(t, a.viewer(t), "feed", 10)) != 1 {
		t.Fatalf("the campaign did not serve again after the resets")
	}

	// A Redis that cannot count, or no serve store at all, serves nothing.
	v := a.viewer(t)
	a.counters.Down = true
	if got := a.slot(t, v, "feed", 10); len(got) != 0 {
		t.Fatalf("served with counters down: %+v", got)
	}
	a.counters.Down = false
	saved := a.s.Ads
	a.s.Ads.Counters = nil
	if len(a.slot(t, v, "feed", 10)) != 0 {
		t.Fatalf("served with no counters")
	}
	a.s.Ads = saved
	a.s.Ads.Serve = nil
	if len(a.slot(t, v, "feed", 10)) != 0 {
		t.Fatalf("served with no signer")
	}
	a.s.Ads = saved
}

func TestAdsTargetingUsesOnlyWhatTheProductHolds(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Gele", "gele", "bridal")
	ctx := context.Background()

	// followers: only the advertiser's followers.
	followers := a.running(t, d, campaignBody(post, map[string]any{"audience": map[string]any{"kind": "followers"}}))
	fan, stranger := a.viewer(t), a.viewer(t)
	if err := a.s.SetFollow(ctx, fan, d.Username, true); err != nil {
		t.Fatal(err)
	}
	if len(a.slot(t, stranger, "feed", 5)) != 0 {
		t.Fatalf("a stranger saw a followers ad")
	}
	if got := a.slot(t, fan, "feed", 5); len(got) != 1 {
		t.Fatalf("a follower did not see it")
	} else if why := a.must(t, a.call(t, fan, "GET", "/ads/serves/"+got[0].ServeID+"/why", nil), 200); !adContains(why, "You follow this designer") || !adContains(why, "Paid for by "+"Designer") {
		t.Fatalf("why: %s", why.Raw)
	}
	a.sql(t, `UPDATE ad_campaign SET status = 'ended' WHERE id = $1`, followers)

	// interests: the style tags of what the viewer liked in the last 30 days.
	interests := a.running(t, d, campaignBody(post, map[string]any{"audience": map[string]any{"kind": "interests", "style_tags": []string{"Bridal"}}, "name": "Interests"}))
	liker, plain := a.viewer(t), a.viewer(t)
	if err := a.s.SetLike(ctx, liker, post, true); err != nil {
		t.Fatal(err)
	}
	if len(a.slot(t, plain, "feed", 5)) != 0 {
		t.Fatalf("a viewer with no interest saw an interests ad")
	}
	got := a.slot(t, liker, "feed", 5)
	if len(got) != 1 {
		t.Fatalf("a viewer who liked a bridal look did not see it")
	}
	if why := a.must(t, a.call(t, liker, "GET", "/ads/serves/"+got[0].ServeID+"/why", nil), 200); !adContains(why, "You like looks tagged bridal") {
		t.Fatalf("why: %s", why.Raw)
	}
	a.sql(t, `UPDATE post_like SET created_at = now() - interval '40 days' WHERE account_id = $1`, liker.AccountID)
	if len(a.slot(t, liker, "feed", 5)) != 0 {
		t.Fatalf("a like from 40 days ago still targets")
	}
	a.sql(t, `UPDATE ad_campaign SET status = 'ended' WHERE id = $1`, interests)

	// regions: the viewer's profile location; no location matches no region.
	region := a.running(t, d, campaignBody(post, map[string]any{"audience": map[string]any{"kind": "everyone", "regions": []map[string]any{{"country": "NG", "state": "Lagos"}}}, "name": "Lagos"}))
	lagos, abuja, nowhere := a.viewer(t), a.viewer(t), a.viewer(t)
	a.sql(t, `UPDATE account SET profile_location = '{"city":"Ikeja","state":"Lagos","country":"NG"}' WHERE id = $1`, lagos.AccountID)
	a.sql(t, `UPDATE account SET profile_location = '{"city":"Abuja","state":"FCT","country":"NG"}' WHERE id = $1`, abuja.AccountID)
	if len(a.slot(t, abuja, "feed", 5)) != 0 || len(a.slot(t, nowhere, "feed", 5)) != 0 {
		t.Fatalf("a viewer outside the region, or with no location, saw a regional ad")
	}
	got = a.slot(t, lagos, "feed", 5)
	if len(got) != 1 {
		t.Fatalf("a viewer in Lagos did not see it")
	}
	if why := a.must(t, a.call(t, lagos, "GET", "/ads/serves/"+got[0].ServeID+"/why", nil), 200); !adContains(why, "You're in Lagos") {
		t.Fatalf("why: %s", why.Raw)
	}
	a.sql(t, `UPDATE ad_campaign SET status = 'ended' WHERE id = $1`, region)

	// everyone, no regions: "Shown to everyone 18 and over", and a viewer with no location is included.
	a.running(t, d, campaignBody(post, map[string]any{"name": "Everyone"}))
	got = a.slot(t, nowhere, "feed", 5)
	if len(got) != 1 {
		t.Fatalf("an everyone campaign skipped a viewer with no location")
	}
	if why := a.must(t, a.call(t, nowhere, "GET", "/ads/serves/"+got[0].ServeID+"/why", nil), 200); !adContains(why, "Shown to everyone 18 and over") {
		t.Fatalf("why: %s", why.Raw)
	}
}

func adContains(r adReply, text string) bool { return strings.Contains(string(r.Raw), text) }

func TestAdsFrequencyAndDailyCapsAndPacing(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Head wrap")
	a.running(t, d, campaignBody(post, map[string]any{"frequency_cap_per_day": 2}))
	v := a.viewer(t)
	served := 0
	for i := 0; i < 5; i++ {
		served += len(a.slot(t, v, "feed", 5))
	}
	if served != 2 {
		t.Fatalf("a viewer saw %d ads in a day, want the advertiser's cap of 2", served)
	}

	// A story ad is capped at 2 even when the advertiser's cap is higher.
	photo := a.adMedia(t, d, "ad_creative", 0)
	a.running(t, d, campaignBody(post, map[string]any{"name": "Story", "placements": []string{"story"}, "budget_minor": 3000000,
		"creative": map[string]any{"kind": "story_ad", "media_id": photo, "headline": "Fresh", "cta": "view_profile"}}))
	w := a.viewer(t)
	served = 0
	for i := 0; i < 5; i++ {
		got := a.slot(t, w, "story", 5)
		served += len(got)
		if len(got) == 1 && (got[0].MediaURL == "" || got[0].Headline != "Fresh" || got[0].CTA != "view_profile" || got[0].Kind != "story_ad") {
			t.Fatalf("story ad: %+v", got[0])
		}
	}
	if served != 2 {
		t.Fatalf("a viewer saw %d story ads, want 2", served)
	}

	// Daily cap: today's durable impressions at the frozen price reach it, the campaign stops for the day.
	capped := a.running(t, d, campaignBody(post, map[string]any{"name": "Capped", "budget_minor": 5000000, "daily_cap_minor": 1000000}))
	a.sql(t, `UPDATE ad_campaign SET status = 'ended' WHERE id <> $1`, capped)
	if len(a.slot(t, a.viewer(t), "feed", 5)) != 1 {
		t.Fatalf("the capped campaign did not serve under its cap")
	}
	a.sql(t, `INSERT INTO ad_rollup (campaign_id, day, placement, impressions) VALUES ($1, (now() AT TIME ZONE 'UTC')::date, 'feed', 4000)`, capped) // 4000 x 2,500 NGN / 1000 = 10,000 NGN
	if got := a.slot(t, a.viewer(t), "feed", 5); len(got) != 0 {
		t.Fatalf("served past the daily cap")
	}

	// Pacing: of two eligible campaigns the one further behind its schedule gets the slot.
	a.sql(t, `UPDATE ad_campaign SET status = 'ended'`)
	slow := a.running(t, d, campaignBody(post, map[string]any{"name": "Behind"}))
	fast := a.running(t, d, campaignBody(post, map[string]any{"name": "Ahead"}))
	a.sql(t, `UPDATE ad_campaign SET spent_minor = 3000000 WHERE id = $1`, fast)
	for i := 0; i < 3; i++ {
		if got := a.slot(t, a.viewer(t), "feed", 5); len(got) != 1 || got[0].CampaignID != slow {
			t.Fatalf("pacing chose %+v, want the campaign furthest behind (%s)", got, slow)
		}
	}
	if got := a.slot(t, a.viewer(t), "feed", 10); len(got) != 2 || got[0].CampaignID != slow || got[1].CampaignID != fast || got[0].AfterOrganic != 5 || got[1].AfterOrganic != 10 {
		t.Fatalf("two slots: %+v", got)
	}
}

func TestAdsEventsCountOnceAndOnlyForTheViewerWhoWasServed(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Beaded necklace")
	id := a.running(t, d, campaignBody(post, nil))
	v, other := a.viewer(t), a.viewer(t)
	card := a.slot(t, v, "feed", 5)[0]
	now := time.Now().UTC().Format(time.RFC3339)
	send := func(who *service.Principal, events ...map[string]any) {
		t.Helper()
		a.must(t, a.call(t, who, "POST", "/ads/events", map[string]any{"events": events}), 204)
	}
	imp := func(serve string) map[string]any {
		return map[string]any{"serve_id": serve, "kind": "impression", "at": now}
	}
	clk := func(serve string) map[string]any {
		return map[string]any{"serve_id": serve, "kind": "click", "at": now}
	}

	// Forged, tampered, someone else's: counted as nothing, answered 204 every time.
	send(v, imp("s1.garbage.sig"), imp(card.ServeID+"x"), imp(""), map[string]any{"serve_id": card.ServeID, "kind": "share", "at": now})
	send(other, imp(card.ServeID))
	if r := a.call(t, nil, "POST", "/ads/events", map[string]any{"events": []map[string]any{imp(card.ServeID)}}); r.Status != 401 {
		t.Fatalf("events without a session: %d", r.Status)
	}
	// The same impression three times, in one request and across requests, counts once; a click counts once too.
	send(v, imp(card.ServeID), imp(card.ServeID))
	send(v, imp(card.ServeID))
	send(v, clk(card.ServeID), clk(card.ServeID))
	// More than 50 in a request: the first 50 are read, the rest ignored, still 204.
	var many []map[string]any
	for i := 0; i < 60; i++ {
		many = append(many, imp(card.ServeID))
	}
	send(v, many...)

	n, err := a.s.FlushAdCounters(context.Background())
	if err != nil || n != 1 {
		t.Fatalf("flush: %d %v", n, err)
	}
	var impressions, clicks, reach int64
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT impressions, clicks, reach_est FROM ad_rollup WHERE campaign_id = $1 AND placement = 'feed'`, id).Scan(&impressions, &clicks, &reach)
	})
	if impressions != 1 || clicks != 1 || reach != 1 {
		t.Fatalf("rollup: %d impressions, %d clicks, reach %d; want 1, 1, 1", impressions, clicks, reach)
	}
	// A second flush with nothing new writes nothing and sends nothing new.
	if n, _ := a.s.FlushAdCounters(context.Background()); n != 0 {
		t.Fatalf("second flush wrote %d campaigns", n)
	}
	batches := a.outbox(t, kafka.EventAdsSpendBatch)
	if len(batches) != 1 {
		t.Fatalf("%d spend batches, want 1", len(batches))
	}
	imps := batches[0]["impressions"].(map[string]any)
	if batches[0]["campaign_id"] != id || imps["feed"].(float64) != 1 || imps["story"].(float64) != 0 || batches[0]["currency"] != "NGN" ||
		batches[0]["cpm_minor"].(map[string]any)["feed"].(float64) != 250000 {
		t.Fatalf("batch: %v", batches[0])
	}

	// An event for a campaign that stopped counts nothing, an expired token counts nothing.
	second := a.slot(t, a.viewer(t), "feed", 5)
	a.sql(t, `UPDATE ad_campaign SET status = 'paused', paused_reason = 'advertiser' WHERE id = $1`, id)
	late := second[0]
	send(a.viewerOf(t, late.ServeID), imp(late.ServeID))
	if n, _ := a.s.FlushAdCounters(context.Background()); n != 0 {
		t.Fatalf("an event for a paused campaign was counted")
	}
	a.sql(t, `UPDATE ad_campaign SET status = 'active', paused_reason = NULL WHERE id = $1`, id)
	expired := a.expiredServe(t, id, v)
	send(v, imp(expired))
	if n, _ := a.s.FlushAdCounters(context.Background()); n != 0 {
		t.Fatalf("an expired serve id was counted")
	}
	// Counters that cannot count drop the events and are no error.
	fresh := a.slot(t, a.viewer(t), "feed", 5)[0]
	a.counters.Down = true
	send(a.viewerOf(t, fresh.ServeID), imp(fresh.ServeID))
	a.counters.Down = false
	// ...and bill nothing: no rollup moves and no spend batch follows (flows/ads.md §7, a lost Redis over-bills nothing).
	if n, _ := a.s.FlushAdCounters(context.Background()); n != 0 {
		t.Fatalf("an event the counters dropped was billed: %d campaigns flushed", n)
	}
	if got := a.outbox(t, kafka.EventAdsSpendBatch); len(got) != 0 {
		t.Fatalf("a lost counter sent %d spend batches", len(got))
	}

	// Hide and why belong to the viewer served: another account's id is not found, so is a forged one.
	for _, path := range []string{"/hide", "/why"} {
		method := "POST"
		if path == "/why" {
			method = "GET"
		}
		if r := a.call(t, other, method, "/ads/serves/"+card.ServeID+path, nil); r.Status != 404 {
			t.Fatalf("%s as another account: %d %s", path, r.Status, r.Raw)
		}
		if r := a.call(t, v, method, "/ads/serves/forged"+path, nil); r.Status != 404 {
			t.Fatalf("%s with a forged id: %d", path, r.Status)
		}
	}
}

// viewerOf returns the account a serve id was issued to.
func (a *adsEnv) viewerOf(t *testing.T, serveID string) *service.Principal {
	t.Helper()
	sv, err := a.s.Ads.Serve.Parse(serveID)
	if err != nil {
		t.Fatal(err)
	}
	var p *service.Principal
	a.system(t, func(ctx context.Context, tx pgx.Tx) (err error) {
		p, err = loadPrincipal(ctx, tx, sv.ViewerID)
		return err
	})
	return p
}

func (a *adsEnv) expiredServe(t *testing.T, campaignID string, viewer *service.Principal) string {
	t.Helper()
	token, _ := a.s.Ads.Serve.Issue(campaignID, viewer.AccountID, "feed", time.Hour, time.Now().Add(-3*time.Hour))
	return token
}

// TestAdsServeCountAndFlushOnRedis is the serving path end to end on a real
// Redis: TEST_REDIS_ADDR=host:port.
func TestAdsServeCountAndFlushOnRedis(t *testing.T) {
	addr := os.Getenv("TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("TEST_REDIS_ADDR is not set")
	}
	a := adsSetup(t)
	client := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { _ = client.Close() })
	prefix := testredis.Prefix(t, client)
	a.s.Ads.Counters = ads.NewRedis(client, prefix)
	d := a.designer(t)
	post := a.post(t, d, "Redis look")
	id := a.running(t, d, campaignBody(post, map[string]any{"frequency_cap_per_day": 1}))
	v := a.viewer(t)
	got := a.slot(t, v, "feed", 5)
	if len(got) != 1 {
		t.Fatalf("not served: %v", got)
	}
	if len(a.slot(t, v, "feed", 5)) != 0 {
		t.Fatalf("frequency cap of 1 not held in Redis")
	}
	now := time.Now().UTC().Format(time.RFC3339)
	for i := 0; i < 3; i++ {
		a.must(t, a.call(t, v, "POST", "/ads/events", map[string]any{"events": []map[string]any{{"serve_id": got[0].ServeID, "kind": "impression", "at": now}}}), 204)
	}
	if n, err := a.s.FlushAdCounters(context.Background()); err != nil || n != 1 {
		t.Fatalf("flush: %d %v", n, err)
	}
	var imp int64
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT impressions FROM ad_rollup WHERE campaign_id = $1`, id).Scan(&imp)
	})
	if imp != 1 {
		t.Fatalf("%d impressions from three reports of one serve, want 1", imp)
	}
}

// TestAdsLostRedisServesNothingAndBillsNothing: with the counters unreachable
// no ad is served, the events reported meanwhile and the flush count nothing, and
// nothing is billed; when they return the same serve counts once.
func TestAdsLostRedisServesNothingAndBillsNothing(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Ankara cape")
	id := a.running(t, d, campaignBody(post, nil))
	v := a.viewer(t)
	card := a.slot(t, v, "feed", 5)[0]
	imp := map[string]any{"serve_id": card.ServeID, "kind": "impression", "at": time.Now().UTC().Format(time.RFC3339)}
	send := func() {
		t.Helper()
		a.must(t, a.call(t, v, "POST", "/ads/events", map[string]any{"events": []map[string]any{imp}}), 204)
	}

	a.counters.Down = true
	if got := a.slot(t, a.viewer(t), "feed", 10); len(got) != 0 {
		t.Fatalf("served with Redis lost: %+v", got)
	}
	send()
	if n, err := a.s.FlushAdCounters(context.Background()); n != 0 || err == nil {
		t.Fatalf("flush with Redis lost: %d %v", n, err)
	}
	a.counters.Down = false
	if n, err := a.s.FlushAdCounters(context.Background()); n != 0 || err != nil {
		t.Fatalf("flush after Redis came back: %d %v", n, err)
	}
	if rows := a.count(t, `SELECT count(*) FROM ad_rollup WHERE campaign_id = $1 AND impressions > 0`, id); rows != 0 {
		t.Fatalf("%d rollups counted while Redis was lost", rows)
	}
	if _, spent, _, _, _ := a.campaignRow(t, id); spent != 0 {
		t.Fatalf("spent %d while Redis was lost", spent)
	}
	if got := a.outbox(t, kafka.EventAdsSpendBatch); len(got) != 0 {
		t.Fatalf("%d spend batches while Redis was lost", len(got))
	}

	// Back up: the same serve counts once, however often it is reported.
	send()
	send()
	if n, err := a.s.FlushAdCounters(context.Background()); n != 1 || err != nil {
		t.Fatalf("flush: %d %v", n, err)
	}
	if got := a.outbox(t, kafka.EventAdsSpendBatch); len(got) != 1 || got[0]["impressions"].(map[string]any)["feed"].(float64) != 1 {
		t.Fatalf("spend batches: %v", got)
	}
}
