package service_test

import (
	"context"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

func TestAdsReviewPathsAndWhatMayBePaid(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	staff := a.person(t, "18_plus", false)
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET is_staff = true WHERE id = $1`, staff.AccountID)
		return err
	})
	staff = a.refresh(t, staff)

	post := a.post(t, d, "Tailored agbada")
	if s := a.must(t, a.call(t, d, "GET", "/ads/campaigns", nil), 200); s.Body["items"] == nil {
		t.Fatalf("list: %s", s.Raw)
	}

	// A draft cannot be paid: "waiting for review", and nothing is charged.
	draft := a.create(t, d, campaignBody(post, nil))
	if r := a.call(t, d, "POST", "/ads/campaigns/"+draft+"/pay", nil); r.Status != 409 || r.errCode() != "campaign_not_approved" {
		t.Fatalf("paying a draft: %d %s", r.Status, r.Raw)
	}

	// A clear case is approved at once and its price is frozen.
	r := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+draft+"/submit", nil), 200)
	if r.str("status") != "approved" || r.str("creative", "review_state") != "approved" || r.num("cpm_minor", "feed") != 250000 {
		t.Fatalf("approved: %s", r.Raw)
	}
	if r := a.call(t, d, "POST", "/ads/campaigns/"+draft+"/submit", nil); r.Status != 409 || r.errCode() != "campaign_not_editable" {
		t.Fatalf("submitting twice: %d %s", r.Status, r.Raw)
	}
	// A later rate-card change never moves a frozen price.
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO ad_rate_card (placement, currency, cpm_minor, effective_from) VALUES ('feed', 'NGN', 400000, now() + interval '1 second')`)
		return err
	})
	if r := a.must(t, a.call(t, d, "GET", "/ads/campaigns/"+draft, nil), 200); r.num("cpm_minor", "feed") != 250000 {
		t.Fatalf("frozen price moved: %s", r.Raw)
	}
	if n := a.count(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'ad_review'`, d.AccountID); n != 1 {
		t.Fatalf("%d review notifications, want 1", n)
	}
	// The push says the same line without the prompt.
	var pushed bool
	for _, m := range a.outbox(t, kafka.EventNotificationsCreated) {
		if m["kind"] == "ad_review" && m["account_id"] == d.AccountID {
			pushed = m["push_text"] == strings.TrimSuffix(m["text"].(string), ads.PayToStart) && m["push_text"] != m["text"]
		}
	}
	if !pushed {
		t.Fatal("the approval push still asks to pay")
	}
	// The web is told to pay; a store build that may not sell promotion reads
	// the same note without the prompt.
	web := string(a.must(t, a.call(t, d, "GET", "/notifications", nil), 200).Raw)
	if !strings.Contains(web, "was approved"+ads.PayToStart) {
		t.Fatalf("web notifications: %s", web)
	}
	for _, store := range []string{"app_store", "play"} {
		r := a.must(t, a.call(t, d, "GET", "/notifications", nil, capability.StoreHeader, store), 200)
		if got := string(r.Raw); !strings.Contains(got, `was approved"`) || strings.Contains(got, "Pay") {
			t.Fatalf("%s notifications: %s", store, got)
		}
		if v := r.Header.Values("Vary"); !slices.Contains(v, capability.StoreHeader) {
			t.Fatalf("%s Vary = %q", store, v)
		}
	}

	// A refused creative is rejected with one reason, is never charged, and returns to draft when edited.
	bad := a.create(t, d, campaignBody(post, map[string]any{"name": "Perfect fit"}))
	a.must(t, a.call(t, d, "PATCH", "/ads/campaigns/"+bad, map[string]any{"creative": map[string]any{"kind": "story_ad", "media_id": a.adMedia(t, d, "ad_creative", 0), "headline": "Guaranteed perfect fit", "cta": "view_look"}, "placements": []string{"story"}}), 200)
	r = a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+bad+"/submit", nil), 200)
	if r.str("status") != "rejected" || r.str("creative", "rejection_reason") != "misleading" || r.str("creative", "review_state") != "rejected" {
		t.Fatalf("rejected: %s", r.Raw)
	}
	if r := a.call(t, d, "POST", "/ads/campaigns/"+bad+"/pay", nil); r.Status != 409 || r.errCode() != "campaign_not_approved" {
		t.Fatalf("paying a rejected campaign: %d %s", r.Status, r.Raw)
	}
	if n := a.count(t, `SELECT count(*) FROM ad_charge WHERE campaign_id = $1`, bad); n != 0 {
		t.Fatalf("%d charges on a rejected creative", n)
	}
	r = a.must(t, a.call(t, d, "PATCH", "/ads/campaigns/"+bad, map[string]any{"creative": map[string]any{"kind": "story_ad", "media_id": a.adMedia(t, d, "ad_creative", 0), "headline": "New season", "cta": "view_look"}}), 200)
	if r.str("status") != "draft" || r.str("creative", "review_state") != "pending" || r.Body["creative"].(map[string]any)["rejection_reason"] != nil {
		t.Fatalf("edit returns a rejected campaign to draft: %s", r.Raw)
	}
	a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+bad+"/submit", nil), 200)

	// An unsure case waits for staff; a staff decision settles it and the open report.
	unsure := a.create(t, d, campaignBody(post, map[string]any{"name": "Maybe", "creative": map[string]any{"kind": "story_ad", "media_id": a.adMedia(t, d, "ad_creative", 0), "headline": "Maybe the best", "cta": "view_look"}, "placements": []string{"story"}, "budget_minor": 2000000}))
	r = a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+unsure+"/submit", nil), 200)
	if r.str("status") != "in_review" {
		t.Fatalf("unsure: %s", r.Raw)
	}
	creative := a.creativeOf(t, unsure)
	if n := a.count(t, `SELECT count(*) FROM report WHERE subject_kind = 'ad' AND subject_id = $1 AND source = 'system' AND status = 'open' AND reporter_id IS NULL`, creative); n != 1 {
		t.Fatalf("%d system reports, want 1", n)
	}
	if r := a.call(t, d, "PATCH", "/ads/campaigns/"+unsure, map[string]any{"name": "x", "budget_minor": 9000000}); r.Status != 409 || r.errCode() != "campaign_not_editable" {
		t.Fatalf("editing a campaign in review: %d %s", r.Status, r.Raw)
	}
	if r := a.call(t, d, "POST", "/moderation/ads/"+creative+"/decision", map[string]any{"outcome": "approve"}); r.Status != 403 {
		t.Fatalf("a designer deciding: %d %s", r.Status, r.Raw)
	}
	if r := a.call(t, staff, "POST", "/moderation/ads/"+creative+"/decision", map[string]any{"outcome": "reject"}); r.Status != 422 {
		t.Fatalf("a rejection without a reason: %d %s", r.Status, r.Raw)
	}
	r = a.must(t, a.call(t, staff, "POST", "/moderation/ads/"+creative+"/decision", map[string]any{"outcome": "approve"}), 200)
	if r.str("status") != "approved" || r.num("cpm_minor", "story") != 300000 {
		t.Fatalf("staff approval: %s", r.Raw)
	}
	if n := a.count(t, `SELECT count(*) FROM report WHERE subject_kind = 'ad' AND subject_id = $1 AND status = 'open'`, creative); n != 0 {
		t.Fatalf("report left open after a decision")
	}
	if r := a.call(t, staff, "POST", "/moderation/ads/"+creative+"/decision", map[string]any{"outcome": "approve"}); r.Status != 409 {
		t.Fatalf("deciding twice: %d %s", r.Status, r.Raw)
	}
	if n := a.count(t, `SELECT count(*) FROM ad_review WHERE creative_id = $1 AND decided_by = $2`, creative, staff.AccountID); n != 1 {
		t.Fatalf("staff review row missing")
	}

	rej := a.create(t, d, campaignBody(post, map[string]any{"name": "Maybe two", "creative": map[string]any{"kind": "story_ad", "media_id": a.adMedia(t, d, "ad_creative", 0), "headline": "Maybe again", "cta": "view_profile"}, "placements": []string{"story"}, "budget_minor": 2000000}))
	a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+rej+"/submit", nil), 200)
	r = a.must(t, a.call(t, staff, "POST", "/moderation/ads/"+a.creativeOf(t, rej)+"/decision", map[string]any{"outcome": "reject", "reason": "low_quality"}), 200)
	if r.str("status") != "rejected" || r.str("creative", "rejection_reason") != "low_quality" {
		t.Fatalf("staff rejection: %s", r.Raw)
	}

	// Unreachable moderation is a 503 on submit, never an approval, and the draft stays a draft.
	a.policy.down = true
	down := a.create(t, d, campaignBody(post, map[string]any{"name": "Down"}))
	if r := a.call(t, d, "POST", "/ads/campaigns/"+down+"/submit", nil); r.Status != 503 || r.errCode() != "moderation_unavailable" {
		t.Fatalf("policy down: %d %s", r.Status, r.Raw)
	}
	if st, _, _, _, _ := a.campaignRow(t, down); st != "draft" {
		t.Fatalf("status %s after a failed review, want draft", st)
	}
	a.policy.down = false
	a.s.Ads.Policy = nil
	if r := a.call(t, d, "POST", "/ads/campaigns/"+down+"/submit", nil); r.Status != 503 {
		t.Fatalf("no policy configured: %d %s", r.Status, r.Raw)
	}
	a.s.Ads.Policy = a.policy

	// A start less than an hour away cannot be submitted.
	soon := a.create(t, d, campaignBody(post, map[string]any{"name": "Soon", "starts_at": time.Now().Add(20 * time.Minute).UTC().Format(time.RFC3339)}))
	if r := a.call(t, d, "POST", "/ads/campaigns/"+soon+"/submit", nil); r.Status != 422 || r.errCode() != "audience_invalid" {
		t.Fatalf("start in 20 minutes: %d %s", r.Status, r.Raw)
	}
	// The promoted post's caption is read by the policy too.
	caption := a.post(t, d, "Guaranteed to fit everyone")
	cap := a.create(t, d, campaignBody(caption, map[string]any{"name": "Caption"}))
	if r := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+cap+"/submit", nil), 200); r.str("status") != "rejected" {
		t.Fatalf("caption claim: %s", r.Raw)
	}
}

