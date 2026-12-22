package repository

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

func init() {
	// The advertiser's activity rows (D82); the glue domain lists the rest.
	VisibleKinds = append(VisibleKinds, "ad_review", "ad_budget_used", "ad_ended")
}

// AdCampaignRow is a campaign with its one creative and the facts the
// service decides on.
type AdCampaignRow struct {
	model.AdCampaign
	CreativeID        string
	CreativeKind      string
	MediaKey          *string
	CommerceState     string
	PaidAt            *time.Time
	RefundRequestedAt *time.Time
}

// Vat is the VAT the campaign's rate puts on [amount].
func (c *AdCampaignRow) Vat(amount int64) model.AdVat {
	return model.AdVat{RateBps: c.VatRateBps, AmountMinor: VatOn(amount, c.VatRateBps), Reason: c.VatReason}
}

// VatOn is the VAT at [bps] basis points on [amount], rounded half up.
func VatOn(amount int64, bps int) int64 { return (amount*int64(bps) + 5000) / 10000 }

const adCampaignCols = `c.id, c.account_id, c.designer_id, c.name, c.status, c.paused_reason, c.placements, c.audience, c.currency,
	c.budget_minor, c.spent_minor, c.pending_budget_minor, c.daily_cap_minor, c.frequency_cap_per_day,
	c.cpm_feed_minor, c.cpm_story_minor, c.starts_at, c.ends_at, c.paid_at, c.commerce_state, c.refund_requested_at, c.created_at,
	cr.id, cr.kind, cr.post_id, cr.media_id,
	coalesce(m.object_key, (SELECT pm.object_key FROM post_media pm WHERE pm.post_id = cr.post_id ORDER BY pm.position LIMIT 1)), cr.headline, cr.cta, cr.review_state, cr.rejection_reason,
	c.vat_rate_bps, c.vat_reason, c.paid_via`

const adCampaignFrom = ` FROM ad_campaign c JOIN ad_creative cr ON cr.campaign_id = c.id LEFT JOIN media m ON m.id = cr.media_id`

func scanAdCampaign(r pgx.Row) (*AdCampaignRow, error) {
	var c AdCampaignRow
	var audience []byte
	var feed, story *int64
	err := r.Scan(&c.ID, &c.AccountID, &c.DesignerID, &c.Name, &c.Status, &c.PausedReason, &c.Placements, &audience, &c.Currency,
		&c.BudgetMinor, &c.SpentMinor, &c.PendingBudgetMinor, &c.DailyCapMinor, &c.FrequencyCap,
		&feed, &story, &c.StartsAt, &c.EndsAt, &c.PaidAt, &c.CommerceState, &c.RefundRequestedAt, &c.CreatedAt,
		&c.CreativeID, &c.CreativeKind, &c.Creative.PostID, &c.Creative.MediaID, &c.MediaKey, &c.Creative.Headline, &c.Creative.CTA,
		&c.Creative.ReviewState, &c.Creative.RejectionReason, &c.VatRateBps, &c.VatReason, &c.PaidVia)
	if err != nil {
		return nil, translate(err)
	}
	if err := json.Unmarshal(audience, &c.Audience); err != nil {
		return nil, err
	}
	c.Creative.Kind = c.CreativeKind
	if feed != nil || story != nil {
		c.CPMMinor = &model.AdCPM{Feed: feed, Story: story}
	}
	c.RemainingMinor = max(c.BudgetMinor-c.SpentMinor, 0)
	c.Paid = c.PaidAt != nil
	return &c, nil
}

// GetAdCampaign reads one campaign; row-level security makes another
// advertiser's campaign not found.
func GetAdCampaign(ctx context.Context, tx pgx.Tx, id string, lock bool) (*AdCampaignRow, error) {
	q := `SELECT ` + adCampaignCols + adCampaignFrom + ` WHERE c.id = $1`
	if lock {
		q += ` FOR UPDATE OF c, cr`
	}
	row, err := scanAdCampaign(tx.QueryRow(ctx, q, id))
	return row, err
}

// AdCampaignByCreative finds the campaign of a creative (the staff decision).
func AdCampaignByCreative(ctx context.Context, tx pgx.Tx, creativeID string, lock bool) (*AdCampaignRow, error) {
	q := `SELECT ` + adCampaignCols + adCampaignFrom + ` WHERE cr.id = $1`
	if lock {
		q += ` FOR UPDATE OF c, cr`
	}
	return scanAdCampaign(tx.QueryRow(ctx, q, creativeID))
}

func ListAdCampaigns(ctx context.Context, tx pgx.Tx, accountID, status string, offset, limit int) ([]AdCampaignRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+adCampaignCols+adCampaignFrom+`
		WHERE c.account_id = $1 AND ($2 = '' OR c.status = ANY(string_to_array($2, ',')))
		ORDER BY c.created_at DESC, c.id OFFSET $3 LIMIT $4`, accountID, status, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanAdCampaign)
}

// AdCampaignIdempotent finds the campaign a creation key already made.
func AdCampaignIdempotent(ctx context.Context, tx pgx.Tx, accountID, key string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT id FROM ad_campaign WHERE account_id = $1 AND idempotency_key = $2`, accountID, key).Scan(&id)
	return id, translate(err)
}

type NewAdCampaign struct {
	DesignerID, AccountID, Name, Currency string
	Placements                            []string
	Audience                              model.AdAudience
	BudgetMinor                           int64
	DailyCapMinor                         *int64
	FrequencyCap                          int
	StartsAt, EndsAt                      time.Time
	IdempotencyKey                        *string
	Creative                              model.AdCreative
	VatRateBps                            int
	VatReason                             string
}

func InsertAdCampaign(ctx context.Context, tx pgx.Tx, n NewAdCampaign) (string, error) {
	audience, _ := json.Marshal(n.Audience)
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO ad_campaign (designer_id, account_id, name, placements, audience, currency, budget_minor,
			daily_cap_minor, frequency_cap_per_day, starts_at, ends_at, idempotency_key, vat_rate_bps, vat_reason)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14) RETURNING id`,
		n.DesignerID, n.AccountID, n.Name, n.Placements, audience, n.Currency, n.BudgetMinor,
		n.DailyCapMinor, n.FrequencyCap, n.StartsAt, n.EndsAt, n.IdempotencyKey, n.VatRateBps, n.VatReason).Scan(&id)
	if err != nil {
		return "", translate(err)
	}
	_, err = tx.Exec(ctx, `INSERT INTO ad_creative (campaign_id, kind, post_id, media_id, headline, cta) VALUES ($1, $2, $3, $4, $5, $6)`,
		id, n.Creative.Kind, n.Creative.PostID, n.Creative.MediaID, n.Creative.Headline, n.Creative.CTA)
	return id, translate(err)
}

// adWrite runs a change to a campaign, a creative or a charge with row-level
// security lifted. The advertiser's policies let them read their own rows and
// draft a clean new one; every other change follows a rule the service has
// applied to a row it loaded as the advertiser (or as the system), so the
// money, state and review columns are never writable by a session alone.
func adWrite(ctx context.Context, tx pgx.Tx, fn func() error) error { return Bypass(ctx, tx, fn) }

// SaveAdCampaign writes every field a service may change on the campaign and
// its creative.
func SaveAdCampaign(ctx context.Context, tx pgx.Tx, c *AdCampaignRow) error {
	return adWrite(ctx, tx, func() error { return saveAdCampaign(ctx, tx, c) })
}

