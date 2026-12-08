package service_test

import (
	"context"
	"fmt"
	"net/url"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func TestAdsRateCardIsTheSeedPerCurrencyAndDerivesTheRest(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	want := map[string][3]float64{ // feed cpm, story cpm, minimum budget (the dearer placement)
		"NGN": {250000, 300000, 1500000},
		"USD": {200, 240, 1200},
		"GBP": {160, 190, 950},
		"EUR": {190, 230, 1150},
	}
	for cur, w := range want {
		r := a.must(t, a.call(t, d, "GET", "/ads/rate-card?currency="+cur, nil), 200)
		pl := r.Body["placements"].([]any)
		feed, story := pl[0].(map[string]any), pl[1].(map[string]any)
		if feed["cpm_minor"].(float64) != w[0] || story["cpm_minor"].(float64) != w[1] || r.num("min_budget_minor") != w[2] {
			t.Fatalf("%s: %s", cur, r.Raw)
		}
	}
	// GHS is derived from the naira price at the stored rate, rounded up to the pesewa.
	r := a.must(t, a.call(t, d, "GET", "/ads/rate-card?currency=GHS", nil), 200)
	feed := r.Body["placements"].([]any)[0].(map[string]any)["cpm_minor"].(float64)
	if feed != 1786 { // 2,500 NGN / 140 = 17.857 GHS, up to 17.86
		t.Fatalf("GHS feed cpm = %v, want 1786", feed)
	}
	// JPY has no minor unit: 2,500 / 10.3 = 242.7 up to 243.
	r = a.must(t, a.call(t, d, "GET", "/ads/rate-card?currency=JPY", nil), 200)
	if got := r.Body["placements"].([]any)[0].(map[string]any)["cpm_minor"].(float64); got != 243 {
		t.Fatalf("JPY feed cpm = %v, want 243", got)
	}
	// A currency with no rate is refused, and a Stripe-only one is listed unavailable until Stripe has keys.
	if r := a.call(t, d, "GET", "/ads/rate-card?currency=CHF", nil); r.Status != 422 || r.errCode() != "currency_unsupported" {
		t.Fatalf("CHF: %d %s", r.Status, r.Raw)
	}
	providers := map[string]string{}
	available := map[string]bool{}
	for _, c := range r.Body["supported_currencies"].([]any) {
		m := c.(map[string]any)
		providers[m["currency"].(string)] = m["provider"].(string)
		available[m["currency"].(string)] = m["available"].(bool)
	}
	if providers["NGN"] != "paystack" || providers["USD"] != "paystack" || providers["GBP"] != "stripe" || providers["EUR"] != "stripe" {
		t.Fatalf("providers %v", providers)
	}
	if !available["NGN"] || available["GBP"] {
		t.Fatalf("availability %v", available)
	}
}

func TestAdsEstimateNeverNamesAReachUnderAThousand(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	window := map[string]any{"starts_at": time.Now().Add(2 * time.Hour).UTC().Format(time.RFC3339), "ends_at": time.Now().Add(72 * time.Hour).UTC().Format(time.RFC3339)}
	body := func(audience map[string]any, budget int) map[string]any {
		return map[string]any{"placements": []string{"feed"}, "audience": audience, "budget_minor": budget, "currency": "NGN",
			"starts_at": window["starts_at"], "ends_at": window["ends_at"]}
	}
	// Five people in the app: whatever the budget, reach is "Under 1,000".
	r := a.must(t, a.call(t, d, "POST", "/ads/estimate", body(map[string]any{"kind": "everyone"}, 5000000)), 200)
	if r.num("reach", "under") != 1000 || r.Body["reach"].(map[string]any)["low"] != nil {
		t.Fatalf("reach: %s", r.Raw)
	}
	// 50,000 NGN at 2,500 per 1,000 is 20,000 impressions; the band is 25% either way.
	if r.num("impressions", "low") != 15000 || r.num("impressions", "high") != 25000 {
		t.Fatalf("impressions: %s", r.Raw)
	}
	// Enough people: a range, bounded by the audience.
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO account (google_sub, email, username, age_band)
			SELECT 'bulk-' || g, 'bulk' || g || '@example.com', 'bulk' || g, '18_plus' FROM generate_series(1, 20000) g`)
		return err
	})
	r = a.must(t, a.call(t, d, "POST", "/ads/estimate", body(map[string]any{"kind": "everyone"}, 5000000)), 200)
	if r.num("reach", "low") != 7500 || r.num("reach", "high") != 12500 {
		t.Fatalf("reach: %s", r.Raw)
	}
	// Followers: the advertiser has none, so the audience is under 1,000 whatever the budget.
	r = a.must(t, a.call(t, d, "POST", "/ads/estimate", body(map[string]any{"kind": "followers"}, 90000000)), 200)
	if r.num("reach", "under") != 1000 || r.Body["reach"].(map[string]any)["high"] != nil {
		t.Fatalf("followers: %s", r.Raw)
	}
	// An audience of nobody (a region no one is in) is "Under 1,000" at any budget.
	r = a.must(t, a.call(t, d, "POST", "/ads/estimate", body(map[string]any{"kind": "interests", "regions": []map[string]any{{"country": "NZ"}}}, 90000000)), 200)
	if r.num("reach", "under") != 1000 {
		t.Fatalf("empty region: %s", r.Raw)
	}
	// An interests audience with nothing to match is refused.
	if r := a.call(t, d, "POST", "/ads/estimate", body(map[string]any{"kind": "interests"}, 5000000)); r.Status != 422 || r.errCode() != "audience_invalid" {
		t.Fatalf("empty interests: %d %s", r.Status, r.Raw)
	}
}

func TestAdsCampaignCreationValidatesEverythingTheContractNames(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Hand-woven aso oke", "aso-oke")
	other := a.designer(t)
	otherPost := a.post(t, other, "Not yours")

	create := func(over map[string]any) adReply {
		return a.call(t, d, "POST", "/ads/campaigns", campaignBody(post, over))
	}
	expect := func(name string, r adReply, status int, code string) {
		t.Helper()
		if r.Status != status || (code != "" && r.errCode() != code) {
			t.Fatalf("%s: %d %s, want %d %s", name, r.Status, r.Raw, status, code)
		}
	}

	ok := a.must(t, create(nil), 201)
	if ok.str("status") != "draft" || ok.num("remaining_minor") != 5000000 || ok.Body["paid"] != false || ok.str("creative", "review_state") != "pending" {
		t.Fatalf("draft: %s", ok.Raw)
	}
	if ok.num("frequency_cap_per_day") != 3 {
		t.Fatalf("default frequency cap: %s", ok.Raw)
	}

	// Below the price of 5,000 impressions: the minimum is in the campaign's currency.
	r := create(map[string]any{"budget_minor": 1249999})
	expect("below minimum", r, 422, "budget_too_low")
	if r.num("error", "details", "min_budget_minor") != 1250000 {
		t.Fatalf("minimum: %s", r.Raw)
	}
	// The dearer placement sets the minimum when both are chosen.
	r = create(map[string]any{"placements": []string{"feed", "story"}, "budget_minor": 1499999,
		"creative": map[string]any{"kind": "promoted_post", "post_id": post}})
	if r.num("error", "details", "min_budget_minor") != 1500000 {
		t.Fatalf("both placements: %s", r.Raw)
	}
	expect("exactly the minimum", create(map[string]any{"budget_minor": 1250000}), 201, "")
	expect("unsupported currency", create(map[string]any{"currency": "CHF"}), 422, "currency_unsupported")
	expect("lowercase currency is read as the code", create(map[string]any{"currency": "ngn"}), 201, "")
	expect("not a currency at all", create(map[string]any{"currency": "N"}), 422, "currency_unsupported")
	expect("no placements", create(map[string]any{"placements": []string{}}), 422, "validation_failed")
	expect("a placement twice", create(map[string]any{"placements": []string{"feed", "feed"}}), 422, "validation_failed")
	expect("an unknown placement", create(map[string]any{"placements": []string{"explore"}}), 422, "validation_failed")
	expect("past start", create(map[string]any{"starts_at": time.Now().Add(-2 * time.Hour).UTC().Format(time.RFC3339)}), 422, "audience_invalid")
	expect("end before start", create(map[string]any{"ends_at": time.Now().Add(time.Hour).UTC().Format(time.RFC3339)}), 422, "audience_invalid")
	expect("under a day", create(map[string]any{"ends_at": time.Now().Add(10 * time.Hour).UTC().Format(time.RFC3339)}), 422, "audience_invalid")
	expect("over thirty days", create(map[string]any{"ends_at": time.Now().Add(32 * 24 * time.Hour).UTC().Format(time.RFC3339)}), 422, "audience_invalid")
	expect("interests with nothing", create(map[string]any{"audience": map[string]any{"kind": "interests"}}), 422, "audience_invalid")
	expect("an unknown audience", create(map[string]any{"audience": map[string]any{"kind": "lookalike"}}), 422, "audience_invalid")
	expect("a region without a country", create(map[string]any{"audience": map[string]any{"kind": "everyone", "regions": []map[string]any{{"city": "Lagos"}}}}), 422, "audience_invalid")
	expect("daily cap above the budget", create(map[string]any{"daily_cap_minor": 6000000}), 422, "validation_failed")
	expect("frequency cap raised", create(map[string]any{"frequency_cap_per_day": 4}), 422, "validation_failed")
	expect("lowered frequency cap", create(map[string]any{"frequency_cap_per_day": 1, "daily_cap_minor": 1000000}), 201, "")
	expect("someone else's post", create(map[string]any{"creative": map[string]any{"kind": "promoted_post", "post_id": otherPost}}), 422, "validation_failed")
	expect("no such post", create(map[string]any{"creative": map[string]any{"kind": "promoted_post", "post_id": "not-a-uuid"}}), 422, "validation_failed")
	expect("no name", create(map[string]any{"name": " "}), 422, "validation_failed")

	// A story ad: its own ad_creative upload, a video of at most 15 seconds, a headline of at most 40, one call to action.
	photo := a.adMedia(t, d, "ad_creative", 0)
	clip := a.adMedia(t, d, "ad_creative", 14000)
	long := a.adMedia(t, d, "ad_creative", 16000)
	notAd := a.adMedia(t, d, "post_media", 0)
	foreign := a.adMedia(t, other, "ad_creative", 0)
	story := func(media, headline, cta string) map[string]any {
		return map[string]any{"placements": []string{"story"}, "creative": map[string]any{"kind": "story_ad", "media_id": media, "headline": headline, "cta": cta}}
	}
	expect("photo story ad", create(story(photo, "New season", "view_look")), 201, "")
	expect("video story ad of 14 seconds", create(story(clip, "New season", "request_look")), 201, "")
	r = create(story(long, "New season", "view_profile"))
	expect("video over 15 seconds", r, 422, "video_too_long")
	if r.num("error", "details", "max_seconds") != 15 {
		t.Fatalf("max_seconds: %s", r.Raw)
	}
	expect("not an ad upload", create(story(notAd, "New season", "view_look")), 422, "validation_failed")
	expect("someone else's upload", create(story(foreign, "New season", "view_look")), 422, "validation_failed")
	expect("headline over 40", create(story(photo, "This headline is far too long to fit in forty", "view_look")), 422, "validation_failed")
	expect("no headline", create(story(photo, "", "view_look")), 422, "validation_failed")
	expect("no call to action", create(story(photo, "New season", "buy_now")), 422, "validation_failed")

	// Creation is limited to ten a day, counted from the database.
	for i := a.count(t, `SELECT count(*) FROM ad_campaign WHERE account_id = $1`, d.AccountID); i < 10; i++ {
		a.must(t, create(nil), 201)
	}
	if r := create(nil); r.Status != 429 || r.Header.Get("Retry-After") == "" {
		t.Fatalf("eleventh campaign: %d %s", r.Status, r.Raw)
	}
}

func TestAdsCreationHonoursIdempotencyAndListsInPages(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Kente stole")
	body := campaignBody(post, nil)

	first := a.must(t, a.call(t, d, "POST", "/ads/campaigns", body, "Idempotency-Key", "key-1"), 201)
	again := a.must(t, a.call(t, d, "POST", "/ads/campaigns", body, "Idempotency-Key", "key-1"), 201)
	if first.str("id") != again.str("id") {
		t.Fatalf("a replayed key made another campaign: %s / %s", first.Raw, again.Raw)
	}
	if r := a.call(t, d, "POST", "/ads/campaigns", campaignBody(post, map[string]any{"name": "Different"}), "Idempotency-Key", "key-1"); r.Status != 409 || r.errCode() != "idempotency_conflict" {
		t.Fatalf("same key, other payload: %d %s", r.Status, r.Raw)
	}
	if n := a.count(t, `SELECT count(*) FROM ad_campaign WHERE account_id = $1`, d.AccountID); n != 1 {
		t.Fatalf("%d campaigns, want 1", n)
	}
	for i := 0; i < 4; i++ {
		a.create(t, d, campaignBody(post, map[string]any{"name": fmt.Sprintf("Campaign %d", i)}))
	}
	seen := map[string]bool{}
	cursor := ""
	pages := 0
	for {
		r := a.must(t, a.call(t, d, "GET", "/ads/campaigns?limit=2&cursor="+url.QueryEscape(cursor), nil), 200)
		pages++
		for _, it := range r.Body["items"].([]any) {
			id := it.(map[string]any)["id"].(string)
			if seen[id] {
				t.Fatalf("campaign %s on two pages", id)
			}
			seen[id] = true
		}
		next, _ := r.Body["next_cursor"].(string)
		if next == "" {
			break
		}
		cursor = next
	}
	if len(seen) != 5 || pages != 3 {
		t.Fatalf("%d campaigns over %d pages, want 5 over 3", len(seen), pages)
	}
	if r := a.must(t, a.call(t, d, "GET", "/ads/campaigns?status=approved", nil), 200); len(r.Body["items"].([]any)) != 0 {
		t.Fatalf("status filter: %s", r.Raw)
	}
	// Draft edits and deletes.
	id := first.str("id")
	r := a.must(t, a.call(t, d, "PATCH", "/ads/campaigns/"+id, map[string]any{"name": "Renamed", "budget_minor": 7000000, "audience": map[string]any{"kind": "interests", "style_tags": []string{"#Kente", "kente"}}}), 200)
	if r.str("name") != "Renamed" || r.num("budget_minor") != 7000000 || r.str("audience", "kind") != "interests" {
		t.Fatalf("patch: %s", r.Raw)
	}
	if tags := r.Body["audience"].(map[string]any)["style_tags"].([]any); len(tags) != 1 || tags[0] != "kente" {
		t.Fatalf("tags are lower-cased and de-duplicated: %s", r.Raw)
	}
	if r := a.call(t, d, "PATCH", "/ads/campaigns/"+id, map[string]any{"budget_minor": 10}); r.Status != 422 || r.errCode() != "budget_too_low" {
		t.Fatalf("patched below the minimum: %d %s", r.Status, r.Raw)
	}
	a.must(t, a.call(t, d, "DELETE", "/ads/campaigns/"+id, nil), 204)
	if r := a.call(t, d, "GET", "/ads/campaigns/"+id, nil); r.Status != 404 {
		t.Fatalf("deleted draft: %d", r.Status)
	}
}

func TestAdsRateCardDefaultsToTheAdvertisersOwnCurrency(t *testing.T) {
	a := adsSetup(t)
	uk, ghana, nowhere, swiss := a.designer(t), a.designer(t), a.designer(t), a.designer(t)
	a.sql(t, `UPDATE account SET profile_location = '{"city":"Leeds","state":"","country":"GB"}' WHERE id = $1`, uk.AccountID)
	a.sql(t, `UPDATE account SET profile_location = '{"city":"Accra","state":"","country":"Ghana"}' WHERE id = $1`, ghana.AccountID)
	a.sql(t, `UPDATE account SET profile_location = '{"city":"Zurich","state":"","country":"CH"}' WHERE id = $1`, swiss.AccountID)
	for _, c := range []struct {
		who   *service.Principal
		query string
		want  string
	}{
		{uk, "", "GBP"}, {ghana, "", "GHS"}, {uk, "?region=GH", "GBP"},
		{nowhere, "?region=GH", "GHS"}, {nowhere, "?region=gb", "GBP"}, {swiss, "?region=JP", "JPY"},
	} {
		if r := a.must(t, a.call(t, c.who, "GET", "/ads/rate-card"+c.query, nil), 200); r.Body["currency"] != c.want {
			t.Fatalf("default currency%s %v, want %s: %s", c.query, r.Body["currency"], c.want, r.Raw)
		}
	}
	// No priced currency on the profile or for the caller: no currency is
	// assumed and none is refused; the card lists the priced ones to choose.
	for _, c := range []struct {
		who   *service.Principal
		query string
	}{{nowhere, ""}, {swiss, ""}, {nowhere, "?region=CH"}, {nowhere, "?region=ZZ"}, {swiss, "?region=CA"}} {
		r := a.must(t, a.call(t, c.who, "GET", "/ads/rate-card"+c.query, nil), 200)
		if r.Body["currency"] != "" || r.num("min_budget_minor") != 0 {
			t.Fatalf("rate card%s with no currency of its own names one: %s", c.query, r.Raw)
		}
		if pl, ok := r.Body["placements"].([]any); !ok || len(pl) != 0 {
			t.Fatalf("rate card%s with no currency prices placements: %s", c.query, r.Raw)
		}
		listed := map[string]bool{}
		for _, sc := range r.Body["supported_currencies"].([]any) {
			listed[sc.(map[string]any)["currency"].(string)] = true
		}
		for _, want := range []string{"NGN", "USD", "GBP", "EUR", "GHS"} {
			if !listed[want] {
				t.Fatalf("rate card%s leaves %s off the currencies to choose: %s", c.query, want, r.Raw)
			}
		}
		// The advertiser picks one and gets its prices.
		if r := a.must(t, a.call(t, c.who, "GET", "/ads/rate-card?currency=USD", nil), 200); r.Body["currency"] != "USD" || r.num("min_budget_minor") <= 0 {
			t.Fatalf("chosen currency after an empty card: %s", r.Raw)
		}
	}
}
