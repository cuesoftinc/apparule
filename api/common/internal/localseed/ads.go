package localseed

import (
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// The ads of the local seed (C47, D75 to D80): one advertiser, six campaigns
// that cover every status the Ads Manager draws, in the four currencies the
// rate card prices (₦, $, £, €, C37). Money is exact: a receipt equals its
// budget, spend is impressions at the rate-card price, a day's reach and
// spend sum to the campaign's totals, and the ledger of each outcome sums to
// zero. The accounts the seed adds are 18 and over, so ads serve to them.

// AdsCounts is what the ads part of a run created and what the seed holds.
type AdsCounts struct {
	Campaigns     int `json:"ad_campaigns"`
	Receipts      int `json:"ad_receipts"`
	Rollups       int `json:"ad_rollups"`
	Notifications int `json:"ad_notifications"`
}

// AdsResult is Result.Ads.
type AdsResult struct{ Created, Totals AdsCounts }

const adAdvertiser = "maisonadaora"

type adPlan struct {
	key, name, status, kind, currency string
	post                              int // index into the advertiser's seeded posts
	placements                        []string
	budget, spent, impressions        int64
	startHours, endHours              float64 // started this long ago; ends this long from now (negative: ended ago)
	paidHours                         float64 // 0: unpaid
	pausedReason, rejection, review   string
	refunded                          int64
	audience                          model.AdAudience
	frequency                         int
	headline, cta                     string
	daysOfData                        int
}

var adPlans = []adPlan{
	{key: "in-review", name: "Bridal season launch", status: "in_review", kind: "promoted_post", currency: "NGN", post: 0, placements: []string{"feed"},
		budget: 15_000_000, startHours: -48, endHours: 9 * 24, review: "pending", frequency: 3,
		audience: model.AdAudience{Kind: "everyone", Regions: []model.AdRegion{{Country: "NG", State: "Lagos"}}}},
	{key: "rejected", name: "Perfect fit guarantee", status: "rejected", kind: "promoted_post", currency: "GBP", post: 1, placements: []string{"feed"},
		budget: 8_000, startHours: -72, endHours: 6 * 24, review: "rejected", rejection: "misleading", frequency: 3,
		audience: model.AdAudience{Kind: "everyone"}},
	{key: "active", name: "Ivory mermaid, a closer look", status: "active", kind: "promoted_post", currency: "USD", post: 2, placements: []string{"feed"},
		budget: 30_000, spent: 20_100, impressions: 100_500, startHours: 4 * 24, endHours: 6 * 24, paidHours: 4*24 + 1, review: "approved", frequency: 3,
		daysOfData: 5, audience: model.AdAudience{Kind: "everyone"}},
	{key: "paused", name: "Evening wear edit", status: "paused", kind: "promoted_post", currency: "EUR", post: 3, placements: []string{"feed"},
		budget: 10_000, spent: 3_800, impressions: 20_000, startHours: 7 * 24, endHours: 3 * 24, paidHours: 7*24 + 1, review: "approved", pausedReason: "advertiser", frequency: 2,
		daysOfData: 8, audience: model.AdAudience{Kind: "interests", StyleTags: []string{"bridal", "evening-wear"}}},
	{key: "ended", name: "Aso ebi weekend", status: "ended", kind: "promoted_post", currency: "GBP", post: 4, placements: []string{"feed"},
		budget: 6_000, spent: 5_280, impressions: 33_000, startHours: 12 * 24, endHours: -2 * 24, paidHours: 12*24 + 1, review: "approved", refunded: 720, frequency: 3,
		daysOfData: 10, audience: model.AdAudience{Kind: "followers"}},
	{key: "story", name: "Atelier story", status: "active", kind: "story_ad", currency: "NGN", post: 5, placements: []string{"story"},
		budget: 20_000_000, spent: 3_000_000, impressions: 10_000, startHours: 2 * 24, endHours: 8 * 24, paidHours: 2*24 + 1, review: "approved", frequency: 2,
		headline: "New season, made to measure", cta: "view_profile", daysOfData: 3, audience: model.AdAudience{Kind: "everyone"}},
}

func (r *run) ads(tx pgx.Tx) error {
	// Adults: every account the seed holds is 18 and over, so ads serve to them and designers can advertise.
	if _, err := tx.Exec(r.ctx, `UPDATE account SET age_band = '18_plus', age_checked_at = coalesce(age_checked_at, now())
		WHERE email LIKE '%@' || $1 AND age_band IS NULL`, EmailDomain); err != nil {
		return err
	}
	owner, designer := r.account[adAdvertiser], r.design[adAdvertiser]
	if owner == "" || designer == "" {
		return nil
	}
	var posts []*postState
	for i := range r.spec.Posts {
		p := &r.spec.Posts[i]
		if p.Designer != nil && *p.Designer == adAdvertiser {
			if st := r.posts[p.Key]; st != nil {
				posts = append(posts, st)
			}
		}
	}
	for _, plan := range adPlans {
		if plan.post >= len(posts) {
			continue
		}
		if err := r.adCampaign(tx, plan, owner, designer, posts[plan.post]); err != nil {
			return fmt.Errorf("campaign %s: %w", plan.key, err)
		}
	}
	return r.adTotals(tx, owner)
}

func (r *run) adCPM(tx pgx.Tx, placement, currency string) (int64, error) {
	var cpm int64
	err := tx.QueryRow(r.ctx, `SELECT cpm_minor FROM ad_rate_card WHERE placement = $1 AND region_tier = 'all' AND currency = $2
		ORDER BY effective_from DESC LIMIT 1`, placement, currency).Scan(&cpm)
	return cpm, err
}

func (r *run) adCampaign(tx pgx.Tx, p adPlan, owner, designer string, post *postState) error {
	id, creative := seedID("ad", p.key), seedID("ad-creative", p.key)
	audience, _ := json.Marshal(p.audience)
	start, end := r.ago(p.startHours), r.now.Add(durationHours(p.endHours))
	if p.startHours < 0 {
		start = r.now.Add(durationHours(-p.startHours))
	}
	if end.Sub(start).Hours() > 30*24 {
		end = start.Add(30 * 24 * time.Hour)
	}
	var feed, story *int64
	if p.review == "approved" {
		for _, pl := range p.placements {
			cpm, err := r.adCPM(tx, pl, p.currency)
			if err != nil {
				return err
			}
			if pl == "feed" {
				feed = &cpm
			} else {
				story = &cpm
			}
		}
	}
	var paidAt, refundAt *time.Time
	if p.paidHours > 0 {
		t := r.ago(p.paidHours)
		paidAt = &t
	}
	if p.refunded > 0 {
		t := r.now.Add(durationHours(p.endHours))
		refundAt = &t
	}
	commerce := "none"
	if p.paidHours > 0 {
		commerce = "active"
	}
	var reason *string
	if p.pausedReason != "" {
		reason = &p.pausedReason
	}
	var created bool
	if err := tx.QueryRow(r.ctx, `INSERT INTO ad_campaign (id, designer_id, account_id, name, placements, audience, currency, budget_minor, spent_minor,
			cpm_feed_minor, cpm_story_minor, frequency_cap_per_day, starts_at, ends_at, status, paused_reason, commerce_state, commerce_state_at,
			paid_at, refund_requested_at, created_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19, $20, $21)
		ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, placements = EXCLUDED.placements, audience = EXCLUDED.audience,
			budget_minor = EXCLUDED.budget_minor, spent_minor = EXCLUDED.spent_minor, cpm_feed_minor = EXCLUDED.cpm_feed_minor,
			cpm_story_minor = EXCLUDED.cpm_story_minor, starts_at = EXCLUDED.starts_at, ends_at = EXCLUDED.ends_at, status = EXCLUDED.status,
			paused_reason = EXCLUDED.paused_reason, commerce_state = EXCLUDED.commerce_state, commerce_state_at = EXCLUDED.commerce_state_at,
			paid_at = EXCLUDED.paid_at, refund_requested_at = EXCLUDED.refund_requested_at, created_at = EXCLUDED.created_at, updated_at = now()
		RETURNING (xmax = 0)`,
		id, designer, owner, p.name, p.placements, audience, p.currency, p.budget, p.spent, feed, story, p.frequency, start, end, p.status, reason,
		commerce, paidAt, paidAt, refundAt, r.ago(max(p.startHours, 0)+3)).Scan(&created); err != nil {
		return err
	}
	if created {
		r.res.Ads.Created.Campaigns++
	}
	if err := r.adCreative(tx, p, id, creative, post); err != nil {
		return err
	}
	if p.paidHours > 0 {
		if err := r.adMoney(tx, p, id); err != nil {
			return err
		}
	}
	if err := r.adRollups(tx, p, id); err != nil {
		return err
	}
	return r.adNotes(tx, p, id, owner)
}

func (r *run) adCreative(tx pgx.Tx, p adPlan, campaign, creative string, post *postState) error {
	var postID, mediaID *string
	var headline, cta *string
	if p.kind == "promoted_post" {
		postID = &post.id
		c := "view_look"
		cta = &c
	} else {
		batch, media := seedID("ad-batch", p.key), seedID("ad-media", p.key)
		if _, err := tx.Exec(r.ctx, `INSERT INTO media_batch (id, account_id, kind, status) SELECT $1, account_id, 'ad_creative', 'ready' FROM ad_campaign WHERE id = $2
			ON CONFLICT (id) DO NOTHING`, batch, campaign); err != nil {
			return err
		}
		ph := r.photos[post.file]
		if _, err := tx.Exec(r.ctx, `INSERT INTO media (id, batch_id, account_id, kind, position, object_key, width, height, stage)
			SELECT $1, $2, account_id, 'ad_creative', 0, $3, $4, $5, 'confirmed' FROM ad_campaign WHERE id = $6 ON CONFLICT (id) DO NOTHING`,
			media, batch, post.keys[0], ph.width, ph.height, campaign); err != nil {
			return err
		}
		mediaID, headline, cta = &media, &p.headline, &p.cta
	}
	var rejection *string
	if p.rejection != "" {
		rejection = &p.rejection
	}
	if _, err := tx.Exec(r.ctx, `INSERT INTO ad_creative (id, campaign_id, kind, post_id, media_id, headline, cta, review_state, rejection_reason)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
		ON CONFLICT (id) DO UPDATE SET post_id = EXCLUDED.post_id, media_id = EXCLUDED.media_id, headline = EXCLUDED.headline, cta = EXCLUDED.cta,
			review_state = EXCLUDED.review_state, rejection_reason = EXCLUDED.rejection_reason`,
		creative, campaign, p.kind, postID, mediaID, headline, cta, p.review, rejection); err != nil {
		return err
	}
	if p.review == "pending" {
		return nil
	}
	outcome := "approved"
	if p.review == "rejected" {
		outcome = "rejected"
	}
	_, err := tx.Exec(r.ctx, `INSERT INTO ad_review (id, creative_id, outcome, reason, decided_by) VALUES ($1, $2, $3, $4, 'system') ON CONFLICT (id) DO NOTHING`,
		seedID("ad-review", p.key), creative, outcome, rejection)
	return err
}

// adMoney writes the charge, its receipt (the amount of the budget, no tax),
// and the balanced ledger of the charge and, for an ended campaign, its refund.
func (r *run) adMoney(tx pgx.Tx, p adPlan, campaign string) error {
	provider := r.spec.Currencies[p.currency].Provider
	reference := "adc_" + strings.ReplaceAll(seedID("adc", p.key), "-", "")
	charge, paid := seedID("ad-charge", p.key), r.ago(p.paidHours)
	state, refunded := "held", int64(0)
	if p.refunded > 0 {
		state, refunded = "partly_refunded", p.refunded
	}
	if _, err := tx.Exec(r.ctx, `INSERT INTO ad_charge (id, campaign_id, kind, provider, reference, provider_ref, amount_minor, currency, state, refunded_minor, created_at, updated_at)
		VALUES ($1, $2, 'budget', $3, $4, $5, $6, $7, $8, $9, $10, $10)
		ON CONFLICT (id) DO UPDATE SET state = EXCLUDED.state, refunded_minor = EXCLUDED.refunded_minor, created_at = EXCLUDED.created_at, updated_at = EXCLUDED.updated_at`,
		charge, campaign, provider, reference, "seed_tx_"+reference[4:16], p.budget, p.currency, state, refunded, paid); err != nil {
		return err
	}
	var receipt bool
	if err := tx.QueryRow(r.ctx, `INSERT INTO ad_receipt (id, number, campaign_id, charge_id, amount_minor, currency, issued_at)
		VALUES ($1, 'APR-AD-' || to_char($6::timestamptz, 'YYYYMM') || '-' || lpad(nextval('ad_receipt_seq')::text, 5, '0'), $2, $3, $4, $5, $6)
		ON CONFLICT (charge_id) DO UPDATE SET issued_at = EXCLUDED.issued_at
		RETURNING (xmax = 0)`, seedID("ad-receipt", p.key), campaign, charge, p.budget, p.currency, paid).Scan(&receipt); err != nil {
		return err
	}
	if receipt {
		r.res.Ads.Created.Receipts++
	}
	if err := r.adOutcome(tx, seedID("ad-outcome", p.key), "ad_charge_settled", campaign, reference, p.currency, p.budget, paid,
		[]ledgerLine{{"customer_funds", -p.budget}, {"ad_escrow", p.budget}}); err != nil {
		return err
	}
	if p.refunded > 0 {
		return r.adOutcome(tx, seedID("ad-refund", p.key), "ad_refund_issued", campaign, reference, p.currency, p.refunded,
			r.now.Add(durationHours(p.endHours+24)),
			[]ledgerLine{{"ad_escrow", -p.refunded}, {"ad_refund", p.refunded}})
	}
	return nil
}

type ledgerLine struct {
	Account string `json:"account"`
	Amount  int64  `json:"amount"`
}

func (r *run) adOutcome(tx pgx.Tx, outcome, kind, campaign, reference, currency string, amount int64, at time.Time, lines []ledgerLine) error {
	payload, _ := json.Marshal(map[string]any{"outcome_id": outcome, "kind": kind, "campaign_id": campaign, "reference": reference,
		"ad_amount": map[string]any{"amount": amount, "currency": currency}, "ledger": lines})
	tag, err := tx.Exec(r.ctx, `INSERT INTO payment_outcome (outcome_id, kind, campaign_id, payload, created_at) VALUES ($1, $2, $3, $4, $5)
		ON CONFLICT (outcome_id) DO NOTHING`, outcome, kind, campaign, payload, at)
	if err != nil || tag.RowsAffected() == 0 {
		return err
	}
	for _, l := range lines {
		if _, err := tx.Exec(r.ctx, `INSERT INTO ledger_entry (outcome_id, campaign_id, account, amount, currency, created_at) VALUES ($1, $2, $3, $4, $5, $6)`,
			outcome, campaign, l.Account, l.Amount, currency, at); err != nil {
			return err
		}
	}
	return nil
}

// adRollups writes one row per day and placement; the days sum to the totals.
func (r *run) adRollups(tx pgx.Tx, p adPlan, campaign string) error {
	var had int
	if err := tx.QueryRow(r.ctx, `SELECT count(*) FROM ad_rollup WHERE campaign_id = $1`, campaign).Scan(&had); err != nil {
		return err
	}
	if _, err := tx.Exec(r.ctx, `DELETE FROM ad_rollup WHERE campaign_id = $1`, campaign); err != nil {
		return err
	}
	if p.impressions == 0 || p.daysOfData == 0 {
		return nil
	}
	placement := p.placements[0]
	weights := []int64{9, 12, 14, 16, 15, 13, 11, 10, 9, 8}[:p.daysOfData]
	impressions, clicks := split(p.impressions, weights), split(p.impressions*11/1000, weights)
	spend := split(p.spent, weights)
	for i := range weights {
		day := r.ago(float64(p.daysOfData-1-i) * 24)
		if p.status == "ended" || p.status == "paused" {
			day = r.ago(float64(p.daysOfData-1-i)*24 + max(-p.endHours, 0) + 24)
			if p.status == "paused" {
				day = r.ago(float64(p.daysOfData-1-i)*24 + 0)
			}
		}
		reach := impressions[i] * 52 / 100
		if _, err := tx.Exec(r.ctx, `INSERT INTO ad_rollup (campaign_id, day, placement, impressions, reach_est, clicks, spend_minor)
			VALUES ($1, ($2::timestamptz AT TIME ZONE 'UTC')::date, $3, $4, $5, $6, $7)
			ON CONFLICT (campaign_id, day, placement) DO UPDATE SET impressions = ad_rollup.impressions + EXCLUDED.impressions,
				reach_est = ad_rollup.reach_est + EXCLUDED.reach_est, clicks = ad_rollup.clicks + EXCLUDED.clicks, spend_minor = ad_rollup.spend_minor + EXCLUDED.spend_minor`,
			campaign, day, placement, impressions[i], reach, clicks[i], spend[i]); err != nil {
			return err
		}
		if had == 0 {
			r.res.Ads.Created.Rollups++
		}
	}
	return nil
}

// split shares total over weights, the remainder on the last day, so the days sum to total exactly.
func split(total int64, weights []int64) []int64 {
	var sum int64
	for _, w := range weights {
		sum += w
	}
	out := make([]int64, len(weights))
	var used int64
	for i, w := range weights {
		out[i] = total * w / sum
		used += out[i]
	}
	out[len(out)-1] += total - used
	return out
}

func (r *run) adNotes(tx pgx.Tx, p adPlan, campaign, owner string) error {
	var kind, text string
	switch {
	case p.status == "rejected":
		kind, text = "ad_review", p.name+" wasn't approved: it makes a claim that isn't true"
	case p.status == "ended":
		kind, text = "ad_ended", p.name+" ended. Your unspent budget is refunded within 1 business day"
	case p.review == "approved" && p.status == "active" && p.kind == "story_ad":
		kind, text = "ad_review", ads.ApprovedUnpaid(p.name)
	default:
		return nil
	}
	var exists bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM notification WHERE account_id = $1 AND kind = $2 AND payload_ref = $3)`, owner, kind, campaign).Scan(&exists); err != nil {
		return err
	}
	if exists {
		return nil
	}
	if _, err := tx.Exec(r.ctx, `INSERT INTO notification (account_id, kind, payload_ref, text, created_at) VALUES ($1, $2, $3, $4, $5)`,
		owner, kind, campaign, text, r.ago(5)); err != nil {
		return err
	}
	r.res.Ads.Created.Notifications++
	return nil
}

func (r *run) adTotals(tx pgx.Tx, owner string) error {
	t := &r.res.Ads.Totals
	for _, q := range []struct {
		dst *int
		sql string
	}{
		{&t.Campaigns, `SELECT count(*) FROM ad_campaign WHERE account_id = $1`},
		{&t.Receipts, `SELECT count(*) FROM ad_receipt r JOIN ad_campaign c ON c.id = r.campaign_id WHERE c.account_id = $1`},
		{&t.Rollups, `SELECT count(*) FROM ad_rollup r JOIN ad_campaign c ON c.id = r.campaign_id WHERE c.account_id = $1`},
		{&t.Notifications, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind LIKE 'ad\_%'`},
	} {
		if err := tx.QueryRow(r.ctx, q.sql, owner).Scan(q.dst); err != nil {
			return err
		}
	}
	return nil
}

func durationHours(h float64) time.Duration { return time.Duration(h * float64(time.Hour)) }