func saveAdCampaign(ctx context.Context, tx pgx.Tx, c *AdCampaignRow) error {
	audience, _ := json.Marshal(c.Audience)
	var feed, story *int64
	if c.CPMMinor != nil {
		feed, story = c.CPMMinor.Feed, c.CPMMinor.Story
	}
	if _, err := tx.Exec(ctx, `UPDATE ad_campaign SET name = $2, status = $3, paused_reason = $4, placements = $5, audience = $6,
			budget_minor = $7, spent_minor = $8, pending_budget_minor = $9, daily_cap_minor = $10, frequency_cap_per_day = $11,
			cpm_feed_minor = $12, cpm_story_minor = $13, starts_at = $14, ends_at = $15, paid_at = $16,
			commerce_state = $17, refund_requested_at = $18, paid_via = $19, updated_at = now() WHERE id = $1`,
		c.ID, c.Name, c.Status, c.PausedReason, c.Placements, audience, c.BudgetMinor, c.SpentMinor, c.PendingBudgetMinor,
		c.DailyCapMinor, c.FrequencyCap, feed, story, c.StartsAt, c.EndsAt, c.PaidAt, c.CommerceState, c.RefundRequestedAt, c.PaidVia); err != nil {
		return translate(err)
	}
	_, err := tx.Exec(ctx, `UPDATE ad_creative SET kind = $2, post_id = $3, media_id = $4, headline = $5, cta = $6,
			review_state = $7, rejection_reason = $8, updated_at = now() WHERE id = $1`,
		c.CreativeID, c.Creative.Kind, c.Creative.PostID, c.Creative.MediaID, c.Creative.Headline, c.Creative.CTA,
		c.Creative.ReviewState, c.Creative.RejectionReason)
	return translate(err)
}

func DeleteAdCampaign(ctx context.Context, tx pgx.Tx, id string) error {
	return adWrite(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `DELETE FROM ad_campaign WHERE id = $1`, id)
		return err
	})
}

func SetAdEndedReason(ctx context.Context, tx pgx.Tx, id, reason string) error {
	return adWrite(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `UPDATE ad_campaign SET ended_reason = $2 WHERE id = $1`, id, reason)
		return err
	})
}

// ── Creative checks ─────────────────────────────────────────────────────

type AdPost struct {
	ID, Caption string
	Kind        string
	Hidden      bool
	Ready       bool
}

// OwnAdPost reads a post of the advertiser's designer profile.
func OwnAdPost(ctx context.Context, tx pgx.Tx, postID, designerID string) (*AdPost, error) {
	var p AdPost
	err := tx.QueryRow(ctx, `SELECT id, caption, kind, hidden_at IS NOT NULL, playback_state = 'ready'
		FROM post WHERE id = $1 AND designer_id = $2`, postID, designerID).Scan(&p.ID, &p.Caption, &p.Kind, &p.Hidden, &p.Ready)
	return &p, translate(err)
}

type AdMedia struct {
	ID         string
	Kind       string
	MediaType  string
	DurationMS *int
	Key        string
}

// OwnAdMedia reads an upload of the advertiser's, kind ad_creative.
func OwnAdMedia(ctx context.Context, tx pgx.Tx, mediaID, accountID string) (*AdMedia, error) {
	var m AdMedia
	err := tx.QueryRow(ctx, `SELECT id, kind, media_type, duration_ms, object_key FROM media
		WHERE id = $1 AND account_id = $2`, mediaID, accountID).Scan(&m.ID, &m.Kind, &m.MediaType, &m.DurationMS, &m.Key)
	return &m, translate(err)
}

// AdvertiserFacts is what may gate ads for an account: its age band, and its
// name for the review text.
type AdvertiserFacts struct {
	AgeBand     *string
	DisplayName string
	Country     string
}

func AdvertiserOf(ctx context.Context, tx pgx.Tx, accountID string) (*AdvertiserFacts, error) {
	var f AdvertiserFacts
	err := tx.QueryRow(ctx, `SELECT a.age_band, coalesce(d.display_name, a.display_name), coalesce(a.profile_location->>'country', '')
		FROM account a LEFT JOIN designer_profile d ON d.account_id = a.id WHERE a.id = $1`, accountID).Scan(&f.AgeBand, &f.DisplayName, &f.Country)
	return &f, translate(err)
}

// AdPostCaption is the promoted post's caption for the text policy.
func AdPostCaption(ctx context.Context, tx pgx.Tx, postID string) (string, error) {
	var s string
	err := tx.QueryRow(ctx, `SELECT caption FROM post WHERE id = $1`, postID).Scan(&s)
	return s, translate(err)
}

func CountAdCampaignsToday(ctx context.Context, tx pgx.Tx, accountID string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM ad_campaign WHERE account_id = $1 AND created_at > now() - interval '24 hours'`, accountID).Scan(&n)
	return n, err
}

// ── Review ──────────────────────────────────────────────────────────────

func InsertAdReview(ctx context.Context, tx pgx.Tx, creativeID, outcome string, reason *string, decidedBy string) error {
	_, err := tx.Exec(ctx, `INSERT INTO ad_review (creative_id, outcome, reason, decided_by) VALUES ($1, $2, $3, $4)`,
		creativeID, outcome, reason, decidedBy)
	return err
}

// AdLastReviewBy is who made the creative's latest review decision: "system"
// or a staff account id; empty when it has none.
func AdLastReviewBy(ctx context.Context, tx pgx.Tx, creativeID string) (string, error) {
	var by string
	err := tx.QueryRow(ctx, `SELECT decided_by FROM ad_review WHERE creative_id = $1 ORDER BY created_at DESC, id DESC LIMIT 1`, creativeID).Scan(&by)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", nil
	}
	return by, err
}

// OpenAdReport files the system report of an unsure ad (staff queue, 24 h).
func OpenAdReport(ctx context.Context, tx pgx.Tx, creativeID string, preview map[string]any) error {
	raw, _ := json.Marshal(preview)
	_, err := tx.Exec(ctx, `INSERT INTO report (reporter_id, source, subject_kind, subject_id, subject_preview, reason, due_at, subject_account_id)
		SELECT NULL, 'system', 'ad', $1, $2, 'misleading_ad', now() + interval '24 hours',
			(SELECT c.account_id FROM ad_creative k JOIN ad_campaign c ON c.id = k.campaign_id WHERE k.id::text = $1)
		WHERE NOT EXISTS (SELECT 1 FROM report WHERE subject_kind = 'ad' AND subject_id = $1 AND status = 'open' AND source = 'system')`,
		creativeID, raw)
	return err
}

// CloseAdReports settles the open reports on a creative with a staff decision.
// Approving the creative never dismisses a child safety report: staff decide it on its own.
func CloseAdReports(ctx context.Context, tx pgx.Tx, creativeID, staffID, action string) error {
	_, err := tx.Exec(ctx, `UPDATE report SET status = CASE WHEN $3 = 'dismiss' THEN 'dismissed' ELSE 'actioned' END, action = $3,
			actioned_by = $2, actioned_at = now()
		WHERE subject_kind = 'ad' AND subject_id = $1 AND status = 'open' AND NOT ($3 = 'dismiss' AND reason = 'minor_safety')`, creativeID, staffID, action)
	return err
}

// ── Rate card ───────────────────────────────────────────────────────────

// AdRate is the current price per 1,000 of a placement in a currency.
func AdRate(ctx context.Context, tx pgx.Tx, placement, currency string) (int64, bool, error) {
	var cpm int64
	err := tx.QueryRow(ctx, `SELECT cpm_minor FROM ad_rate_card WHERE placement = $1 AND region_tier = 'all' AND currency = $2
		AND effective_from <= now() ORDER BY effective_from DESC LIMIT 1`, placement, currency).Scan(&cpm)
	if err == pgx.ErrNoRows {
		return 0, false, nil
	}
	return cpm, err == nil, err
}

// DeriveAdRate stores a currency's rate-card rows from the naira price and
// the stored rate, rounded up to the smallest unit (D75). It reports false
// when there is no rate for the currency.
func DeriveAdRate(ctx context.Context, tx pgx.Tx, currency string, exponent int) (bool, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO ad_rate_card (placement, region_tier, currency, cpm_minor)
		SELECT r.placement, 'all', f.currency, greatest(1, ceil(r.cpm_minor / 100.0 / f.ngn_per_unit * power(10, $2::int))::bigint)
		FROM ad_fx_rate f CROSS JOIN LATERAL (
			SELECT DISTINCT ON (placement) placement, cpm_minor FROM ad_rate_card
			WHERE region_tier = 'all' AND currency = 'NGN' AND effective_from <= now() ORDER BY placement, effective_from DESC) r
		WHERE f.currency = $1
		ON CONFLICT DO NOTHING`, currency, exponent)
	return tag.RowsAffected() > 0, err
}

