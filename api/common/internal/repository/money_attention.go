package repository

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// MoneyNeedsAHuman are the outcome kinds commerce never fixes itself (§6.4);
// an outcome flagged refund_needed, not_applied or transfer_pending needs one too.
var MoneyNeedsAHuman = []string{"mismatch", "charge_rejected", "payout_failed", "refund_failed", "ad_charge_rejected", "ad_refund_failed"}

const moneyOutcomeCols = `o.outcome_id, o.kind, o.attention, o.reason, o.request_id, r.order_number, o.campaign_id,
	coalesce(CASE WHEN jsonb_typeof(o.payload->'amount'->'amount') = 'number' THEN (o.payload->'amount'->>'amount')::bigint END,
		CASE WHEN jsonb_typeof(o.payload->'ad_amount'->'amount') = 'number' THEN (o.payload->'ad_amount'->>'amount')::bigint END, p.amount_cents),
	coalesce(o.payload->'amount'->>'currency', o.payload->'ad_amount'->>'currency', p.currency, r.currency),
	o.created_at, o.resolved_at, o.resolved_note,
	(o.resolved_at IS NULL AND (o.kind = 'payout_failed' OR (o.kind = 'mismatch' AND o.reason = 'transfer_failed'))
		AND EXISTS (SELECT 1 FROM payout y JOIN request q ON q.id = y.request_id WHERE y.request_id = o.request_id AND y.state = 'failed'
			AND y.failure_reason IN ` + definitiveFailures + ` AND q.status = 'delivered')),
	(o.resolved_at IS NULL AND (o.kind = 'payout_failed' OR (o.kind = 'mismatch' AND o.reason = 'transfer_failed'))
		AND EXISTS (SELECT 1 FROM payout y JOIN request q ON q.id = y.request_id WHERE y.request_id = o.request_id AND y.state = 'failed'
			AND coalesce(y.failure_reason, '') NOT IN ` + definitiveFailures + ` AND q.status = 'delivered'))`

const moneyOutcomeFrom = ` FROM payment_outcome o LEFT JOIN request r ON r.id = o.request_id LEFT JOIN payment p ON p.request_id = o.request_id`

const moneyNeedsAHuman = ` (o.kind = ANY($1) OR o.attention IS NOT NULL)`

func scanMoneyOutcome(r pgx.Row) (*model.StaffMoneyOutcome, error) {
	var m model.StaffMoneyOutcome
	err := r.Scan(&m.ID, &m.Kind, &m.Attention, &m.Reason, &m.OrderID, &m.OrderNumber, &m.CampaignID,
		&m.AmountCents, &m.Currency, &m.CreatedAt, &m.ResolvedAt, &m.ResolvedNote, &m.CanResend, &m.CheckProviderFirst)
	return &m, err
}

// UnresolvedMoney lists the money outcomes waiting for a human, longest first.
func UnresolvedMoney(ctx context.Context, tx pgx.Tx, offset, limit int) ([]model.StaffMoneyOutcome, error) {
	rows, err := tx.Query(ctx, `SELECT `+moneyOutcomeCols+moneyOutcomeFrom+`
		WHERE o.resolved_at IS NULL AND`+moneyNeedsAHuman+` ORDER BY o.created_at, o.outcome_id OFFSET $2 LIMIT $3`,
		MoneyNeedsAHuman, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanMoneyOutcome)
}

// ErrMoneyResolved says the outcome was closed before.
var ErrMoneyResolved = errors.New("money outcome already resolved")

// ResolveMoney closes a money outcome with the staff member's note. A row that
// needs no human is not found, and one closed before is ErrMoneyResolved.
func ResolveMoney(ctx context.Context, tx pgx.Tx, id, staffID, note string) (*model.StaffMoneyOutcome, error) {
	var resolved bool
	err := tx.QueryRow(ctx, `SELECT o.resolved_at IS NOT NULL FROM payment_outcome o WHERE o.outcome_id = $2 AND`+moneyNeedsAHuman+` FOR UPDATE OF o`,
		MoneyNeedsAHuman, id).Scan(&resolved)
	if err != nil {
		return nil, translate(err)
	}
	if resolved {
		return nil, ErrMoneyResolved
	}
	if _, err := tx.Exec(ctx, `UPDATE payment_outcome SET resolved_at = now(), resolved_note = $2, resolved_by = $3 WHERE outcome_id = $1`,
		id, note, staffID); err != nil {
		return nil, err
	}
	return scanMoneyOutcome(tx.QueryRow(ctx, `SELECT `+moneyOutcomeCols+moneyOutcomeFrom+` WHERE o.outcome_id = $1`, id))
}

// MoneyOutcomeParties are the accounts a stored money outcome is about: the shopper and designer of its order, the
// owner of its ad campaign and the designer it names, as far as it names them. ErrNotFound when there is no such outcome.
func MoneyOutcomeParties(ctx context.Context, tx pgx.Tx, outcomeID string) ([]string, error) {
	var customer, designer, advertiser, payee *string
	err := tx.QueryRow(ctx, `SELECT r.customer_account_id::text, r.designer_account_id::text, c.account_id::text, d.account_id::text
		FROM payment_outcome o
		LEFT JOIN request r ON r.id = o.request_id
		LEFT JOIN ad_campaign c ON c.id = o.campaign_id
		LEFT JOIN designer_profile d ON d.id = o.designer_id
		WHERE o.outcome_id = $1`, outcomeID).Scan(&customer, &designer, &advertiser, &payee)
	if err != nil {
		return nil, translate(err)
	}
	var out []string
	for _, a := range []*string{customer, designer, advertiser, payee} {
		if a != nil {
			out = append(out, *a)
		}
	}
	return out, nil
}

// OutcomeRequest is the order a stored money outcome names; ErrNotFound when it names none.
func OutcomeRequest(ctx context.Context, tx pgx.Tx, outcomeID string) (string, error) {
	var id *string
	err := tx.QueryRow(ctx, `SELECT request_id::text FROM payment_outcome WHERE outcome_id = $1`, outcomeID).Scan(&id)
	if err != nil {
		return "", translate(err)
	}
	if id == nil {
		return "", ErrNotFound
	}
	return *id, nil
}
