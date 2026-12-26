package service_test

import (
	"context"
	"encoding/json"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func fillID(path, id string) string { return strings.Replace(path, "{id}", id, 1) }

type route struct {
	method, path string
	body         any
}

func TestAdsEveryRouteRefusesTheWrongPerson(t *testing.T) {
	a := adsSetup(t)
	owner := a.designer(t)
	post := a.post(t, owner, "Boubou")
	draft := a.create(t, owner, campaignBody(post, nil))
	live := a.running(t, owner, campaignBody(post, map[string]any{"name": "Live"}))
	liveCreative := a.creativeOf(t, live)

	rival := a.designer(t)
	shopper := a.viewer(t)
	minor := a.person(t, "13_17", true)
	noBand := a.person(t, "", true)
	staff := a.person(t, "18_plus", false)
	a.sql(t, `UPDATE account SET is_staff = true WHERE id = $1`, staff.AccountID)
	staff = a.refresh(t, staff)

	window := map[string]any{"starts_at": time.Now().Add(2 * time.Hour).UTC().Format(time.RFC3339), "ends_at": time.Now().Add(72 * time.Hour).UTC().Format(time.RFC3339)}
	managerRoutes := []route{
		{"GET", "/ads/rate-card", nil},
		{"POST", "/ads/estimate", map[string]any{"placements": []string{"feed"}, "audience": map[string]any{"kind": "everyone"}, "budget_minor": 5000000, "currency": "NGN", "starts_at": window["starts_at"], "ends_at": window["ends_at"]}},
		{"POST", "/ads/audience-size", map[string]any{"audience": map[string]any{"kind": "everyone"}}},
		{"POST", "/ads/campaigns", campaignBody(post, nil)},
		{"GET", "/ads/campaigns", nil},
		{"GET", "/ads/receipts", nil},
	}
	campaignRoutes := []route{
		{"GET", "/ads/campaigns/{id}", nil},
		{"PATCH", "/ads/campaigns/{id}", map[string]any{"name": "Taken"}},
		{"DELETE", "/ads/campaigns/{id}", nil},
		{"POST", "/ads/campaigns/{id}/submit", nil},
		{"POST", "/ads/campaigns/{id}/pay", nil},
		{"POST", "/ads/campaigns/{id}/verify-payment", map[string]any{"reference": "adc_whatever"}},
		{"POST", "/ads/campaigns/{id}/pause", nil},
		{"POST", "/ads/campaigns/{id}/appeal", nil},
		{"POST", "/ads/campaigns/{id}/resume", nil},
		{"POST", "/ads/campaigns/{id}/end", nil},
		{"POST", "/ads/campaigns/{id}/cancel", nil},
		{"GET", "/ads/campaigns/{id}/report", nil},
	}
	all := append(append([]route{}, managerRoutes...), campaignRoutes...)

	// Without a session nothing answers.
	for _, r := range all {
		if got := a.call(t, nil, r.method, fillID(r.path, live), r.body); got.Status != http.StatusUnauthorized {
			t.Fatalf("%s %s without a session: %d", r.method, r.path, got.Status)
		}
	}
	// A shopper, a minor and a designer with no age band are told why, on every manager route.
	forbidden := func(name string, got adReply, reason string) {
		t.Helper()
		if got.Status != http.StatusForbidden || got.errCode() != "forbidden" || got.str("error", "details", "reason") != reason {
			t.Fatalf("%s: %d %s, want 403 %s", name, got.Status, got.Raw, reason)
		}
	}
	for _, r := range all {
		forbidden("shopper "+r.method+" "+r.path, a.call(t, shopper, r.method, fillID(r.path, live), r.body), "designer_required")
		forbidden("minor "+r.method+" "+r.path, a.call(t, minor, r.method, fillID(r.path, live), r.body), "age_band")
		forbidden("no band "+r.method+" "+r.path, a.call(t, noBand, r.method, fillID(r.path, live), r.body), "age_band")
	}
	// Another designer finds nothing on someone else's campaign: 404 (never 403), and nothing changes.
	for _, r := range campaignRoutes {
		for _, id := range []string{draft, live, "00000000-0000-4000-8000-000000000000", "not-a-uuid"} {
			if got := a.call(t, rival, r.method, fillID(r.path, id), r.body); got.Status != http.StatusNotFound {
				t.Fatalf("%s %s on %s as a rival: %d %s", r.method, r.path, id, got.Status, got.Raw)
			}
		}
	}
	if st, _, _, _, _ := a.campaignRow(t, live); st != "active" {
		t.Fatalf("a rival changed the campaign to %s", st)
	}
	if n := a.count(t, `SELECT count(*) FROM ad_campaign WHERE name = 'Taken'`); n != 0 {
		t.Fatalf("a rival renamed a campaign")
	}
	if got := a.must(t, a.call(t, rival, "GET", "/ads/campaigns", nil), 200); len(got.Body["items"].([]any)) != 0 {
		t.Fatalf("a rival lists %s", got.Raw)
	}
	// A rival cannot put an owner's post or upload into their own campaign.
	if got := a.call(t, rival, "POST", "/ads/campaigns", campaignBody(post, nil)); got.Status != 422 {
		t.Fatalf("a rival promoted the owner's post: %d %s", got.Status, got.Raw)
	}
	// Receipts of another designer: not listed, not readable.
	paid := a.approved(t, owner, campaignBody(post, map[string]any{"name": "Paid"}))
	ref, amount, cur := a.pay(t, owner, paid)
	a.commerceSettles(t, paid, ref, int64(amount), cur)
	rs := a.must(t, a.call(t, owner, "GET", "/ads/receipts", nil), 200)
	rid := ""
	for _, it := range rs.Body["items"].([]any) {
		if m := it.(map[string]any); m["campaign_id"] == paid {
			rid = m["id"].(string)
		}
	}
	if len(rs.Body["items"].([]any)) != 2 || rid == "" {
		t.Fatalf("owner receipts: %s", rs.Raw)
	}
	if got := a.must(t, a.call(t, rival, "GET", "/ads/receipts", nil), 200); len(got.Body["items"].([]any)) != 0 {
		t.Fatalf("a rival lists receipts: %s", got.Raw)
	}
	if got := a.call(t, rival, "GET", "/ads/receipts/"+rid, nil); got.Status != 404 {
		t.Fatalf("a rival reads a receipt: %d", got.Status)
	}
	// The staff decision is for staff only, even for the designer who owns the ad.
	decide := map[string]any{"outcome": "approve"}
	for name, p := range map[string]*service.Principal{"owner": owner, "shopper": shopper, "rival": rival} {
		if got := a.call(t, p, "POST", "/moderation/ads/"+liveCreative+"/decision", decide); got.Status != 403 {
			t.Fatalf("%s deciding an ad: %d %s", name, got.Status, got.Raw)
		}
	}
	if got := a.call(t, nil, "POST", "/moderation/ads/"+liveCreative+"/decision", decide); got.Status != 401 {
		t.Fatalf("decision without a session: %d", got.Status)
	}
	if got := a.call(t, staff, "POST", "/moderation/ads/not-a-uuid/decision", decide); got.Status != 404 {
		t.Fatalf("decision on a bad id: %d", got.Status)
	}
	if got := a.call(t, staff, "GET", "/ads/serves/nothing/why", nil); got.Status != 404 {
		t.Fatalf("why with a made-up id: %d", got.Status)
	}
}

func TestAdsLiveCampaignEditsAndTopUps(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Dashiki", "dashiki")
	id := a.running(t, d, campaignBody(post, map[string]any{"frequency_cap_per_day": 2}))
	patch := func(body map[string]any) adReply { return a.call(t, d, "PATCH", "/ads/campaigns/"+id, body) }
	endsAt := func() (e time.Time) {
		a.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT ends_at FROM ad_campaign WHERE id = $1`, id).Scan(&e)
		})
		return
	}
	reviews := func() int64 {
		return a.count(t, `SELECT count(*) FROM ad_review WHERE creative_id = $1`, a.creativeOf(t, id))
	}

	// A name, a lower frequency, a later end: no review, delivery goes on.
	r := a.must(t, patch(map[string]any{"name": "Renamed", "frequency_cap_per_day": 1}), 200)
	if r.str("status") != "active" || r.str("name") != "Renamed" || r.num("frequency_cap_per_day") != 1 {
		t.Fatalf("name: %s", r.Raw)
	}
	if got := patch(map[string]any{"frequency_cap_per_day": 2}); got.Status != 422 {
		t.Fatalf("raising the frequency cap: %d %s", got.Status, got.Raw)
	}
	r = a.must(t, patch(map[string]any{"ends_at": endsAt().Add(24 * time.Hour).UTC().Format(time.RFC3339)}), 200)
	if r.str("status") != "active" {
		t.Fatalf("ends_at: %s", r.Raw)
	}
	for name, body := range map[string]map[string]any{
		"an earlier end":   {"ends_at": time.Now().Add(time.Hour).UTC().Format(time.RFC3339)},
		"another start":    {"starts_at": time.Now().Add(-5 * time.Hour).UTC().Format(time.RFC3339)},
		"other placements": {"placements": []string{"story"}},
		"a lower budget":   {"budget_minor": 100},
	} {
		if got := patch(body); got.Status < 400 {
			t.Fatalf("%s was accepted: %s", name, got.Raw)
		}
	}
	if reviews() != 1 {
		t.Fatalf("a name or end-date edit re-entered review")
	}
	if len(a.slot(t, a.viewer(t), "feed", 5)) != 1 {
		t.Fatalf("delivery stopped on a name edit")
	}

	// An audience edit pauses delivery and the creative re-enters review. Policy away: it waits, paused.
	a.policy.down = true
	r = a.must(t, patch(map[string]any{"audience": map[string]any{"kind": "interests", "style_tags": []string{"dashiki"}}}), 200)
	if r.str("status") != "paused" || r.str("paused_reason") != "edit_in_review" || r.str("creative", "review_state") != "pending" {
		t.Fatalf("edit awaiting review: %s", r.Raw)
	}
	if len(a.slot(t, a.viewer(t), "feed", 5)) != 0 {
		t.Fatalf("a campaign awaiting review of an edit kept serving")
	}
	if got := a.call(t, d, "POST", "/ads/campaigns/"+id+"/resume", nil); got.Status != 409 || got.errCode() != "campaign_not_editable" {
		t.Fatalf("resume while an edit awaits review: %d %s", got.Status, got.Raw)
	}
	// ads_schedule asks the policy again; with it back the edit is approved and delivery resumes by itself.
	a.sql(t, `UPDATE ad_campaign SET updated_at = now() - interval '5 minutes' WHERE id = $1`, id)
	a.policy.down = false
	counts, err := a.s.AdsSchedule(context.Background())
	if err != nil || counts["reviewed"] != 1 {
		t.Fatalf("schedule: %v %v", counts, err)
	}
	r = a.must(t, a.call(t, d, "GET", "/ads/campaigns/"+id, nil), 200)
	if r.str("status") != "active" || r.str("creative", "review_state") != "approved" || r.Body["paused_reason"] != nil {
		t.Fatalf("approved edit: %s", r.Raw)
	}
	if reviews() != 2 {
		t.Fatalf("%d review rows, want 2", reviews())
	}

	// A refused edit leaves it paused with the reason; only a new edit can bring it back, and staff-paused ads cannot be edited.
	photo := a.adMedia(t, d, "ad_creative", 0)
	r = a.must(t, patch(map[string]any{"creative": map[string]any{"kind": "story_ad", "media_id": photo, "headline": "Guaranteed fit", "cta": "view_look"}}), 200)
	if r.str("status") != "paused" || r.str("creative", "review_state") != "rejected" || r.str("creative", "rejection_reason") != "misleading" {
		t.Fatalf("refused edit: %s", r.Raw)
	}
	if got := a.call(t, d, "POST", "/ads/campaigns/"+id+"/resume", nil); got.Status != 409 {
		t.Fatalf("resume after a refused edit: %d", got.Status)
	}
	r = a.must(t, patch(map[string]any{"creative": map[string]any{"kind": "story_ad", "media_id": photo, "headline": "New season", "cta": "view_look"}}), 200)
	if r.str("status") != "active" || r.str("creative", "review_state") != "approved" {
		t.Fatalf("second edit: %s", r.Raw)
	}
	a.sql(t, `UPDATE ad_campaign SET status = 'paused', paused_reason = 'staff' WHERE id = $1`, id)
	if got := patch(map[string]any{"audience": map[string]any{"kind": "everyone"}}); got.Status != 409 {
		t.Fatalf("editing a staff-paused campaign: %d %s", got.Status, got.Raw)
	}
	if got := a.call(t, d, "POST", "/ads/campaigns/"+id+"/resume", nil); got.Status != 409 {
		t.Fatalf("an advertiser resumed a staff pause: %d", got.Status)
	}
	a.sql(t, `UPDATE ad_campaign SET status = 'active', paused_reason = NULL WHERE id = $1`, id)

	// Pause and resume by the advertiser.
	r = a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pause", nil), 200)
	if r.str("status") != "paused" || r.str("paused_reason") != "advertiser" {
		t.Fatalf("pause: %s", r.Raw)
	}
	if got := a.call(t, d, "POST", "/ads/campaigns/"+id+"/pause", nil); got.Status != 409 {
		t.Fatalf("pausing twice: %d", got.Status)
	}
	r = a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/resume", nil), 200)
	if r.str("status") != "active" {
		t.Fatalf("resume: %s", r.Raw)
	}

	// A higher budget waits for its top-up charge: delivery never spends money that is not paid.
	r = a.must(t, patch(map[string]any{"budget_minor": 8000000}), 200)
	if r.num("budget_minor") != 5000000 || r.num("pending_budget_minor") != 8000000 || r.str("status") != "active" {
		t.Fatalf("raised budget: %s", r.Raw)
	}
	co := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil), 200)
	if co.num("checkout", "amount_minor") != 3225000 || co.num("checkout", "budget_minor") != 3000000 || co.str("checkout", "currency") != "NGN" {
		t.Fatalf("top-up checkout: %s", co.Raw)
	}
	var kind string
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT kind FROM ad_charge WHERE reference = $1`, co.str("checkout", "reference")).Scan(&kind)
	})
	if kind != "top_up" {
		t.Fatalf("charge kind %s, want top_up", kind)
	}
	// The whole budget is used first, then the top-up settles and commerce says active again.
	a.commerceState(t, id, "budget_used", "NGN", 5000000, 0, time.Now().Add(time.Second))
	if st, spent, _, _, _ := a.campaignRow(t, id); st != "budget_used" || spent != 5000000 {
		t.Fatalf("budget used: %s %d", st, spent)
	}
	if n := a.count(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'ad_budget_used'`, d.AccountID); n != 1 {
		t.Fatalf("%d budget-used notifications, want 1", n)
	}
	a.commerceSettles(t, id, co.str("checkout", "reference"), 3000000, "NGN")
	st, _, budget, _, _ := a.campaignRow(t, id)
	if budget != 8000000 || st != "budget_used" {
		t.Fatalf("after the top-up settled: %s budget %d", st, budget)
	}
	a.commerceState(t, id, "active", "NGN", 5000000, 0, time.Now().Add(2*time.Second))
	if st, _, _, cs, _ := a.campaignRow(t, id); st != "active" || cs != "active" {
		t.Fatalf("after commerce said active: %s %s", st, cs)
	}
	if n := a.count(t, `SELECT count(*) FROM ad_receipt WHERE campaign_id = $1`, id); n != 2 {
		t.Fatalf("%d receipts, want 2", n)
	}
	// An older state message arriving late changes nothing.
	a.commerceState(t, id, "budget_used", "NGN", 5000000, 0, time.Now().Add(-time.Hour))
	if st, _, _, cs, _ := a.campaignRow(t, id); st != "active" || cs != "active" {
		t.Fatalf("a stale state moved the campaign: %s %s", st, cs)
	}
}

func TestARedeliveredSpendBatchDoesNotCloseATopUpAgain(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Redelivered")
	id := a.running(t, d, campaignBody(post, map[string]any{"budget_minor": 3000000}))
	var batch string
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO ad_spend_batch (campaign_id, impressions_feed, impressions_story, created_at)
			VALUES ($1, 1, 0, now()) RETURNING id`, id).Scan(&batch)
	})
	a.batchState(t, id, batch, "budget_used", "NGN", 3000000, 0)
	if st, _, _, cs, _ := a.campaignRow(t, id); st != "budget_used" || cs != "budget_used" {
		t.Fatalf("after the batch used the budget: %s %s", st, cs)
	}
	// A held copy of that batch's state (commerce read it later, so its as_of is later) is applied:
	// the hold sweep may remove it. One for a batch common never took is spent too; a newer plain state is not.
	heldState := func(batchID string, asOf time.Time) []byte {
		data := map[string]any{"campaign_id": id, "state": "budget_used", "as_of": asOf.UTC().Format(time.RFC3339Nano),
			"spent": map[string]any{"total": map[string]any{"amount": 3000000, "currency": "NGN"}, "feed": 3000000, "story": 0}}
		if batchID != "" {
			data["batch_id"] = batchID
		}
		raw, err := json.Marshal(map[string]any{"type": kafka.EventAdsCampaignState, "data": data})
		if err != nil {
			t.Fatal(err)
		}
		return raw
	}
	for name, c := range map[string]struct {
		env  []byte
		want bool
	}{
		"the applied batch, read later": {heldState(batch, time.Now().Add(time.Minute)), true},
		"an unknown batch":              {heldState(newUUID(), time.Now()), true},
		"a newer state not yet applied": {heldState("", time.Now().Add(time.Hour)), false},
		// A forged one naming no real campaign is spent at once, batch or not, never an error for 7 days.
		"a campaign that is no uuid, with a batch": {[]byte(`{"type":"` + kafka.EventAdsCampaignState +
			`","data":{"campaign_id":"x","state":"active","as_of":"2026-12-26T00:00:00Z","batch_id":"` + newUUID() + `"}}`), true},
	} {
		if applied, err := a.s.HeldMoneyApplied(context.Background(), c.env); err != nil || applied != c.want {
			t.Fatalf("%s: applied=%v err=%v; want %v", name, applied, err, c.want)
		}
	}
	// A top-up's charge says active again, after the batch was taken.
	a.commerceState(t, id, "active", "NGN", 3000000, 0, time.Now())
	if st, _, _, cs, _ := a.campaignRow(t, id); st != "active" || cs != "active" {
		t.Fatalf("after the top-up: %s %s", st, cs)
	}
	// The same batch, delivered again and read by commerce only now, is older than the top-up.
	a.batchState(t, id, batch, "budget_used", "NGN", 3000000, 0)
	if st, _, _, cs, _ := a.campaignRow(t, id); st != "active" || cs != "active" {
		t.Fatalf("a redelivered spend batch closed the topped-up campaign: %s %s", st, cs)
	}
	// A state for a batch common never took is ignored.
	a.batchState(t, id, newUUID(), "budget_used", "NGN", 3000000, 0)
	if st, _, _, _, _ := a.campaignRow(t, id); st != "active" {
		t.Fatalf("an unknown batch moved the campaign: %s", st)
	}
}