// AdRateCurrencies lists the currencies an ad can be priced in.
func AdRateCurrencies(ctx context.Context, tx pgx.Tx) ([]string, error) {
	rows, err := tx.Query(ctx, `SELECT currency FROM ad_rate_card UNION SELECT currency FROM ad_fx_rate ORDER BY 1`)
	if err != nil {
		return nil, err
	}
	return ids2(rows)
}

func ids2(rows pgx.Rows) ([]string, error) {
	defer rows.Close()
	out := []string{}
	for rows.Next() {
		var s string
		if err := rows.Scan(&s); err != nil {
			return nil, err
		}
		out = append(out, strings.TrimSpace(s))
	}
	return out, rows.Err()
}

// ── Charges and receipts ────────────────────────────────────────────────

type AdChargeRow struct {
	ID, CampaignID, Kind, Provider, Reference string
	ProviderRef                               *string
	AmountMinor                               int64
	Currency                                  string
	State                                     string
	RefundedMinor                             int64
	IdempotencyKey                            *string
	CreatedAt                                 time.Time
	VatMinor                                  int64
	VatRateBps                                int
	VatReason                                 string
	CheckoutURL                               *string
	ProviderSession                           *string
	AppleTransactionID                        *string
	AppleProductID                            *string
	AppleEnvironment                          *string
	// CreditMinor is the part of the budget promotion credit pays beside this
	// cash charge; CreditedMinor is what came back from the charge as credit.
	CreditMinor, CreditedMinor int64
}

const adChargeCols = `id, campaign_id, kind, provider, reference, provider_ref, amount_minor, currency, state, refunded_minor, idempotency_key, created_at,
	vat_minor, vat_rate_bps, vat_reason, checkout_url, provider_session, apple_transaction_id, apple_product_id, apple_environment, credit_minor, credited_minor`

func scanAdCharge(r pgx.Row) (*AdChargeRow, error) {
	var c AdChargeRow
	err := r.Scan(&c.ID, &c.CampaignID, &c.Kind, &c.Provider, &c.Reference, &c.ProviderRef, &c.AmountMinor, &c.Currency, &c.State,
		&c.RefundedMinor, &c.IdempotencyKey, &c.CreatedAt, &c.VatMinor, &c.VatRateBps, &c.VatReason, &c.CheckoutURL, &c.ProviderSession, &c.AppleTransactionID, &c.AppleProductID, &c.AppleEnvironment, &c.CreditMinor, &c.CreditedMinor)
	return &c, translate(err)
}

func InsertAdCharge(ctx context.Context, tx pgx.Tx, c AdChargeRow) (out *AdChargeRow, err error) {
	err = adWrite(ctx, tx, func() (err error) {
		out, err = scanAdCharge(tx.QueryRow(ctx, `INSERT INTO ad_charge (campaign_id, kind, provider, reference, amount_minor, currency, idempotency_key,
				vat_minor, vat_rate_bps, vat_reason, credit_minor)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11) RETURNING `+adChargeCols,
			c.CampaignID, c.Kind, c.Provider, c.Reference, c.AmountMinor, c.Currency, c.IdempotencyKey, c.VatMinor, c.VatRateBps, c.VatReason, c.CreditMinor))
		return err
	})
	return out, err
}

// AdChargeByAppleTransaction is the charge a StoreKit transaction settled or is bound to.
func AdChargeByAppleTransaction(ctx context.Context, tx pgx.Tx, transactionID string) (*AdChargeRow, error) {
	return scanAdCharge(tx.QueryRow(ctx, `SELECT `+adChargeCols+` FROM ad_charge WHERE apple_transaction_id = $1`, transactionID))
}

// AdChargeByID reads a charge by its id.
func AdChargeByID(ctx context.Context, tx pgx.Tx, id string) (*AdChargeRow, error) {
	return scanAdCharge(tx.QueryRow(ctx, `SELECT `+adChargeCols+` FROM ad_charge WHERE id = $1`, id))
}

// BindAppleTransaction records the StoreKit transaction a pending charge is
// paid by; a transaction id already on another charge is ErrConflict.
func BindAppleTransaction(ctx context.Context, tx pgx.Tx, chargeID, transactionID, originalID, productID, environment string) error {
	return adWrite(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `UPDATE ad_charge SET apple_transaction_id = $2, apple_original_transaction_id = $3, apple_product_id = $4,
			apple_environment = $5, updated_at = now() WHERE id = $1 AND provider = 'apple_iap'`, chargeID, transactionID, originalID, productID, environment)
		return translate(err)
	})
}

// UnbindAppleTransaction takes a transaction back off a charge that has not
// settled, when it turned out Apple had refunded it.
func UnbindAppleTransaction(ctx context.Context, tx pgx.Tx, chargeID, transactionID string) error {
	return adWrite(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `UPDATE ad_charge SET apple_transaction_id = NULL, apple_original_transaction_id = NULL, apple_product_id = NULL,
			apple_environment = NULL, updated_at = now() WHERE id = $1 AND state = 'pending' AND apple_transaction_id = $2`, chargeID, transactionID)
		return translate(err)
	})
}

// SetAdChargeCheckout keeps the provider's hosted page and session on a charge.
func SetAdChargeCheckout(ctx context.Context, tx pgx.Tx, id, url, session string) error {
	return adWrite(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `UPDATE ad_charge SET checkout_url = $2, provider_session = $3, updated_at = now() WHERE id = $1`, id, url, session)
		return err
	})
}

// SetAdChargeProvider moves a pending charge to another provider: Paystack's
// account refused its currency before any transaction existed.
func SetAdChargeProvider(ctx context.Context, tx pgx.Tx, id, provider string) error {
	return adWrite(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `UPDATE ad_charge SET provider = $2, updated_at = now() WHERE id = $1 AND state = 'pending'`, id, provider)
		return err
	})
}

func AdChargeByKey(ctx context.Context, tx pgx.Tx, campaignID, key string) (*AdChargeRow, error) {
	return scanAdCharge(tx.QueryRow(ctx, `SELECT `+adChargeCols+` FROM ad_charge WHERE campaign_id = $1 AND idempotency_key = $2`, campaignID, key))
}

func AdChargeByReference(ctx context.Context, tx pgx.Tx, reference string, lock bool) (*AdChargeRow, error) {
	q := `SELECT ` + adChargeCols + ` FROM ad_charge WHERE reference = $1`
	if lock {
		q += ` FOR UPDATE`
	}
	return scanAdCharge(tx.QueryRow(ctx, q, reference))
}