func (a *adsEnv) creativeOf(t *testing.T, campaignID string) (id string) {
	t.Helper()
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT id FROM ad_creative WHERE campaign_id = $1`, campaignID).Scan(&id)
	})
	return
}

func TestAdsPaymentRoutesByCurrencyAndSettlesOnlyWhatMatches(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Ankara two-piece")

	id := a.approved(t, d, campaignBody(post, nil))
	// A pending checkout is idempotent per key and new per attempt otherwise.
	// A store build whose store may not sell promotion opens no checkout and
	// leaves nothing to settle.
	for _, store := range []string{"app_store", "play"} {
		r := a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil, "Idempotency-Key", "pay-"+store, capability.StoreHeader, store)
		if r.Status != 503 || r.errCode() != "capability_unavailable" || r.str("error", "details", "capability") != "buy_promotion" {
			t.Fatalf("%s pay: %d %s", store, r.Status, r.Raw)
		}
	}
	if n := a.count(t, `SELECT count(*) FROM ad_charge WHERE campaign_id = $1`, id); n != 0 {
		t.Fatalf("%d charges after store builds asked to pay", n)
	}
	r1 := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil, "Idempotency-Key", "pay-1"), 200)
	r2 := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil, "Idempotency-Key", "pay-1"), 200)
	if r1.str("checkout", "reference") != r2.str("checkout", "reference") || r1.str("checkout", "reference")[:4] != "adc_" {
		t.Fatalf("checkout: %s / %s", r1.Raw, r2.Raw)
	}
	if r1.str("checkout", "provider") != "paystack" || r1.num("checkout", "amount_minor") != 5375000 || r1.num("checkout", "budget_minor") != 5000000 ||
		r1.num("checkout", "vat", "amount_minor") != 375000 || r1.num("checkout", "vat", "rate_bps") != 750 || r1.str("checkout", "currency") != "NGN" ||
		r1.str("checkout", "public_key") != "pk_test" || r1.str("checkout", "email") == "" || r1.str("checkout", "url") == "" {
		t.Fatalf("checkout shape: %s", r1.Raw)
	}
	if n := a.count(t, `SELECT count(*) FROM ad_charge WHERE campaign_id = $1`, id); n != 1 {
		t.Fatalf("%d charges, want 1", n)
	}
	ref := r1.str("checkout", "reference")

	// Settlement is checked against the checkout it was started for.
	cases := []struct {
		name      string
		ref       string
		amount    int64
		cur       string
		wantFlag  string
		wantState string
	}{
		{"wrong amount", ref, 4999999, "NGN", "amount_mismatch", "pending"},
		{"wrong currency", ref, 5000000, "USD", "currency_mismatch", "pending"},
		{"unknown reference", "adc_unknown", 5000000, "NGN", "unknown_reference", "pending"},
	}
	for _, c := range cases {
		out := a.commerceSettles(t, id, c.ref, c.amount, c.cur)
		var flag *string
		a.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT attention FROM payment_outcome WHERE outcome_id = $1`, out).Scan(&flag)
		})
		if flag == nil || *flag != "refund_needed" {
			t.Fatalf("%s: attention %v", c.name, flag)
		}
		if st, _, _, _, _ := a.campaignRow(t, id); st != "approved" {
			t.Fatalf("%s moved the campaign to %s", c.name, st)
		}
	}
	if n := a.count(t, `SELECT count(*) FROM ledger_entry WHERE campaign_id = $1`, id); n != 0 {
		t.Fatalf("%d ledger lines booked for refused settlements", n)
	}

	good := a.commerceSettles(t, id, ref, 5000000, "NGN")
	st, _, budget, _, _ := a.campaignRow(t, id)
	if st != "scheduled" || budget != 5000000 {
		t.Fatalf("after settlement: %s %d", st, budget)
	}
	// Redelivery changes nothing; a second charge for the same campaign is flagged for a human.
	a.deliverAs(t, kafka.EventPaymentsOutcome, "dup-"+good, map[string]any{
		"outcome_id": good, "kind": "ad_charge_settled", "campaign_id": id, "reference": ref, "ad_amount": map[string]any{"amount": 5000000, "currency": "NGN"},
		"ledger": []map[string]any{{"account": "customer_funds", "amount": -5000000}, {"account": "ad_escrow", "amount": 5000000}},
	}, a.s.OnPaymentOutcome)
	if n := a.count(t, `SELECT count(*) FROM ledger_entry WHERE campaign_id = $1 AND account = 'ad_escrow'`, id); n != 1 {
		t.Fatalf("%d escrow lines after a redelivery, want 1", n)
	}
	// A dispute naming the ad charge only by Paystack's transaction id (its sample carries a reference Paystack
	// made up) is still Apparule's, so it is kept.
	dispute := []byte(`{"event":"charge.dispute.create","data":{"id":11,"transaction":{"id":4099260516,"reference":"5qm4pv2mxs9rltp"}}}`)
	if err := a.s.ReceiveWebhook(context.Background(), dispute, legacySign(dispute)); err != nil {
		t.Fatal(err)
	}
	if n := a.count(t, `SELECT count(*) FROM provider_event WHERE event = 'charge.dispute.create'`); n != 1 {
		t.Fatalf("a dispute on our ad charge stored %d times, want 1", n)
	}
	if r := a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil); r.Status != 409 || r.errCode() != "payment_not_pending" {
		t.Fatalf("paying a paid campaign: %d %s", r.Status, r.Raw)
	}

	// One receipt, numbered, without tax, and a signed link on the single read.
	rs := a.must(t, a.call(t, d, "GET", "/ads/receipts", nil), 200)
	items := rs.Body["items"].([]any)
	if len(items) != 1 {
		t.Fatalf("receipts: %s", rs.Raw)
	}
	rc := items[0].(map[string]any)
	if n, _ := rc["number"].(string); len(n) != len("APR-AD-202612-00001") || n[:7] != "APR-AD-" || rc["amount_minor"].(float64) != 5000000 || rc["pdf_url"] != nil {
		t.Fatalf("receipt: %v", rc)
	}
	one := a.must(t, a.call(t, d, "GET", "/ads/receipts/"+rc["id"].(string), nil), 200)
	if one.str("pdf_url") == "" || one.str("provider") != "paystack" || one.str("provider_reference") != ref {
		t.Fatalf("receipt read: %s", one.Raw)
	}
	if len(a.env.store.objects) == 0 {
		t.Fatalf("the receipt PDF was not stored")
	}
	// The ad ledger sums to zero per outcome and in all.
	var net int64
	a.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE campaign_id = $1`, id).Scan(&net)
	})
	if net != 0 {
		t.Fatalf("ad ledger nets %d, want 0", net)
	}
}

func TestAdsMixedCurrenciesPayAndRefundInTheirOwn(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Cashmere wrap")
	// Stripe has no keys: a Stripe-only currency cannot be paid and is never charged.
	gbp := a.approved(t, d, campaignBody(post, map[string]any{"currency": "GBP", "budget_minor": 20000}))
	if r := a.call(t, d, "POST", "/ads/campaigns/"+gbp+"/pay", nil); r.Status != 502 || r.errCode() != "provider_unavailable" {
		t.Fatalf("GBP without Stripe: %d %s", r.Status, r.Raw)
	}
	if n := a.count(t, `SELECT count(*) FROM ad_charge WHERE campaign_id = $1`, gbp); n != 0 {
		t.Fatalf("a charge exists for an unpayable currency")
	}
	// With Stripe's public key present the charge is Stripe's.
	a.withStripe()
	for _, c := range []struct {
		cur      string
		budget   int64
		provider string
	}{{"NGN", 5000000, "paystack"}, {"USD", 4000, "paystack"}, {"GBP", 20000, "stripe"}, {"EUR", 22000, "stripe"}} {
		id := a.approved(t, d, campaignBody(post, map[string]any{"currency": c.cur, "budget_minor": c.budget, "name": "In " + c.cur}))
		r := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil), 200)
		if r.str("checkout", "provider") != c.provider || r.str("checkout", "currency") != c.cur || r.num("checkout", "budget_minor") != float64(c.budget) ||
			r.num("checkout", "amount_minor") != float64(c.budget+(c.budget*750+5000)/10000) {
			t.Fatalf("%s checkout: %s", c.cur, r.Raw)
		}
		ref := r.str("checkout", "reference")
		a.commerceSettles(t, id, ref, c.budget, c.cur)
		a.commerceState(t, id, "active", c.cur, 0, 0, time.Now())
		a.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE ad_campaign SET starts_at = now() - interval '1 hour', status = 'active' WHERE id = $1`, id)
			return err
		})
		// Spend 640 of the budget, then end: the refund asks for the rest, in the same currency.
		a.commerceState(t, id, "active", c.cur, 640, 0, time.Now().Add(time.Second))
		a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/end", nil), 200)
		asks := a.outbox(t, kafka.EventAdsRefundRequested)
		if len(asks) != 1 || asks[0]["campaign_id"] != id || asks[0]["reason"] != "ended" {
			t.Fatalf("%s refund request: %v", c.cur, asks)
		}
		refund := c.budget - 640
		a.deliverAs(t, kafka.EventPaymentsOutcome, id+":refund:ended", map[string]any{
			"outcome_id": newUUID(), "kind": "ad_refund_issued", "campaign_id": id, "reference": ref,
			"ad_amount": map[string]any{"amount": refund, "currency": c.cur},
			"ledger":    []map[string]any{{"account": "ad_escrow", "amount": -refund}, {"account": "ad_refund", "amount": refund}},
		}, a.s.OnPaymentOutcome)
		var state string
		var refunded int64
		a.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT state, refunded_minor FROM ad_charge WHERE campaign_id = $1`, id).Scan(&state, &refunded)
		})
		if state != "partly_refunded" || refunded != refund {
			t.Fatalf("%s charge: %s %d, want partly_refunded %d", c.cur, state, refunded, refund)
		}
		// The refund note names its amount on the web and in the email; a store
		// build's list and every push read it without one.
		var note map[string]any
		for _, m := range a.outbox(t, kafka.EventNotificationsCreated) {
			if m["kind"] == "ad_ended" && m["account_id"] == d.AccountID {
				note = m
			}
		}
		want := "Unspent budget was refunded for In " + c.cur
		// A Paystack payment's refund note ends with the fee rule (owner, 15 Dec 2026).
		const feeNote = ". Paystack's processing fee isn't refunded."
		text, _ := note["text"].(string)
		if p, _ := note["push_text"].(string); strings.TrimSuffix(p, feeNote) != want {
			t.Fatalf("%s refund push: %v", c.cur, note)
		}
		note["push_text"] = want
		text = strings.TrimSuffix(text, feeNote)
		if !strings.HasSuffix(text, " of unspent budget was refunded for In "+c.cur) {
			t.Fatalf("%s refund note: %v", c.cur, note)
		}
		if web := string(a.must(t, a.call(t, d, "GET", "/notifications", nil), 200).Raw); !strings.Contains(web, text) {
			t.Fatalf("%s web notifications: %s", c.cur, web)
		}
		for _, store := range []string{"app_store", "play"} {
			got := string(a.must(t, a.call(t, d, "GET", "/notifications", nil, capability.StoreHeader, store), 200).Raw)
			if !strings.Contains(got, `"`+want+`"`) || strings.Contains(got, text) {
				t.Fatalf("%s %s notifications: %s", c.cur, store, got)
			}
		}
		// Every ledger line of the campaign is in its own currency and the lines sum to zero.
		var lines, other, net int64
		a.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT count(*), count(*) FILTER (WHERE currency <> $2), coalesce(sum(amount), 0) FROM ledger_entry WHERE campaign_id = $1`, id, c.cur).Scan(&lines, &other, &net)
		})
		if lines != 5 || other != 0 || net != 0 {
			t.Fatalf("%s ledger: %d lines, %d in another currency, net %d", c.cur, lines, other, net)
		}
	}
}