func TestAdsSpendNeverPassesTheBudgetAndReplaysChangeNothing(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Wrapper")
	id := a.running(t, d, campaignBody(post, map[string]any{"placements": []string{"feed", "story"}, "budget_minor": 3000000,
		"creative": map[string]any{"kind": "story_ad", "media_id": a.adMedia(t, d, "ad_creative", 0), "headline": "Both", "cta": "view_look"}}))
	at := time.Now()
	// Cumulative state messages: a replay or a duplicate adds nothing.
	a.commerceState(t, id, "active", "NGN", 1000000, 500000, at.Add(time.Second))
	a.commerceState(t, id, "active", "NGN", 1000000, 500000, at.Add(time.Second))
	a.commerceState(t, id, "active", "NGN", 1000000, 500000, at.Add(2*time.Second))
	_, spent, _, _, _ := a.campaignRow(t, id)
	if spent != 1500000 {
		t.Fatalf("spent %d after replays, want 1500000", spent)
	}
	// A late, older state with smaller totals changes nothing either.
	a.commerceState(t, id, "active", "NGN", 100000, 0, at)
	if _, spent, _, _, _ := a.campaignRow(t, id); spent != 1500000 {
		t.Fatalf("spent %d after a stale state, want 1500000", spent)
	}
	var feed, story, rows int64
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT coalesce(sum(spend_minor) FILTER (WHERE placement = 'feed'), 0), coalesce(sum(spend_minor) FILTER (WHERE placement = 'story'), 0), count(*) FROM ad_rollup WHERE campaign_id = $1`, id).Scan(&feed, &story, &rows)
	})
	if feed != 1000000 || story != 500000 {
		t.Fatalf("rollup spend %d / %d, want 1000000 / 500000", feed, story)
	}
	// A total past the budget is capped at the budget, and the state ends it.
	a.commerceState(t, id, "budget_used", "NGN", 2500000, 1000000, at.Add(3*time.Second))
	st, spent, budget, _, _ := a.campaignRow(t, id)
	if spent != budget || st != "budget_used" {
		t.Fatalf("spent %d of %d, status %s: spend passed the budget", spent, budget, st)
	}
	// spent_minor equals the rollups' sum up to the cap.
	var sum int64
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT sum(spend_minor) FROM ad_rollup WHERE campaign_id = $1`, id).Scan(&sum)
	})
	if sum < spent {
		t.Fatalf("rollup spend %d is under spent_minor %d", sum, spent)
	}
	// A state for an unpaid campaign is ignored, one for an unknown campaign is no error.
	unpaid := a.approved(t, d, campaignBody(post, map[string]any{"name": "Unpaid"}))
	a.commerceState(t, unpaid, "active", "NGN", 0, 0, time.Now())
	if _, _, _, cs, _ := a.campaignRow(t, unpaid); cs != "none" {
		t.Fatalf("an unpaid campaign took commerce state %s", cs)
	}
	a.commerceState(t, newUUID(), "active", "NGN", 0, 0, time.Now())
	// Spend batches are cumulative durable totals: one per growth, the replay of a flush sends none.
	a.sql(t, `INSERT INTO ad_rollup (campaign_id, day, placement, impressions) VALUES ($1, (now() AT TIME ZONE 'UTC')::date, 'feed', 400000)
		ON CONFLICT (campaign_id, day, placement) DO UPDATE SET impressions = 400000`, id)
	if n, err := a.s.FlushAdCounters(context.Background()); err != nil || n != 0 {
		t.Fatalf("flush with no counts: %d %v", n, err)
	}
	if got := a.outbox(t, kafka.EventAdsSpendBatch); len(got) != 0 {
		t.Fatalf("a flush with nothing new sent %d batches", len(got))
	}
}