func CountAdCharges(ctx context.Context, tx pgx.Tx, campaignID string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM ad_charge WHERE campaign_id = $1`, campaignID).Scan(&n)
	return n, err
}

// SettledAdCharges are the held charges of a campaign, oldest first.
func SettledAdCharges(ctx context.Context, tx pgx.Tx, campaignID string) ([]AdChargeRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+adChargeCols+` FROM ad_charge WHERE campaign_id = $1 AND state IN ('held', 'partly_refunded') ORDER BY created_at`, campaignID)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanAdCharge)
}

// SetAdChargeCredited records what came back from a charge as credit.
func SetAdChargeCredited(ctx context.Context, tx pgx.Tx, id string, credited int64) error {
	return adWrite(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `UPDATE ad_charge SET credited_minor = $2, updated_at = now() WHERE id = $1`, id, credited)
		return err
	})
}

func SetAdChargeState(ctx context.Context, tx pgx.Tx, id, state string, providerRef *string, refunded *int64) error {
	return adWrite(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `UPDATE ad_charge SET state = $2, provider_ref = coalesce($3, provider_ref),
			refunded_minor = coalesce($4, refunded_minor), updated_at = now() WHERE id = $1`, id, state, providerRef, refunded)
		return err
	})
}

// ClaimAdChargeVerification throttles verification of one pending reference
// across return requests, the sweep and instances.
func ClaimAdChargeVerification(ctx context.Context, tx pgx.Tx, reference string, every time.Duration) (claimed bool, err error) {
	err = adWrite(ctx, tx, func() error {
		tag, err := tx.Exec(ctx, `UPDATE ad_charge SET last_verification_at = now()
			WHERE reference = $1 AND state = 'pending'
			AND (last_verification_at IS NULL OR last_verification_at < now() - make_interval(secs => $2))`, reference, every.Seconds())
		claimed = tag.RowsAffected() == 1
		return err
	})
	return claimed, err
}

// PendingAdChargeReferences are Paystack ad checkouts waiting on a decision.
func PendingAdChargeReferences(ctx context.Context, tx pgx.Tx, limit int) ([]string, error) {
	rows, err := tx.Query(ctx, `SELECT reference FROM ad_charge
		WHERE state = 'pending' AND provider = 'paystack' AND created_at < now() - interval '1 minute' AND created_at > now() - interval '3 days'
		AND (last_verification_at IS NULL OR last_verification_at < now() - interval '30 minutes')
		ORDER BY created_at LIMIT $1`, limit)
	if err != nil {
		return nil, err
	}
	return ids2(rows)
}

func InsertAdReceipt(ctx context.Context, tx pgx.Tx, campaignID, chargeID string, amount, credit int64, currency string, vat model.AdVat) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO ad_receipt (campaign_id, charge_id, amount_minor, currency, vat_minor, vat_rate_bps, vat_reason, credit_minor)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
		ON CONFLICT (charge_id) DO UPDATE SET charge_id = ad_receipt.charge_id RETURNING id`,
		campaignID, chargeID, amount, currency, vat.AmountMinor, vat.RateBps, vat.Reason, credit).Scan(&id)
	return id, err
}

const adReceiptCols = `r.id, r.number, r.campaign_id, r.amount_minor, r.currency, ch.provider, ch.reference, r.issued_at, c.name,
	r.vat_minor, r.vat_rate_bps, r.vat_reason, r.credit_minor`

func scanAdReceipt(r pgx.Row) (*model.AdReceipt, error) {
	var x model.AdReceipt
	err := r.Scan(&x.ID, &x.Number, &x.CampaignID, &x.AmountMinor, &x.Currency, &x.Provider, &x.ProviderReference, &x.IssuedAt, &x.CampaignName, &x.VAT.AmountMinor, &x.VAT.RateBps, &x.VAT.Reason, &x.CreditMinor)
	return &x, translate(err)
}

const adReceiptFrom = ` FROM ad_receipt r JOIN ad_charge ch ON ch.id = r.charge_id JOIN ad_campaign c ON c.id = r.campaign_id`

func ListAdReceipts(ctx context.Context, tx pgx.Tx, accountID string, offset, limit int) ([]model.AdReceipt, error) {
	rows, err := tx.Query(ctx, `SELECT `+adReceiptCols+adReceiptFrom+` WHERE c.account_id = $1
		ORDER BY r.issued_at DESC, r.id OFFSET $2 LIMIT $3`, accountID, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanAdReceipt)
}

func GetAdReceipt(ctx context.Context, tx pgx.Tx, id, accountID string) (*model.AdReceipt, error) {
	return scanAdReceipt(tx.QueryRow(ctx, `SELECT `+adReceiptCols+adReceiptFrom+` WHERE r.id = $1 AND c.account_id = $2`, id, accountID))
}

// ── Outcomes and the ledger of a campaign ───────────────────────────────

func RecordAdOutcome(ctx context.Context, tx pgx.Tx, outcomeID, kind, campaignID string, reason *string, payload json.RawMessage) (bool, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO payment_outcome (outcome_id, kind, campaign_id, reason, payload) VALUES ($1, $2, $3, $4, $5)
		ON CONFLICT (outcome_id) DO NOTHING`, outcomeID, kind, campaignID, reason, []byte(payload))
	return tag.RowsAffected() > 0, err
}

func RecordUnappliedAdOutcome(ctx context.Context, tx pgx.Tx, outcomeID, kind, campaignID string, reason *string, payload json.RawMessage) error {
	_, err := tx.Exec(ctx, `INSERT INTO payment_outcome (outcome_id, kind, campaign_id, reason, payload, attention) VALUES ($1, $2, $3, $4, $5, 'not_applied')
		ON CONFLICT (outcome_id) DO NOTHING`, outcomeID, kind, campaignID, reason, []byte(payload))
	return err
}

// AppendAdLedger appends a campaign's lines; the existing deferred trigger
// rejects the transaction at commit unless the outcome sums to zero.
func AppendAdLedger(ctx context.Context, tx pgx.Tx, outcomeID, campaignID, currency string, lines []LedgerLine) error {
	batch := &pgx.Batch{}
	for _, l := range lines {
		batch.Queue(`INSERT INTO ledger_entry (outcome_id, campaign_id, account, amount, currency) VALUES ($1, $2, $3, $4, $5)`,
			outcomeID, campaignID, l.Account, l.Amount, currency)
	}
	return tx.SendBatch(ctx, batch).Close()
}

// AdLedgerBalance sums one account for one campaign.
func AdLedgerBalance(ctx context.Context, tx pgx.Tx, campaignID, account string) (int64, error) {
	var n int64
	err := tx.QueryRow(ctx, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE campaign_id = $1 AND account = $2`, campaignID, account).Scan(&n)
	return n, err
}

// ── Rollups and spend ───────────────────────────────────────────────────

func UpsertAdRollup(ctx context.Context, tx pgx.Tx, campaignID, placement, day string, impressions, clicks, reach int64) error {
	_, err := tx.Exec(ctx, `INSERT INTO ad_rollup (campaign_id, day, placement, impressions, clicks, reach_est)
		VALUES ($1, $2::date, $3, $4, $5, $6)
		ON CONFLICT (campaign_id, day, placement) DO UPDATE SET
			impressions = ad_rollup.impressions + EXCLUDED.impressions, clicks = ad_rollup.clicks + EXCLUDED.clicks,
			reach_est = greatest(ad_rollup.reach_est, EXCLUDED.reach_est), updated_at = now()`,
		campaignID, day, placement, impressions, clicks, reach)
	return err
}