func TestAdsAnUnbalancedLedgerOutcomeIsRejected(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Lace gown")
	id := a.approved(t, d, campaignBody(post, nil))
	ref, _, _ := a.pay(t, d, id)
	vat := a.vats[ref]
	raw := map[string]any{
		"outcome_id": newUUID(), "kind": "ad_charge_settled", "campaign_id": id, "reference": ref,
		"ad_amount": map[string]any{"amount": 5000000, "currency": "NGN"},
		"ad_vat":    map[string]any{"amount": vat, "currency": "NGN"},
		"ledger": []map[string]any{{"account": "customer_funds", "amount": -(5000000 + vat)}, {"account": "ad_escrow", "amount": 4999999},
			{"account": "vat_payable", "amount": vat}},
	}
	b, _ := jsonMarshal(raw)
	if err := a.s.OnPaymentOutcome(kafka.WithRequestID(context.Background(), newUUID()), b); err == nil {
		t.Fatalf("an unbalanced ad outcome was stored")
	}
	if n := a.count(t, `SELECT count(*) FROM ledger_entry WHERE campaign_id = $1`, id); n != 0 {
		t.Fatalf("%d lines survived an unbalanced outcome", n)
	}
	if st, _, _, _, _ := a.campaignRow(t, id); st != "approved" {
		t.Fatalf("campaign moved to %s on a rejected outcome", st)
	}
}
