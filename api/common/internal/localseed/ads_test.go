package localseed

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"
)

// The ads of the seed are one consistent world: every status the Ads Manager
// draws, four currencies, exact money, and nothing written twice.
func TestRunSeedsConsistentAds(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	o := options(writeImages(t, spec), false)
	first, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	want := AdsCounts{Campaigns: 6, Receipts: 4, Rollups: 5 + 8 + 10 + 3, Notifications: 3}
	if first.Ads.Created != want || first.Ads.Totals != want {
		t.Fatalf("created %+v, totals %+v, want %+v", first.Ads.Created, first.Ads.Totals, want)
	}
	second, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	if second.Ads.Created != (AdsCounts{}) || second.Ads.Totals != want {
		t.Fatalf("a second run created %+v with totals %+v", second.Ads.Created, second.Ads.Totals)
	}
	if n := count(t, db, `SELECT count(*) FROM ad_receipt`); n != 4 {
		t.Fatalf("%d receipts after two runs, want 4", n)
	}

	// One campaign per status the Ads Manager draws, in the four currencies of the rate card.
	statuses := map[string]string{}
	currencies := map[string]bool{}
	_ = db.AsSystem(ctx, func(tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `SELECT name, status, currency FROM ad_campaign`)
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			var name, status, cur string
			if err := rows.Scan(&name, &status, &cur); err != nil {
				return err
			}
			statuses[status] += "x"
			currencies[cur] = true
		}
		return rows.Err()
	})
	if statuses["in_review"] != "x" || statuses["rejected"] != "x" || statuses["paused"] != "x" || statuses["ended"] != "x" || statuses["active"] != "xx" {
		t.Fatalf("statuses %v", statuses)
	}
	if len(currencies) != 4 || !currencies["NGN"] || !currencies["USD"] || !currencies["GBP"] || !currencies["EUR"] {
		t.Fatalf("currencies %v", currencies)
	}
	// Active at 67 percent.
	if n := count(t, db, `SELECT count(*) FROM ad_campaign WHERE status = 'active' AND currency = 'USD' AND spent_minor * 100 / budget_minor = 67`); n != 1 {
		t.Fatalf("no active campaign at 67 percent")
	}
	// A receipt equals its budget, and nothing is unpaid that has one.
	if n := count(t, db, `SELECT count(*) FROM ad_receipt r JOIN ad_campaign c ON c.id = r.campaign_id WHERE r.amount_minor <> c.budget_minor OR r.currency <> c.currency OR c.paid_at IS NULL`); n != 0 {
		t.Fatalf("%d receipts disagree with their campaign", n)
	}
	// A day's rows sum to the totals; spend is impressions at the frozen price; reach never passes impressions.
	if n := count(t, db, `SELECT count(*) FROM ad_campaign c
		WHERE c.spent_minor <> coalesce((SELECT sum(spend_minor) FROM ad_rollup r WHERE r.campaign_id = c.id), 0)`); n != 0 {
		t.Fatalf("%d campaigns whose daily spend does not sum to spent_minor", n)
	}
	if n := count(t, db, `SELECT count(*) FROM (SELECT 1 FROM ad_campaign c JOIN ad_rollup r ON r.campaign_id = c.id
		GROUP BY c.id, c.spent_minor, c.cpm_feed_minor, c.cpm_story_minor
		HAVING sum(r.impressions) * coalesce(c.cpm_feed_minor, c.cpm_story_minor) / 1000 <> c.spent_minor) x`); n != 0 {
		t.Fatalf("%d campaigns whose spend is not impressions at the price", n)
	}
	if n := count(t, db, `SELECT count(*) FROM ad_rollup WHERE reach_est > impressions OR clicks > impressions`); n != 0 {
		t.Fatalf("%d rollup rows with more reach or clicks than impressions", n)
	}
	// The ledger sums to zero per outcome and per campaign, and the refund is the unspent remainder.
	if n := count(t, db, `SELECT count(*) FROM (SELECT campaign_id FROM ledger_entry WHERE campaign_id IS NOT NULL GROUP BY campaign_id, currency HAVING sum(amount) <> 0) x`); n != 0 {
		t.Fatalf("%d campaigns with a ledger that does not sum to zero", n)
	}
	if n := count(t, db, `SELECT count(*) FROM ad_charge ch JOIN ad_campaign c ON c.id = ch.campaign_id
		WHERE ch.state = 'partly_refunded' AND ch.refunded_minor <> c.budget_minor - c.spent_minor`); n != 0 {
		t.Fatalf("a refund is not the unspent remainder")
	}
	if n := count(t, db, `SELECT count(*) FROM ledger_entry WHERE account = 'ad_refund' AND amount = 720 AND currency = 'GBP'`); n != 1 {
		t.Fatalf("the refund line is missing")
	}
	// Stripe for what Paystack does not take (C37), no symbol or code in a stored amount, and adults only.
	if n := count(t, db, `SELECT count(*) FROM ad_charge WHERE (currency IN ('GBP', 'EUR')) <> (provider = 'stripe')`); n != 0 {
		t.Fatalf("%d charges on the wrong provider", n)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE email LIKE '%@' || $1 AND age_band IS DISTINCT FROM '18_plus' AND username <> ALL($2)`, EmailDomain, glueMinors); n != 0 {
		t.Fatalf("%d seeded accounts are not adults", n)
	}
	// The story ad carries its media and a headline; every paid campaign is funded and active at commerce.
	if n := count(t, db, `SELECT count(*) FROM ad_creative cr JOIN media m ON m.id = cr.media_id WHERE cr.kind = 'story_ad' AND cr.headline IS NOT NULL AND m.kind = 'ad_creative'`); n != 1 {
		t.Fatalf("story ad: %d", n)
	}
	if n := count(t, db, `SELECT count(*) FROM ad_campaign WHERE (paid_at IS NOT NULL) <> (commerce_state = 'active')`); n != 0 {
		t.Fatalf("commerce state disagrees with payment on %d campaigns", n)
	}
}