// AdImpressionTotals is a campaign's durable impressions per placement.
func AdImpressionTotals(ctx context.Context, tx pgx.Tx, campaignID string) (feed, story int64, err error) {
	err = tx.QueryRow(ctx, `SELECT coalesce(sum(impressions) FILTER (WHERE placement = 'feed'), 0),
			coalesce(sum(impressions) FILTER (WHERE placement = 'story'), 0) FROM ad_rollup WHERE campaign_id = $1`, campaignID).Scan(&feed, &story)
	return
}

// AdSpendTotals is the spend written back per placement.
func AdSpendTotals(ctx context.Context, tx pgx.Tx, campaignID string) (feed, story int64, err error) {
	err = tx.QueryRow(ctx, `SELECT coalesce(sum(spend_minor) FILTER (WHERE placement = 'feed'), 0),
			coalesce(sum(spend_minor) FILTER (WHERE placement = 'story'), 0) FROM ad_rollup WHERE campaign_id = $1`, campaignID).Scan(&feed, &story)
	return
}

func AddAdSpend(ctx context.Context, tx pgx.Tx, campaignID, placement string, delta int64) error {
	if delta <= 0 {
		return nil
	}
	_, err := tx.Exec(ctx, `INSERT INTO ad_rollup (campaign_id, day, placement, spend_minor) VALUES ($1, (now() AT TIME ZONE 'UTC')::date, $2, $3)
		ON CONFLICT (campaign_id, day, placement) DO UPDATE SET spend_minor = ad_rollup.spend_minor + EXCLUDED.spend_minor, updated_at = now()`,
		campaignID, placement, delta)
	return err
}

// AdTodayImpressions are today's durable impressions per placement.
func AdTodayImpressions(ctx context.Context, tx pgx.Tx, campaignID string) (feed, story int64, err error) {
	err = tx.QueryRow(ctx, `SELECT coalesce(sum(impressions) FILTER (WHERE placement = 'feed'), 0),
			coalesce(sum(impressions) FILTER (WHERE placement = 'story'), 0) FROM ad_rollup
		WHERE campaign_id = $1 AND day = (now() AT TIME ZONE 'UTC')::date`, campaignID).Scan(&feed, &story)
	return
}

type AdSpendBatch struct{ ID, CampaignID string }

// LastAdSpendTotals are the cumulative impressions of the campaign's newest batch.
func LastAdSpendTotals(ctx context.Context, tx pgx.Tx, campaignID string) (feed, story int64, err error) {
	err = tx.QueryRow(ctx, `SELECT coalesce(max(impressions_feed), 0), coalesce(max(impressions_story), 0) FROM ad_spend_batch WHERE campaign_id = $1`, campaignID).Scan(&feed, &story)
	return
}