func TestAdsScheduleStartsEndsAndRefunds(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Sash")
	ctx := context.Background()

	// A paid, scheduled campaign becomes active when its start comes.
	sched := a.approved(t, d, campaignBody(post, map[string]any{"name": "Soon"}))
	ref, amount, cur := a.pay(t, d, sched)
	a.commerceSettles(t, sched, ref, int64(amount), cur)
	if st, _, _, _, _ := a.campaignRow(t, sched); st != "scheduled" {
		t.Fatalf("paid before its start: %s", st)
	}
	a.sql(t, `UPDATE ad_campaign SET starts_at = now() - interval '1 minute', ends_at = now() + interval '2 days' WHERE id = $1`, sched)
	counts, err := a.s.AdsSchedule(ctx)
	if err != nil || counts["started"] != 1 {
		t.Fatalf("schedule: %v %v", counts, err)
	}
	if st, _, _, _, _ := a.campaignRow(t, sched); st != "active" {
		t.Fatalf("status %s, want active", st)
	}

	// One past its end is ended; a paid one asks for its refund once, an unpaid one is cancelled with no refund.
	a.commerceState(t, sched, "active", cur, 1000000, 0, time.Now())
	a.sql(t, `UPDATE ad_campaign SET starts_at = now() - interval '3 days', ends_at = now() - interval '1 minute' WHERE id = $1`, sched)
	unpaid := a.approved(t, d, campaignBody(post, map[string]any{"name": "Unpaid"}))
	a.sql(t, `UPDATE ad_campaign SET starts_at = now() - interval '3 days', ends_at = now() - interval '1 minute' WHERE id = $1`, unpaid)
	if _, err := a.s.AdsSchedule(ctx); err != nil {
		t.Fatal(err)
	}
	if _, err := a.s.AdsSchedule(ctx); err != nil {
		t.Fatal(err)
	}
	if st, _, _, _, asked := a.campaignRow(t, sched); st != "ended" || !asked {
		t.Fatalf("paid past its end: %s refund asked %v", st, asked)
	}
	if st, _, _, _, asked := a.campaignRow(t, unpaid); st != "cancelled" || asked {
		t.Fatalf("unpaid past its end: %s refund asked %v", st, asked)
	}
	asks := a.outbox(t, kafka.EventAdsRefundRequested)
	if len(asks) != 1 || asks[0]["campaign_id"] != sched || asks[0]["reason"] != "ended" {
		t.Fatalf("refund requests: %v", asks)
	}
	if n := a.count(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'ad_ended'`, d.AccountID); n != 2 {
		t.Fatalf("%d ended notifications, want 2", n)
	}

	// The promoted post is deleted: the campaign ends at once and the remainder is refunded.
	doomed := a.post(t, d, "Doomed")
	id := a.running(t, d, campaignBody(doomed, map[string]any{"name": "Doomed"}))
	a.sql(t, `DELETE FROM post WHERE id = $1`, doomed)
	counts, err = a.s.AdsSchedule(ctx)
	if err != nil || counts["post_deleted"] != 1 {
		t.Fatalf("schedule: %v %v", counts, err)
	}
	if st, _, _, _, asked := a.campaignRow(t, id); st != "ended" || !asked {
		t.Fatalf("deleted post: %s refund asked %v", st, asked)
	}
	asks = a.outbox(t, kafka.EventAdsRefundRequested)
	if len(asks) != 1 || asks[0]["reason"] != "post_deleted" {
		t.Fatalf("refund requests: %v", asks)
	}
	// An ended campaign cannot be ended, paused, resumed or cancelled again, and asks for no second refund.
	for _, action := range []string{"end", "pause", "resume", "cancel"} {
		if got := a.call(t, d, "POST", "/ads/campaigns/"+id+"/"+action, nil); got.Status != 409 {
			t.Fatalf("%s on an ended campaign: %d", action, got.Status)
		}
	}
	if len(a.outbox(t, kafka.EventAdsRefundRequested)) != 0 {
		t.Fatalf("a second refund was requested")
	}
}

func TestAdsCancelAndEndDecideTheRefund(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Shawl")

	// An approved campaign nobody paid is cancelled with no refund request.
	unpaid := a.approved(t, d, campaignBody(post, nil))
	r := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+unpaid+"/cancel", nil), 200)
	if r.str("status") != "cancelled" || len(a.outbox(t, kafka.EventAdsRefundRequested)) != 0 {
		t.Fatalf("cancel unpaid: %s", r.Raw)
	}
	// End is not for an approved one; a draft is deleted, not ended or cancelled.
	approved := a.approved(t, d, campaignBody(post, map[string]any{"name": "Approved"}))
	draft := a.create(t, d, campaignBody(post, map[string]any{"name": "Draft"}))
	for _, c := range []struct{ id, action string }{{approved, "end"}, {draft, "end"}, {draft, "cancel"}, {draft, "pause"}} {
		if got := a.call(t, d, "POST", "/ads/campaigns/"+c.id+"/"+c.action, nil); got.Status != 409 {
			t.Fatalf("%s: %d", c.action, got.Status)
		}
	}
	// A paid campaign that has not run is cancelled and its whole payment is asked back.
	paid := a.approved(t, d, campaignBody(post, map[string]any{"name": "Paid"}))
	ref, amount, cur := a.pay(t, d, paid)
	a.commerceSettles(t, paid, ref, int64(amount), cur)
	r = a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+paid+"/cancel", nil), 200)
	asks := a.outbox(t, kafka.EventAdsRefundRequested)
	if r.str("status") != "cancelled" || len(asks) != 1 || asks[0]["reason"] != "cancelled" {
		t.Fatalf("cancel paid: %s / %v", r.Raw, asks)
	}
	// A campaign that has spent cannot be cancelled, only ended.
	ran := a.running(t, d, campaignBody(post, map[string]any{"name": "Ran"}))
	a.commerceState(t, ran, "active", "NGN", 100000, 0, time.Now().Add(time.Second))
	if got := a.call(t, d, "POST", "/ads/campaigns/"+ran+"/cancel", nil); got.Status != 409 {
		t.Fatalf("cancelling a campaign that spent: %d", got.Status)
	}
	// Ending sends the last durable impressions before the refund, in that order.
	a.sql(t, `INSERT INTO ad_rollup (campaign_id, day, placement, impressions) VALUES ($1, (now() AT TIME ZONE 'UTC')::date, 'feed', 40)
		ON CONFLICT (campaign_id, day, placement) DO UPDATE SET impressions = 40`, ran)
	a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+ran+"/end", nil), 200)
	var events []string
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `SELECT event FROM outbox WHERE message_key = $1 AND event LIKE 'apparule.ads.%' ORDER BY id`, ran)
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			var e string
			if err := rows.Scan(&e); err != nil {
				return err
			}
			events = append(events, e)
		}
		return rows.Err()
	})
	if len(events) != 2 || events[0] != kafka.EventAdsSpendBatch || events[1] != kafka.EventAdsRefundRequested {
		t.Fatalf("end sent %v, want the last spend batch then the refund request", events)
	}
}