func InsertAdSpendBatch(ctx context.Context, tx pgx.Tx, campaignID string, feed, story int64) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO ad_spend_batch (campaign_id, impressions_feed, impressions_story) VALUES ($1, $2, $3) RETURNING id`,
		campaignID, feed, story).Scan(&id)
	return id, err
}

// AdSpendBatchAt is when a campaign's spend batch was taken, or ErrNotFound.
func AdSpendBatchAt(ctx context.Context, tx pgx.Tx, campaignID, batchID string) (time.Time, error) {
	var at time.Time
	err := tx.QueryRow(ctx, `SELECT created_at FROM ad_spend_batch WHERE id::text = $2 AND campaign_id = $1`, campaignID, batchID).Scan(&at)
	if errors.Is(err, pgx.ErrNoRows) {
		return at, ErrNotFound
	}
	return at, err
}

type AdReportRange struct {
	Day         time.Time
	Placement   string
	Impressions int64
	Reach       int64
	Clicks      int64
	Spend       int64
}

func AdReportRows(ctx context.Context, tx pgx.Tx, campaignID string, from, to time.Time) ([]AdReportRange, error) {
	rows, err := tx.Query(ctx, `SELECT day, placement, impressions, reach_est, clicks, spend_minor FROM ad_rollup
		WHERE campaign_id = $1 AND day BETWEEN $2::date AND $3::date ORDER BY day, placement`, campaignID, from, to)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*AdReportRange, error) {
		var x AdReportRange
		err := r.Scan(&x.Day, &x.Placement, &x.Impressions, &x.Reach, &x.Clicks, &x.Spend)
		return &x, err
	})
}

// AdPostSaves counts the saves of a promoted post made while its campaign ran.
func AdPostSaves(ctx context.Context, tx pgx.Tx, postID string, from, to time.Time) (int64, error) {
	var n int64
	err := tx.QueryRow(ctx, `SELECT count(*) FROM post_save WHERE post_id = $1 AND created_at >= $2 AND created_at < $3`, postID, from, to).Scan(&n)
	return n, err
}

// ── Serving ─────────────────────────────────────────────────────────────

type AdViewer struct {
	AgeBand   *string
	Location  *model.Location
	Active    bool
	FollowIDs map[string]bool // designer profile ids the viewer follows
	Tags      map[string]bool // style tags of what the viewer liked, saved or follows, 30 days
}

// The statements AdViewerFacts runs, in the order it reads them: the account, its ad choices, who it follows, and the
// style tags of what it liked, saved or follows (follows only while its ad choices allow them).
const (
	adViewerAccountSQL = `SELECT age_band, profile_location, suspended_at IS NOT NULL, deletion_state FROM account WHERE id = $1`
	adPreferenceSQL    = `SELECT use_follows, use_location FROM ad_preference WHERE account_id = $1`
	adFollowsSQL       = `SELECT designer_id FROM follow WHERE follower_id = $1`
	adTagsSQL          = `SELECT DISTINCT lower(t) FROM (
			SELECT unnest(p.style_tags) AS t FROM post_like l JOIN post p ON p.id = l.post_id WHERE l.account_id = $1 AND l.created_at > now() - interval '30 days'
			UNION ALL
			SELECT unnest(p.style_tags) FROM post_save s JOIN post p ON p.id = s.post_id WHERE s.account_id = $1 AND s.created_at > now() - interval '30 days'
			UNION ALL
			SELECT unnest(p.style_tags) FROM follow f JOIN post p ON p.designer_id = f.designer_id
			WHERE f.follower_id = $1 AND coalesce((SELECT use_follows FROM ad_preference WHERE account_id = $1), true)
			  AND p.created_at > now() - interval '30 days'
		) x`
)

// statements hands out the answer to each statement in turn: one run on a transaction, or the next of a batch.
type statements interface {
	row(sql string, args ...any) pgx.Row
	rows(sql string, args ...any) (pgx.Rows, error)
}

type txStatements struct {
	ctx context.Context
	tx  pgx.Tx
}

func (t txStatements) row(sql string, args ...any) pgx.Row { return t.tx.QueryRow(t.ctx, sql, args...) }
func (t txStatements) rows(sql string, args ...any) (pgx.Rows, error) {
	return t.tx.Query(t.ctx, sql, args...)
}

type batchStatements struct{ br pgx.BatchResults }

func (b batchStatements) row(string, ...any) pgx.Row            { return b.br.QueryRow() }
func (b batchStatements) rows(string, ...any) (pgx.Rows, error) { return b.br.Query() }

// AdViewerFacts reads what targeting may use and nothing else (D78).
func AdViewerFacts(ctx context.Context, tx pgx.Tx, accountID string) (*AdViewer, error) {
	return readAdViewer(txStatements{ctx, tx}, accountID)
}

func queueAdViewer(b *pgx.Batch, accountID string) {
	for _, sql := range []string{adViewerAccountSQL, adPreferenceSQL, adFollowsSQL, adTagsSQL} {
		b.Queue(sql, accountID)
	}
}

func readAdViewer(st statements, accountID string) (*AdViewer, error) {
	v := &AdViewer{FollowIDs: map[string]bool{}, Tags: map[string]bool{}}
	var loc []byte
	var suspended bool
	var deletion string
	if err := st.row(adViewerAccountSQL, accountID).Scan(&v.AgeBand, &loc, &suspended, &deletion); err != nil {
		return nil, translate(err)
	}
	v.Active = !suspended && deletion == "active"
	useFollows, useLocation := true, true
	if err := st.row(adPreferenceSQL, accountID).Scan(&useFollows, &useLocation); err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	if len(loc) > 0 && useLocation {
		v.Location = &model.Location{}
		_ = json.Unmarshal(loc, v.Location)
	}
	rows, err := st.rows(adFollowsSQL, accountID)
	if err != nil {
		return nil, err
	}
	followed, err := ids2(rows)
	if err != nil {
		return nil, err
	}
	for _, id := range followed {
		if useFollows {
			v.FollowIDs[id] = true
		}
	}
	if rows, err = st.rows(adTagsSQL, accountID); err != nil {
		return nil, err
	}
	tags, err := ids2(rows)
	if err != nil {
		return nil, err
	}
	for _, t := range tags {
		v.Tags[t] = true
	}
	return v, nil
}

// ReadAdServing is AdViewerFacts and the candidate campaigns in one round trip, for the ad slot every feed page and story tray
// asks for (N250: they were six trips and a transaction of their own).
func ReadAdServing(ctx context.Context, db *DB, viewerID, placement string, limit int) (*AdViewer, []AdCandidate, error) {
	var viewer *AdViewer
	var cands []AdCandidate
	err := db.AsSystemPipelined(ctx, func(b *pgx.Batch) {
		queueAdViewer(b, viewerID)
		b.Queue(adCandidatesSQL, viewerID, placement, limit)
	}, func(br pgx.BatchResults) (err error) {
		st := batchStatements{br}
		if viewer, err = readAdViewer(st, viewerID); err != nil {
			return err
		}
		rows, err := br.Query()
		if err != nil {
			return err
		}
		cands, err = scanAdCandidates(rows)
		return err
	})
	return viewer, cands, err
}

type AdCandidate struct {
	AdCampaignRow
	AdvertiserUsername    string
	AdvertiserName        string
	AdvertiserAvatarKey   *string
	TodayFeed, TodayStory int64
}

// adCandidatesSQL reads the campaigns that may be served to the viewer in a
// placement before targeting: live, funded, approved, not the viewer's own,
// not blocked either way, not hidden by the viewer, advertiser in good standing.
var adCandidatesSQL = `SELECT ` + adCampaignCols + `, a.username, coalesce(d.display_name, a.display_name), a.avatar_url,
			coalesce((SELECT sum(r.impressions) FROM ad_rollup r WHERE r.campaign_id = c.id AND r.placement = 'feed' AND r.day = (now() AT TIME ZONE 'UTC')::date), 0),
			coalesce((SELECT sum(r.impressions) FROM ad_rollup r WHERE r.campaign_id = c.id AND r.placement = 'story' AND r.day = (now() AT TIME ZONE 'UTC')::date), 0)` +
	adCampaignFrom + `
		JOIN account a ON a.id = c.account_id JOIN designer_profile d ON d.id = c.designer_id
		WHERE c.status = 'active' AND c.commerce_state = 'active' AND c.paid_at IS NOT NULL AND cr.review_state = 'approved'
		  AND c.starts_at <= now() AND c.ends_at > now() AND c.spent_minor < c.budget_minor
		  AND $2 = ANY(c.placements) AND c.account_id <> $1
		  AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active'
		  AND NOT app_blocked(c.account_id, $1)
		  AND NOT EXISTS (SELECT 1 FROM ad_hide h WHERE h.account_id = $1 AND h.campaign_id = c.id)
		  AND (cr.kind <> 'promoted_post' OR EXISTS (SELECT 1 FROM post p WHERE p.id = cr.post_id AND p.hidden_at IS NULL AND p.playback_state = 'ready' AND (p.press_until IS NULL OR p.press_until <= now())` + publicReplayGate + `))
		ORDER BY c.created_at LIMIT $3`

func scanAdCandidates(rows pgx.Rows) ([]AdCandidate, error) {
	return collect(rows, func(r pgx.Row) (*AdCandidate, error) {
		var c AdCandidate
		var audience []byte
		var feed, story *int64
		err := r.Scan(&c.ID, &c.AccountID, &c.DesignerID, &c.Name, &c.Status, &c.PausedReason, &c.Placements, &audience, &c.Currency,
			&c.BudgetMinor, &c.SpentMinor, &c.PendingBudgetMinor, &c.DailyCapMinor, &c.FrequencyCap,
			&feed, &story, &c.StartsAt, &c.EndsAt, &c.PaidAt, &c.CommerceState, &c.RefundRequestedAt, &c.CreatedAt,
			&c.CreativeID, &c.CreativeKind, &c.Creative.PostID, &c.Creative.MediaID, &c.MediaKey, &c.Creative.Headline, &c.Creative.CTA,
			&c.Creative.ReviewState, &c.Creative.RejectionReason, &c.VatRateBps, &c.VatReason, &c.PaidVia,
			&c.AdvertiserUsername, &c.AdvertiserName, &c.AdvertiserAvatarKey, &c.TodayFeed, &c.TodayStory)
		if err != nil {
			return nil, err
		}
		if err := json.Unmarshal(audience, &c.Audience); err != nil {
			return nil, err
		}
		c.Creative.Kind = c.CreativeKind
		c.CPMMinor = &model.AdCPM{Feed: feed, Story: story}
		return &c, nil
	})
}

func InsertAdHide(ctx context.Context, tx pgx.Tx, accountID, campaignID string, reason *string) error {
	_, err := tx.Exec(ctx, `INSERT INTO ad_hide (account_id, campaign_id, reason) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`, accountID, campaignID, reason)
	return err
}

// AdCampaignsLive filters the campaigns of events that may still count: live
// and funded.
func AdCampaignsCountable(ctx context.Context, tx pgx.Tx, ids []string) (map[string]bool, error) {
	rows, err := tx.Query(ctx, `SELECT id FROM ad_campaign WHERE id = ANY($1) AND status = 'active' AND commerce_state = 'active' AND ends_at > now()`, ids)
	if err != nil {
		return nil, err
	}
	list, err := ids2(rows)
	out := make(map[string]bool, len(list))
	for _, id := range list {
		out[id] = true
	}
	return out, err
}

// AdWhyFacts: the advertiser's name and designer id for one campaign.
type AdWhyFacts struct {
	AdvertiserName string
	DesignerID     string
	Audience       model.AdAudience
	Status         string
}

func AdWhy(ctx context.Context, tx pgx.Tx, campaignID string) (*AdWhyFacts, error) {
	var f AdWhyFacts
	var audience []byte
	err := tx.QueryRow(ctx, `SELECT coalesce(d.display_name, a.display_name), c.designer_id, c.audience, c.status
		FROM ad_campaign c JOIN account a ON a.id = c.account_id JOIN designer_profile d ON d.id = c.designer_id WHERE c.id = $1`, campaignID).
		Scan(&f.AdvertiserName, &f.DesignerID, &audience, &f.Status)
	if err != nil {
		return nil, translate(err)
	}
	return &f, json.Unmarshal(audience, &f.Audience)
}

// AdAudienceSize counts the accounts an audience reaches: 18 and over, in
// good standing, not the advertiser, not blocked either way (D78).
func AdAudienceSize(ctx context.Context, tx pgx.Tx, advertiserAccountID, designerID string, a model.AdAudience) (int64, error) {
	regions := []byte("[]")
	if len(a.Regions) > 0 {
		regions, _ = json.Marshal(a.Regions)
	}
	tags := make([]string, len(a.StyleTags))
	for i, t := range a.StyleTags {
		tags[i] = strings.ToLower(t)
	}
	var n int64
	err := tx.QueryRow(ctx, `SELECT count(*) FROM account v
		WHERE v.age_band = '18_plus' AND v.suspended_at IS NULL AND v.parent_held IS NOT TRUE AND v.deletion_state = 'active'
		  AND v.id <> $1 AND NOT app_blocked($1, v.id)
		  AND (jsonb_array_length($4::jsonb) = 0 OR EXISTS (
		        SELECT 1 FROM jsonb_array_elements($4::jsonb) r WHERE v.profile_location->>'country' = r->>'country'
		          AND (coalesce(r->>'state', '') = '' OR lower(v.profile_location->>'state') = lower(r->>'state'))
		          AND (coalesce(r->>'city', '') = '' OR lower(v.profile_location->>'city') = lower(r->>'city'))))
		  AND ($3 <> 'followers' OR EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = v.id AND f.designer_id = $2))
		  AND ($3 <> 'interests' OR cardinality($5::text[]) = 0 OR EXISTS (
		        SELECT 1 FROM post_like l JOIN post p ON p.id = l.post_id
		        WHERE l.account_id = v.id AND l.created_at > now() - interval '30 days' AND p.style_tags && $5::text[]
		        UNION ALL
		        SELECT 1 FROM post_save s JOIN post p ON p.id = s.post_id
		        WHERE s.account_id = v.id AND s.created_at > now() - interval '30 days' AND p.style_tags && $5::text[]
		        UNION ALL
		        SELECT 1 FROM follow f JOIN post p ON p.designer_id = f.designer_id
		        WHERE f.follower_id = v.id AND p.created_at > now() - interval '30 days' AND p.style_tags && $5::text[]))`,
		advertiserAccountID, designerID, a.Kind, regions, tags).Scan(&n)
	return n, err
}

// ── Sweeps ──────────────────────────────────────────────────────────────

// AdsToStart are paid, scheduled campaigns whose start has come.
func AdsToStart(ctx context.Context, tx pgx.Tx) ([]string, error) {
	rows, err := tx.Query(ctx, `SELECT id FROM ad_campaign WHERE status = 'scheduled' AND starts_at <= now() AND ends_at > now() ORDER BY starts_at LIMIT 200`)
	if err != nil {
		return nil, err
	}
	return ids2(rows)
}

// AdsToEnd are campaigns past their end, and the live or approved ones whose
// promoted post is gone.
func AdsToEnd(ctx context.Context, tx pgx.Tx) (past, postGone []string, err error) {
	rows, err := tx.Query(ctx, `SELECT id FROM ad_campaign WHERE status IN ('approved', 'scheduled', 'active', 'paused', 'budget_used') AND ends_at <= now()
		ORDER BY ends_at LIMIT 200`)
	if err != nil {
		return nil, nil, err
	}
	if past, err = ids2(rows); err != nil {
		return nil, nil, err
	}
	rows, err = tx.Query(ctx, `SELECT c.id FROM ad_campaign c JOIN ad_creative cr ON cr.campaign_id = c.id
		WHERE cr.kind = 'promoted_post' AND cr.post_id IS NULL AND c.status IN ('approved', 'scheduled', 'active', 'paused', 'budget_used') LIMIT 200`)
	if err != nil {
		return nil, nil, err
	}
	postGone, err = ids2(rows)
	return
}

// AdsWithActivity are the paid campaigns whose durable impressions grew
// since their last batch.
func AdsWithNewImpressions(ctx context.Context, tx pgx.Tx, campaignIDs []string) ([]string, error) {
	rows, err := tx.Query(ctx, `SELECT c.id FROM ad_campaign c WHERE c.id = ANY($1) AND c.paid_at IS NOT NULL
		AND (SELECT coalesce(sum(impressions), 0) FROM ad_rollup r WHERE r.campaign_id = c.id) >
		    (SELECT coalesce(max(impressions_feed + impressions_story), 0) FROM ad_spend_batch b WHERE b.campaign_id = c.id)`, campaignIDs)
	if err != nil {
		return nil, err
	}
	return ids2(rows)
}

// ClaimAdCommerceState records commerce's newest word on a campaign; false
// means a newer word is already stored, so an older message changes nothing.
func ClaimAdCommerceState(ctx context.Context, tx pgx.Tx, id, state string, at time.Time) (claimed bool, err error) {
	err = adWrite(ctx, tx, func() error {
		tag, err := tx.Exec(ctx, `UPDATE ad_campaign SET commerce_state = $2, commerce_state_at = $3, updated_at = now()
			WHERE id = $1 AND (commerce_state_at IS NULL OR commerce_state_at <= $3)`, id, state, at)
		claimed = tag.RowsAffected() == 1
		return err
	})
	return claimed, err
}

// SetAdSpent writes spent_minor, never past the budget.
func SetAdSpent(ctx context.Context, tx pgx.Tx, id string, spent int64) error {
	return adWrite(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `UPDATE ad_campaign SET spent_minor = least(greatest(spent_minor, $2), budget_minor), updated_at = now() WHERE id = $1`, id, spent)
		return err
	})
}

// AdsAwaitingReview are creatives whose policy answer was never written
// (the policy was away) and that no staff report holds.
func AdsAwaitingReview(ctx context.Context, tx pgx.Tx) ([]string, error) {
	rows, err := tx.Query(ctx, `SELECT c.id FROM ad_campaign c JOIN ad_creative cr ON cr.campaign_id = c.id
		WHERE cr.review_state = 'pending' AND (c.status = 'in_review' OR (c.status = 'paused' AND c.paused_reason = 'edit_in_review'))
		AND c.updated_at < now() - interval '1 minute'
		AND NOT EXISTS (SELECT 1 FROM report r WHERE r.subject_kind = 'ad' AND r.subject_id = cr.id::text AND r.status = 'open')
		ORDER BY c.updated_at LIMIT 100`)
	if err != nil {
		return nil, err
	}
	return ids2(rows)
}

// AdPreferenceOf is what the account lets ads use; both default to on.
func AdPreferenceOf(ctx context.Context, tx pgx.Tx, accountID string) (model.AdPreference, error) {
	p := model.AdPreference{UseFollows: true, UseLocation: true}
	err := tx.QueryRow(ctx, `SELECT use_follows, use_location FROM ad_preference WHERE account_id = $1`, accountID).Scan(&p.UseFollows, &p.UseLocation)
	if errors.Is(err, pgx.ErrNoRows) {
		return p, nil
	}
	return p, err
}

// PutAdPreference stores the account's ad controls.
func PutAdPreference(ctx context.Context, tx pgx.Tx, accountID string, p model.AdPreference) error {
	_, err := tx.Exec(ctx, `INSERT INTO ad_preference (account_id, use_follows, use_location) VALUES ($1, $2, $3)
		ON CONFLICT (account_id) DO UPDATE SET use_follows = EXCLUDED.use_follows, use_location = EXCLUDED.use_location, updated_at = now()`,
		accountID, p.UseFollows, p.UseLocation)
	return err
}

// ── Promotion credit (R112) ─────────────────────────────────────────────

// ErrNoCredit is a debit of more credit than the account holds.
var ErrNoCredit = errors.New("not enough promotion credit")

// AdCreditBalance is what an account holds in one currency.
func AdCreditBalance(ctx context.Context, tx pgx.Tx, accountID, currency string) (int64, error) {
	var n int64
	err := tx.QueryRow(ctx, `SELECT coalesce(sum(balance_minor), 0) FROM ad_credit WHERE account_id = $1 AND currency = $2`, accountID, currency).Scan(&n)
	return n, err
}

// AdCreditHoldFor is how long a pending payment keeps the credit it counts on.
const AdCreditHoldFor = time.Hour

// AdCreditPending is the credit the account's pending payments of the last hour
// already count on (a promo_credit charge's whole amount and a cash charge's
// credit_minor), leaving out the charges of the campaign being paid now.
func AdCreditPending(ctx context.Context, tx pgx.Tx, accountID, currency, exceptCampaign string) (int64, error) {
	var n int64
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT coalesce(sum(CASE WHEN ch.provider = 'promo_credit' THEN ch.amount_minor ELSE ch.credit_minor END), 0)
			FROM ad_charge ch JOIN ad_campaign c ON c.id = ch.campaign_id
			WHERE c.account_id = $1 AND ch.currency = $2 AND ch.state = 'pending' AND c.id <> $3
			  AND ch.created_at > now() - make_interval(secs => $4)`, accountID, currency, exceptCampaign, AdCreditHoldFor.Seconds()).Scan(&n)
	})
	return n, err
}

// AdCreditBalances lists the account's non-empty balances.
func AdCreditBalances(ctx context.Context, tx pgx.Tx, accountID string) ([]model.AdCreditBalance, error) {
	rows, err := tx.Query(ctx, `SELECT currency, balance_minor FROM ad_credit WHERE account_id = $1 AND balance_minor > 0 ORDER BY currency`, accountID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.AdCreditBalance, error) {
		var b model.AdCreditBalance
		err := r.Scan(&b.Currency, &b.BalanceMinor)
		return &b, err
	})
}

// MoveAdCredit changes a balance by delta once per outcome id: a repeat of an
// outcome changes nothing and answers false. A debit past the balance is
// ErrNoCredit and changes nothing.
func MoveAdCredit(ctx context.Context, tx pgx.Tx, accountID, currency, kind string, delta int64, campaignID, chargeID *string, outcomeID string) (applied bool, err error) {
	err = Bypass(ctx, tx, func() error {
		tag, err := tx.Exec(ctx, `INSERT INTO ad_credit_entry (account_id, currency, amount_minor, kind, campaign_id, charge_id, outcome_id)
			VALUES ($1, $2, $3, $4, $5, $6, $7) ON CONFLICT (outcome_id) DO NOTHING`, accountID, currency, delta, kind, campaignID, chargeID, outcomeID)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return nil
		}
		if delta > 0 {
			_, err = tx.Exec(ctx, `INSERT INTO ad_credit (account_id, currency, balance_minor) VALUES ($1, $2, $3)
				ON CONFLICT (account_id, currency) DO UPDATE SET balance_minor = ad_credit.balance_minor + EXCLUDED.balance_minor, updated_at = now()`,
				accountID, currency, delta)
			applied = err == nil
			return err
		}
		tag, err = tx.Exec(ctx, `UPDATE ad_credit SET balance_minor = balance_minor + $3, updated_at = now()
			WHERE account_id = $1 AND currency = $2 AND balance_minor + $3 >= 0`, accountID, currency, delta)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			// The entry goes too: a debit that did not happen leaves no trace in the history.
			_, err = tx.Exec(ctx, `DELETE FROM ad_credit_entry WHERE outcome_id = $1`, outcomeID)
			if err != nil {
				return err
			}
			return ErrNoCredit
		}
		applied = true
		return nil
	})
	return applied, err
}

// AdCreditSpent is what an account's credit paid a campaign.
type AdCreditSpent struct {
	CampaignID string
	Minor      int64
}

// AdCreditSpentOn lists the campaigns the account's credit in a currency paid
// for (the applied entries), newest payment first.
func AdCreditSpentOn(ctx context.Context, tx pgx.Tx, accountID, currency string) ([]AdCreditSpent, error) {
	var out []AdCreditSpent
	err := Bypass(ctx, tx, func() error {
		rows, err := tx.Query(ctx, `SELECT campaign_id, -sum(amount_minor) FROM ad_credit_entry
			WHERE account_id = $1 AND currency = $2 AND kind = 'applied' AND campaign_id IS NOT NULL
			GROUP BY campaign_id ORDER BY max(created_at) DESC, campaign_id`, accountID, currency)
		if err != nil {
			return err
		}
		out, err = collect(rows, func(r pgx.Row) (*AdCreditSpent, error) {
			var s AdCreditSpent
			err := r.Scan(&s.CampaignID, &s.Minor)
			return &s, err
		})
		return err
	})
	return out, err
}

// AdCreditDebt is what an account owes in one currency.
func AdCreditDebt(ctx context.Context, tx pgx.Tx, accountID, currency string) (int64, error) {
	var n int64
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT coalesce(sum(owed_minor), 0) FROM ad_credit_debt WHERE account_id = $1 AND currency = $2`, accountID, currency).Scan(&n)
	})
	return n, err
}

// AdCreditDebts lists the account's open debts.
func AdCreditDebts(ctx context.Context, tx pgx.Tx, accountID string) ([]model.AdCreditBalance, error) {
	rows, err := tx.Query(ctx, `SELECT currency, owed_minor FROM ad_credit_debt WHERE account_id = $1 AND owed_minor > 0 ORDER BY currency`, accountID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.AdCreditBalance, error) {
		var b model.AdCreditBalance
		err := r.Scan(&b.Currency, &b.BalanceMinor)
		return &b, err
	})
}

// MoveAdDebt opens a debt (delta above zero) or pays one down (below zero) once
// per outcome id: a repeat changes nothing and answers false.
func MoveAdDebt(ctx context.Context, tx pgx.Tx, accountID, currency, kind string, delta int64, campaignID *string, outcomeID string) (applied bool, err error) {
	err = Bypass(ctx, tx, func() error {
		tag, err := tx.Exec(ctx, `INSERT INTO ad_credit_debt_entry (account_id, currency, amount_minor, kind, campaign_id, outcome_id)
			VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (outcome_id) DO NOTHING`, accountID, currency, delta, kind, campaignID, outcomeID)
		if err != nil || tag.RowsAffected() == 0 {
			return err
		}
		if delta > 0 {
			_, err = tx.Exec(ctx, `INSERT INTO ad_credit_debt (account_id, currency, owed_minor) VALUES ($1, $2, $3)
				ON CONFLICT (account_id, currency) DO UPDATE SET owed_minor = ad_credit_debt.owed_minor + EXCLUDED.owed_minor, updated_at = now()`,
				accountID, currency, delta)
		} else {
			_, err = tx.Exec(ctx, `UPDATE ad_credit_debt SET owed_minor = owed_minor + $3, updated_at = now() WHERE account_id = $1 AND currency = $2`,
				accountID, currency, delta)
		}
		applied = err == nil
		return err
	})
	return applied, err
}

// AdCreditDebtOpen says the account owes anything, in any currency.
func AdCreditDebtOpen(ctx context.Context, tx pgx.Tx, accountID string) (bool, error) {
	var open bool
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM ad_credit_debt WHERE account_id = $1 AND owed_minor > 0)`, accountID).Scan(&open)
	})
	return open, err
}
