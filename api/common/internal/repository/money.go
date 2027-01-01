package repository

import (
	"context"
	"encoding/json"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// StartPayment creates the pending charge of an order, or points a pending
// one at a new checkout reference, and records the attempt with its amount.
func StartPayment(ctx context.Context, tx pgx.Tx, requestID, reference, currency string, amount int64) (string, error) {
	return StartPaymentVia(ctx, tx, requestID, reference, currency, amount, "paystack")
}

// StartPaymentVia is StartPayment for a named provider; a pending payment
// moves to the provider of its newest checkout.
func StartPaymentVia(ctx context.Context, tx pgx.Tx, requestID, reference, currency string, amount int64, provider string) (string, error) {
	// One statement: the attempt is recorded only when the payment took the new reference (a payment no longer pending
	// keeps its own, and its attempt is the one it already has). A data-modifying CTE runs whether or not it is read.
	var ref string
	err := tx.QueryRow(ctx, `WITH p AS (
			INSERT INTO payment (request_id, state, reference, currency, amount_cents, provider) VALUES ($1, 'pending', $2, $3, $4, $5)
			ON CONFLICT (request_id) DO UPDATE SET
				reference = CASE WHEN payment.state = 'pending' THEN EXCLUDED.reference ELSE payment.reference END,
				amount_cents = CASE WHEN payment.state = 'pending' THEN EXCLUDED.amount_cents ELSE payment.amount_cents END,
				provider = CASE WHEN payment.state = 'pending' THEN EXCLUDED.provider ELSE payment.provider END,
				last_verification_at = CASE WHEN payment.state = 'pending' THEN NULL ELSE payment.last_verification_at END,
				abandoned_at = CASE WHEN payment.state = 'pending' THEN NULL ELSE payment.abandoned_at END,
				updated_at = now()
			RETURNING reference
		), attempt AS (
			INSERT INTO payment_attempt (reference, request_id, amount_cents, currency, provider)
			SELECT $2, $1, $4, $3, $5 FROM p WHERE p.reference = $2
		)
		SELECT reference FROM p`, requestID, reference, currency, amount, provider).Scan(&ref)
	return ref, err
}

// PayFacts reads what a checkout starts from in one round trip: the order's shipment (when it ships) and how many
// checkouts it has had.
func PayFacts(ctx context.Context, tx pgx.Tx, requestID string, withShipment bool) (*model.Shipment, int, error) {
	b := &pgx.Batch{}
	if withShipment {
		queueShipment(b, requestID)
	}
	b.Queue(`SELECT count(*) FROM payment_attempt WHERE request_id = $1`, requestID)
	br := tx.SendBatch(ctx, b)
	defer br.Close()
	var sh *model.Shipment
	if withShipment {
		var err error
		if sh, err = readShipment(br); err != nil {
			return nil, 0, err
		}
	}
	var n int
	if err := br.QueryRow().Scan(&n); err != nil {
		return nil, 0, err
	}
	return sh, n, br.Close()
}

// FinishCheckout records what a started checkout carries (its shipping and insurance, on the attempt and the pending
// payment) and its fingerprint, in one round trip.
func FinishCheckout(ctx context.Context, tx pgx.Tx, requestID, reference string, shipping, insurance int64, fingerprint string) error {
	b := &pgx.Batch{}
	b.Queue(`UPDATE payment_attempt SET shipping_cents = $2, insurance_cents = $3 WHERE reference = $1`, reference, shipping, insurance)
	b.Queue(`UPDATE payment SET shipping_cents = $2, insurance_cents = $3 WHERE request_id = $1 AND state = 'pending'`, requestID, shipping, insurance)
	b.Queue(`UPDATE payment_attempt SET fingerprint = $2 WHERE reference = $1`, reference, fingerprint)
	return tx.SendBatch(ctx, b).Close()
}

// SetPaymentCheckout records the hosted checkout a provider opened for an attempt.
func SetPaymentCheckout(ctx context.Context, tx pgx.Tx, reference, checkoutID, checkoutURL string) error {
	_, err := tx.Exec(ctx, setPaymentCheckoutSQL, reference, checkoutID, checkoutURL)
	return err
}

const setPaymentCheckoutSQL = `UPDATE payment_attempt SET checkout_id = $2, checkout_url = $3 WHERE reference = $1`

// QueueSetPaymentCheckout is SetPaymentCheckout as a statement of a batch.
func QueueSetPaymentCheckout(b *pgx.Batch, reference, checkoutID, checkoutURL string) {
	b.Queue(setPaymentCheckoutSQL, reference, checkoutID, checkoutURL)
}

// PaymentAttemptCheckout is the provider and hosted checkout id behind a reference.
func PaymentAttemptCheckout(ctx context.Context, tx pgx.Tx, reference string) (provider, checkoutID string, err error) {
	var id *string
	err = tx.QueryRow(ctx, `SELECT provider, checkout_id FROM payment_attempt WHERE reference = $1`, reference).Scan(&provider, &id)
	if id != nil {
		checkoutID = *id
	}
	return provider, checkoutID, translate(err)
}

// PaymentAttemptStartedAt is when the checkout behind a reference was started; pgx.ErrNoRows when none is recorded.
func PaymentAttemptStartedAt(ctx context.Context, tx pgx.Tx, reference string) (time.Time, error) {
	var at time.Time
	err := tx.QueryRow(ctx, `SELECT created_at FROM payment_attempt WHERE reference = $1`, reference).Scan(&at)
	return at, err
}

// CountPaymentAttempts counts an order's checkout references so far.
func CountPaymentAttempts(ctx context.Context, tx pgx.Tx, requestID string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM payment_attempt WHERE request_id = $1`, requestID).Scan(&n)
	return n, err
}

// PaymentAttemptAmount is what the checkout behind a reference was started
// for: a charge settles against it, never the current quote.
func PaymentAttemptAmount(ctx context.Context, tx pgx.Tx, reference string) (int64, string, error) {
	var amount int64
	var currency string
	err := tx.QueryRow(ctx, `SELECT amount_cents, currency FROM payment_attempt WHERE reference = $1`, reference).Scan(&amount, &currency)
	return amount, currency, translate(err)
}

// PendingPaymentReferences returns a bounded mix of never-checked and due-for-retry
// Apparule checkout attempts. Current and superseded references are included only
// while their order remains quoted and its payment remains pending.
func PendingPaymentReferences(ctx context.Context, tx pgx.Tx, limit int) ([]string, error) {
	if limit < 1 {
		return []string{}, nil
	}
	rows, err := tx.Query(ctx, `WITH eligible AS (
			SELECT a.reference, a.created_at, a.last_verification_at
			FROM payment_attempt a JOIN payment p ON p.request_id = a.request_id
			JOIN request r ON r.id = a.request_id
			WHERE p.provider = 'paystack' AND p.state = 'pending' AND r.status = 'quoted' AND left(a.reference, 4) = 'apr_'
		), recent AS (
			SELECT reference, created_at, last_verification_at FROM eligible
			WHERE last_verification_at IS NULL AND created_at >= now() - interval '1 day'
			AND created_at < now() - interval '1 minute'
			ORDER BY created_at DESC, reference
			LIMIT $1
		), stale AS (
			SELECT reference, created_at, last_verification_at FROM eligible
			WHERE last_verification_at IS NULL AND created_at < now() - interval '1 day'
			ORDER BY created_at, reference
			LIMIT $1
		), retries AS (
			SELECT reference, created_at, last_verification_at FROM eligible
			WHERE last_verification_at < now() - interval '30 minutes'
			ORDER BY last_verification_at, created_at DESC, reference
			LIMIT $1
		)
		SELECT reference FROM (
			SELECT reference, 0 AS priority, created_at, last_verification_at FROM (
				SELECT reference, created_at, last_verification_at FROM recent
					ORDER BY created_at DESC, reference
				LIMIT CASE WHEN $1 > 1 THEN greatest($1 - 2 * greatest(1, $1 / 10), 0) ELSE $1 END
			) current_attempts
			UNION ALL
			SELECT reference, 1 AS priority, created_at, last_verification_at FROM (
				SELECT reference, created_at, last_verification_at FROM stale
				ORDER BY created_at, reference
				LIMIT CASE WHEN $1 > 1 THEN greatest(1, $1 / 10) ELSE 0 END
			) reserved_stale
			UNION ALL
			SELECT reference, 2 AS priority, created_at, last_verification_at FROM (
				SELECT reference, created_at, last_verification_at FROM retries
				ORDER BY last_verification_at, created_at DESC, reference
				LIMIT CASE WHEN $1 > 1 THEN greatest(1, $1 / 10) ELSE 0 END
			) reserved_retries
			UNION ALL
			SELECT reference, 3 AS priority, created_at, last_verification_at FROM (
				SELECT reference, created_at, last_verification_at FROM recent
					ORDER BY created_at DESC, reference
				OFFSET CASE WHEN $1 > 1 THEN greatest($1 - 2 * greatest(1, $1 / 10), 0) ELSE $1 END
				LIMIT $1
			) additional_current_attempts
			UNION ALL
			SELECT reference, 4 AS priority, created_at, last_verification_at FROM (
				SELECT reference, created_at, last_verification_at FROM stale
				ORDER BY created_at, reference
				OFFSET CASE WHEN $1 > 1 THEN greatest(1, $1 / 10) ELSE 0 END
				LIMIT $1
			) additional_stale_attempts
			UNION ALL
			SELECT reference, 5 AS priority, created_at, last_verification_at FROM (
				SELECT reference, created_at, last_verification_at FROM retries
				ORDER BY last_verification_at, created_at DESC, reference
				OFFSET CASE WHEN $1 > 1 THEN greatest(1, $1 / 10) ELSE 0 END
				LIMIT $1
			) additional_retry_attempts
		) candidates
			ORDER BY priority, last_verification_at NULLS FIRST, created_at DESC, reference
		LIMIT $1`, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var refs []string
	for rows.Next() {
		var ref string
		if err := rows.Scan(&ref); err != nil {
			return nil, err
		}
		refs = append(refs, ref)
	}
	return refs, rows.Err()
}

// ClaimPaymentVerification atomically throttles a reference across return
// requests, sweep workers and application instances.
func ClaimPaymentVerification(ctx context.Context, tx pgx.Tx, reference string) (bool, error) {
	return ClaimPaymentVerificationWithin(ctx, tx, reference, time.Minute)
}

// ClaimVerification reads, in one round trip, what a customer's payment check starts from: the order behind the
// reference, the provider and hosted checkout of its attempt, and the claim on verifying it. The window of a claim is
// the provider's (Stripe's session read is cheap and the app polls it every few seconds; any other waits a minute).
// The claim is made before the caller has checked who asks; a caller that then refuses returns an error, which rolls
// the claim back with the rest of the transaction.
func ClaimVerification(ctx context.Context, tx pgx.Tx, reference string) (o *OrderRow, provider, checkoutID string, claimed bool, err error) {
	b := &pgx.Batch{}
	b.Queue(`SELECT `+orderCols+orderFrom+`
		WHERE r.id = (SELECT a.request_id FROM payment_attempt a WHERE a.reference = $1)`, reference)
	b.Queue(`SELECT provider, checkout_id FROM payment_attempt WHERE reference = $1`, reference)
	b.Queue(`WITH claimed AS (
			UPDATE payment_attempt a SET last_verification_at = now()
			FROM payment p JOIN request r ON r.id = p.request_id
			WHERE a.reference = $1 AND p.reference = a.reference AND p.request_id = a.request_id
			AND p.state = 'pending' AND r.status = 'quoted'
			AND (a.last_verification_at IS NULL OR a.last_verification_at < now() - make_interval(secs => CASE WHEN a.provider = 'stripe' THEN 2 ELSE 60 END))
			RETURNING p.request_id
		)
		UPDATE payment p SET last_verification_at = now()
		FROM claimed c WHERE p.request_id = c.request_id`, reference)
	br := tx.SendBatch(ctx, b)
	defer br.Close()
	if o, err = scanOrder(br.QueryRow()); err != nil {
		return nil, "", "", false, err
	}
	var id *string
	if err = br.QueryRow().Scan(&provider, &id); err != nil {
		return nil, "", "", false, translate(err)
	}
	if id != nil {
		checkoutID = *id
	}
	tag, err := br.Exec()
	if err != nil {
		return nil, "", "", false, err
	}
	return o, provider, checkoutID, tag.RowsAffected() == 1, br.Close()
}

// ClaimPaymentVerificationWithin is ClaimPaymentVerification with the window
// the provider's own limits allow: Stripe's session read is cheap and the app
// polls it every few seconds.
func ClaimPaymentVerificationWithin(ctx context.Context, tx pgx.Tx, reference string, window time.Duration) (bool, error) {
	tag, err := tx.Exec(ctx, `WITH claimed AS (
			UPDATE payment_attempt a SET last_verification_at = now()
			FROM payment p JOIN request r ON r.id = p.request_id
			WHERE a.reference = $1 AND p.reference = a.reference AND p.request_id = a.request_id
			AND p.state = 'pending' AND r.status = 'quoted'
			AND (a.last_verification_at IS NULL OR a.last_verification_at < now() - make_interval(secs => $2))
			RETURNING p.request_id
		)
		UPDATE payment p SET last_verification_at = now()
		FROM claimed c WHERE p.request_id = c.request_id`, reference, window.Seconds())
	return tag.RowsAffected() == 1, err
}

// ClaimPendingPaymentAttempt coordinates sweep work per retained reference,
// including superseded attempts, using a DB conditional update.
func ClaimPendingPaymentAttempt(ctx context.Context, tx pgx.Tx, reference string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE payment_attempt a SET last_verification_at = now()
		FROM payment p JOIN request r ON r.id = p.request_id
		WHERE a.reference = $1 AND left(a.reference, 4) = 'apr_' AND p.request_id = a.request_id
		AND p.provider = 'paystack' AND p.state = 'pending' AND r.status = 'quoted'
		AND (a.last_verification_at IS NULL OR a.last_verification_at < now() - interval '30 minutes')`, reference)
	return tag.RowsAffected() == 1, err
}

// SettlePayment moves a pending payment to held under the reference that
// settled. It reports false when the payment was not pending, so a second
// charge never books escrow twice.
func SettlePayment(ctx context.Context, tx pgx.Tx, requestID string, reference *string, fee *int64, providerRef *string, paidAt *time.Time) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE payment SET state = 'held', reference = coalesce($2, reference),
		platform_fee_cents = coalesce($3, platform_fee_cents), provider_ref = coalesce($4, provider_ref), paid_at = $5, updated_at = now()
		WHERE request_id = $1 AND state = 'pending'`, requestID, reference, fee, providerRef, paidAt)
	return tag.RowsAffected() > 0, err
}

// PaidAndBookedAt is when the provider says an order was paid (nil where commerce sent no time) and when its charge was first booked.
func PaidAndBookedAt(ctx context.Context, tx pgx.Tx, requestID string) (paidAt, bookedAt *time.Time, err error) {
	err = tx.QueryRow(ctx, `SELECT (SELECT paid_at FROM payment WHERE request_id = $1),
		(SELECT min(created_at) FROM payment_outcome WHERE request_id = $1 AND kind = 'charge_settled' AND attention IS NULL)`, requestID).Scan(&paidAt, &bookedAt)
	return paidAt, bookedAt, err
}

// SetPaymentState moves a payment, optionally recording the fee and the
// provider's transaction id.
func SetPaymentState(ctx context.Context, tx pgx.Tx, requestID, state string, fee *int64, providerRef *string) error {
	_, err := tx.Exec(ctx, `UPDATE payment SET state = $2, platform_fee_cents = coalesce($3, platform_fee_cents),
		provider_ref = coalesce($4, provider_ref), updated_at = now() WHERE request_id = $1`, requestID, state, fee, providerRef)
	return err
}

// AddPaymentRefund records a partial refund that went back to the shopper.
func AddPaymentRefund(ctx context.Context, tx pgx.Tx, requestID string, cents int64) error {
	_, err := tx.Exec(ctx, `UPDATE payment SET refunded_cents = refunded_cents + $2, updated_at = now() WHERE request_id = $1`, requestID, cents)
	return err
}

func UpsertPayout(ctx context.Context, tx pgx.Tx, requestID, designerID, currency, state string, amount int64, transferRef *string) error {
	_, err := tx.Exec(ctx, `INSERT INTO payout (request_id, designer_id, amount_cents, currency, state, provider_transfer_ref)
		VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (request_id) DO UPDATE SET state = EXCLUDED.state, amount_cents = EXCLUDED.amount_cents,
			provider_transfer_ref = coalesce(EXCLUDED.provider_transfer_ref, payout.provider_transfer_ref), updated_at = now()`,
		requestID, designerID, amount, currency, state, transferRef)
	return err
}

// UpsertPaidPayout records a payout whose transfer is final the moment it is made (a Stripe transfer, or a Paystack
// one that answered success): paid, and confirmed, so no later result for it can fail it.
func UpsertPaidPayout(ctx context.Context, tx pgx.Tx, requestID, designerID, currency string, amount int64, transferRef, reference *string) error {
	_, err := tx.Exec(ctx, `INSERT INTO payout (request_id, designer_id, amount_cents, currency, state, provider_transfer_ref, transfer_status, transfer_reference)
		VALUES ($1, $2, $3, $4, 'paid', $5, 'success', $6)
		ON CONFLICT (request_id) DO UPDATE SET state = 'paid', failure_reason = NULL, amount_cents = EXCLUDED.amount_cents, transfer_status = 'success',
			transfer_reference = coalesce(EXCLUDED.transfer_reference, payout.transfer_reference),
			provider_transfer_ref = coalesce(EXCLUDED.provider_transfer_ref, payout.provider_transfer_ref), updated_at = now()`,
		requestID, designerID, amount, currency, transferRef, reference)
	return err
}

// definitiveFailures are the failure reasons that mean no money left: the only payouts staff may resend.
const definitiveFailures = `('provider_refused', 'account_invalid', 'currency_mismatch', 'transfer_failed', 'balance_insufficient')`

// payoutAttempt is the guard on every change of a payout's state that comes from a provider result: the result must
// name the attempt the row describes (a row with no recorded reference is the first attempt, po_<request id hex>), and
// a payout the provider confirmed (transfer_status success) is final, so a stale or late result never undoes it.
const payoutAttempt = ` AND (NULLIF($2::text, '') IS NULL OR coalesce(transfer_reference, 'po_' || replace(request_id::text, '-', '')) = $2)
	AND (state <> 'paid' OR transfer_status IS DISTINCT FROM 'success')`

// UpsertPendingPayout records a payout whose transfer the provider accepted but has not finished, under the
// reference of the attempt. It never moves a paid payout back: a transfer.success that arrives before the send
// outcome stands.
func UpsertPendingPayout(ctx context.Context, tx pgx.Tx, requestID, designerID, currency, transferStatus string, amount int64, transferRef, reference *string) error {
	_, err := tx.Exec(ctx, `INSERT INTO payout (request_id, designer_id, amount_cents, currency, state, provider_transfer_ref, transfer_status, transfer_reference)
		VALUES ($1, $2, $3, $4, 'pending', $5, $6, $7)
		ON CONFLICT (request_id) DO UPDATE SET state = 'pending', failure_reason = NULL, amount_cents = EXCLUDED.amount_cents, transfer_status = EXCLUDED.transfer_status,
			transfer_reference = EXCLUDED.transfer_reference,
			provider_transfer_ref = coalesce(EXCLUDED.provider_transfer_ref, payout.provider_transfer_ref), updated_at = now()
		WHERE payout.state <> 'paid'`, requestID, designerID, amount, currency, transferRef, transferStatus, reference)
	return err
}

// ConfirmPayout moves a pending payout to paid when the provider finishes the transfer of that attempt, and returns
// it. It reports false when no payout of that attempt was pending (already paid or failed, another attempt, or not
// recorded yet).
func ConfirmPayout(ctx context.Context, tx pgx.Tx, requestID string, reference, transferRef *string) (amount int64, currency string, ok bool, err error) {
	err = tx.QueryRow(ctx, `UPDATE payout SET state = 'paid', transfer_status = 'success', provider_transfer_ref = coalesce($3, provider_transfer_ref), updated_at = now()
		WHERE request_id = $1 AND state = 'pending'`+payoutAttempt+` RETURNING amount_cents, currency`, requestID, reference, transferRef).Scan(&amount, &currency)
	if err == pgx.ErrNoRows {
		return 0, "", false, nil
	}
	return amount, currency, err == nil, err
}

// PayoutState is the state of an order's payout; "" when none is recorded.
func PayoutState(ctx context.Context, tx pgx.Tx, requestID string) (string, error) {
	var state string
	err := tx.QueryRow(ctx, `SELECT state FROM payout WHERE request_id = $1`, requestID).Scan(&state)
	if err == pgx.ErrNoRows {
		return "", nil
	}
	return state, err
}

// CloseTransferFlag closes the staff item raised for a transfer that waited, once the transfer is final.
func CloseTransferFlag(ctx context.Context, tx pgx.Tx, requestID, note string) error {
	_, err := tx.Exec(ctx, `UPDATE payment_outcome SET resolved_at = now(), resolved_note = $2
		WHERE request_id = $1 AND kind = 'payout_released' AND attention = 'transfer_pending' AND resolved_at IS NULL`, requestID, note)
	return err
}

// FailPayout marks a payout failed when the provider says the transfer of that attempt is dead (failed, reversed,
// abandoned), as the transfer.failed webhook leaves it, keeping its amount. Only a payout of that attempt that the
// provider has not confirmed can fail: a paid one stands. It reports whether a row changed; the staff item closes only
// then.
func FailPayout(ctx context.Context, tx pgx.Tx, requestID string, reference *string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE payout SET state = 'failed', failure_reason = 'transfer_failed', updated_at = now()
		WHERE request_id = $1 AND (state <> 'failed' OR failure_reason IS DISTINCT FROM 'transfer_failed')`+payoutAttempt, requestID, reference)
	if err != nil || tag.RowsAffected() == 0 {
		return false, err
	}
	return true, CloseTransferFlag(ctx, tx, requestID, "transfer is final at the provider and sent no money")
}

// FailPayoutFromEvent is FailPayout for the transfer.failed webhook and a refused send: it records the failure even when
// no payout row exists yet. A payout the provider confirmed, or another attempt, is left alone.
func FailPayoutFromEvent(ctx context.Context, tx pgx.Tx, requestID, designerID, currency, failure string, reference, transferRef *string) (bool, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO payout (request_id, designer_id, amount_cents, currency, state, provider_transfer_ref, transfer_reference, failure_reason)
		VALUES ($1, $2, 0, $3, 'failed', $4, $5, $6)
		ON CONFLICT (request_id) DO UPDATE SET state = 'failed', failure_reason = EXCLUDED.failure_reason,
			provider_transfer_ref = coalesce(EXCLUDED.provider_transfer_ref, payout.provider_transfer_ref), updated_at = now()
		WHERE (payout.state <> 'failed' OR (EXCLUDED.failure_reason IN `+definitiveFailures+` AND payout.failure_reason IS DISTINCT FROM EXCLUDED.failure_reason))
			AND (NULLIF($5::text, '') IS NULL OR coalesce(payout.transfer_reference, 'po_' || replace(payout.request_id::text, '-', '')) = $5)
			AND (payout.state <> 'paid' OR payout.transfer_status IS DISTINCT FROM 'success')`, requestID, designerID, currency, transferRef, reference, failure)
	return err == nil && tag.RowsAffected() > 0, err
}

// FlagStalePayouts flags, for a human, each payout still pending after the wait, once; it returns the orders.
func FlagStalePayouts(ctx context.Context, tx pgx.Tx, wait time.Duration) ([]string, error) {
	return ids(ctx, tx, `UPDATE payment_outcome o SET attention = 'transfer_pending', reason = 'transfer_pending_timeout'
		FROM payout y WHERE o.kind = 'payout_released' AND o.request_id = y.request_id AND y.state = 'pending'
			AND y.updated_at < now() - make_interval(secs => $1) AND o.attention IS NULL AND o.resolved_at IS NULL
		RETURNING o.request_id::text`, wait.Seconds())
}

// ── Provider events (S-12) ──────────────────────────────────────────────

// ProviderEventFields are the fields of a provider's event data that the
// money flow reads (commerce's settle and ads handlers, the late-duplicate
// check). Nothing else is stored or passed on, so no payer's name, email,
// phone, card or bank account stays behind (flows/auth.md §4).
var ProviderEventFields = []string{"amount", "currency", "domain", "fees", "id", "provider_ref", "reference", "requested_amount", "status", "transfer_code"}

// MoneyFields is a provider's event data with only ProviderEventFields; data
// that is not an object becomes {}.
func MoneyFields(data json.RawMessage) json.RawMessage {
	var all map[string]json.RawMessage
	if err := json.Unmarshal(data, &all); err != nil || all == nil {
		return json.RawMessage(`{}`)
	}
	kept := make(map[string]json.RawMessage, len(ProviderEventFields))
	for _, k := range ProviderEventFields {
		if v, ok := all[k]; ok {
			kept[k] = v
		}
	}
	out, _ := json.Marshal(kept)
	return out
}

// ScrubProviderEvents cuts every stored event down to ProviderEventFields;
// it returns how many rows still carried more.
func ScrubProviderEvents(ctx context.Context, tx pgx.Tx) (int64, error) {
	tag, err := tx.Exec(ctx, `UPDATE provider_event SET payload = (SELECT coalesce(jsonb_object_agg(k, v), '{}'::jsonb)
			FROM jsonb_each(CASE jsonb_typeof(payload) WHEN 'object' THEN payload ELSE '{}' END) AS e(k, v) WHERE k = ANY($1))
		WHERE jsonb_typeof(payload) <> 'object'
			OR EXISTS (SELECT 1 FROM jsonb_object_keys(payload) k WHERE k <> ALL($1))`, ProviderEventFields)
	return tag.RowsAffected(), err
}

// InsertProviderEvent stores a webhook once, with only its MoneyFields; a
// redelivery returns the existing row's id and stored = false.
func InsertProviderEvent(ctx context.Context, tx pgx.Tx, provider, key, event string, payload json.RawMessage) (id string, receivedAt time.Time, stored bool, err error) {
	err = tx.QueryRow(ctx, `INSERT INTO provider_event (provider, provider_key, event, payload) VALUES ($1, $2, $3, $4)
		ON CONFLICT (provider, provider_key) DO NOTHING RETURNING id, received_at`, provider, key, event, []byte(MoneyFields(payload))).Scan(&id, &receivedAt)
	if err == pgx.ErrNoRows {
		err = tx.QueryRow(ctx, `SELECT id, received_at FROM provider_event WHERE provider = $1 AND provider_key = $2`, provider, key).Scan(&id, &receivedAt)
		return id, receivedAt, false, err
	}
	return id, receivedAt, true, err
}

// ProviderEventUnsettled reports whether a stored provider event has had no decision applied for at least olderThan:
// commerce's answer to it was lost (a refused or dropped push), so sending it to commerce again is what settles it.
func ProviderEventUnsettled(ctx context.Context, tx pgx.Tx, id string, olderThan time.Duration) (bool, error) {
	var unsettled bool
	err := tx.QueryRow(ctx, `SELECT processed_at IS NULL AND received_at < now() - make_interval(secs => $2)
		FROM provider_event WHERE id = $1`, id, olderThan.Seconds()).Scan(&unsettled)
	if err == pgx.ErrNoRows {
		return false, nil
	}
	return unsettled, err
}

func MarkProviderEvent(ctx context.Context, tx pgx.Tx, id, outcome string) error {
	_, err := tx.Exec(ctx, `UPDATE provider_event SET processed_at = now(), outcome = $2 WHERE id = $1`, id, outcome)
	return err
}

// AcknowledgeDuplicateProviderEvent marks a validated late duplicate charge
// as processed without recording another payment outcome. The event payload,
// original checkout attempt, and held payment must all describe the same
// successful Paystack transaction.
func AcknowledgeDuplicateProviderEvent(ctx context.Context, tx pgx.Tx, eventID, requestID, reference, providerRef string, amount int64, currency string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE provider_event e SET processed_at = now(), outcome = 'charge_duplicate'
		FROM payment p JOIN request r ON r.id = p.request_id
		JOIN payment_attempt a ON a.request_id = p.request_id AND a.reference = $3
		WHERE e.id = $1 AND e.provider = 'paystack' AND e.event = 'charge.success' AND e.processed_at IS NULL
		AND e.payload->>'status' = 'success' AND e.payload->>'reference' = $3
		AND e.payload->>'id' = $4 AND e.payload->'amount' = to_jsonb($5::bigint)
		AND e.payload->>'currency' = $6
		AND p.request_id = $2 AND p.provider = 'paystack' AND p.state = 'held' AND r.status = 'paid'
		AND p.reference = $3 AND p.provider_ref = $4 AND p.amount_cents = $5 AND p.currency = $6
		AND a.amount_cents = $5 AND a.currency = $6`, eventID, requestID, reference, providerRef, amount, currency)
	return tag.RowsAffected() == 1, err
}

// ── Outcomes and the ledger (§5.2, §6.3) ────────────────────────────────

type LedgerLine struct {
	Account string `json:"account"`
	Amount  int64  `json:"amount"`
}

// RecordOutcome stores a commerce decision once. It reports false when the
// outcome was already stored (a redelivery).
func RecordOutcome(ctx context.Context, tx pgx.Tx, outcomeID, kind string, requestID, designerID, reason *string, payload json.RawMessage) (bool, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO payment_outcome (outcome_id, kind, request_id, designer_id, reason, payload)
		VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (outcome_id) DO NOTHING`, outcomeID, kind, requestID, designerID, reason, []byte(payload))
	return tag.RowsAffected() > 0, err
}

// CloseOutcome closes a stored outcome that needs nobody, the queue deals with it.
func CloseOutcome(ctx context.Context, tx pgx.Tx, outcomeID string) error {
	_, err := tx.Exec(ctx, `UPDATE payment_outcome SET resolved_at = now() WHERE outcome_id = $1 AND resolved_at IS NULL`, outcomeID)
	return err
}

// FlagOutcome marks a stored outcome for a human (refund_needed).
func FlagOutcome(ctx context.Context, tx pgx.Tx, outcomeID, attention, reason string) error {
	_, err := tx.Exec(ctx, `UPDATE payment_outcome SET attention = $2, reason = coalesce(reason, $3) WHERE outcome_id = $1`,
		outcomeID, attention, reason)
	return err
}

// FlagOutcomeAs marks a stored outcome for a human and says why, replacing the
// reason it was stored with.
func FlagOutcomeAs(ctx context.Context, tx pgx.Tx, outcomeID, attention, reason string) error {
	_, err := tx.Exec(ctx, `UPDATE payment_outcome SET attention = $2, reason = $3 WHERE outcome_id = $1`, outcomeID, attention, reason)
	return err
}

// RecordUnappliedOutcome keeps an outcome common could not apply, flagged
// not_applied; one already stored is left as it is.
func RecordUnappliedOutcome(ctx context.Context, tx pgx.Tx, outcomeID, kind string, requestID, designerID, reason *string, payload json.RawMessage) error {
	_, err := tx.Exec(ctx, `INSERT INTO payment_outcome (outcome_id, kind, request_id, designer_id, reason, payload, attention)
		VALUES ($1, $2, $3, $4, $5, $6, 'not_applied') ON CONFLICT (outcome_id) DO NOTHING`,
		outcomeID, kind, requestID, designerID, reason, []byte(payload))
	return err
}

// AppendLedger appends an outcome's lines; the deferred trigger rejects the
// transaction at commit if they don't sum to zero.
func AppendLedger(ctx context.Context, tx pgx.Tx, outcomeID, requestID, currency string, lines []LedgerLine) error {
	batch := &pgx.Batch{}
	for _, l := range lines {
		batch.Queue(`INSERT INTO ledger_entry (outcome_id, request_id, account, amount, currency) VALUES ($1, $2, $3, $4, $5)`,
			outcomeID, requestID, l.Account, l.Amount, currency)
	}
	return tx.SendBatch(ctx, batch).Close()
}

// LedgerBalance sums an account of the ledger (the money invariant test).
func LedgerBalance(ctx context.Context, tx pgx.Tx, account string) (int64, error) {
	var n int64
	err := tx.QueryRow(ctx, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE account = $1`, account).Scan(&n)
	return n, err
}

// Movement is one provider-facing movement for reconciliation (§6.4).
type Movement struct {
	RequestID   string `json:"request_id"`
	Kind        string `json:"kind"`
	Reference   string `json:"reference"`
	ProviderRef string `json:"provider_ref,omitempty"`
	Amount      struct {
		Amount   int64  `json:"amount"`
		Currency string `json:"currency"`
	} `json:"amount"`
	At time.Time `json:"at"`
}

// Movements lists the charges, payouts and refunds recorded in a window.
func Movements(ctx context.Context, tx pgx.Tx, from, to time.Time) ([]Movement, error) {
	rows, err := tx.Query(ctx, `SELECT o.request_id::text,
			CASE o.kind WHEN 'charge_settled' THEN 'charge' WHEN 'payout_released' THEN 'payout' ELSE 'refund' END,
			coalesce(o.payload->>'reference', o.payload->>'provider_ref', ''),
			coalesce(o.payload->>'provider_ref', ''),
			(o.payload->'amount'->>'amount')::bigint, o.payload->'amount'->>'currency', o.created_at
		FROM payment_outcome o
		WHERE o.kind IN ('charge_settled', 'payout_released', 'refund_issued') AND o.created_at >= $1 AND o.created_at < $2
		ORDER BY o.created_at`, from, to)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*Movement, error) {
		var m Movement
		err := r.Scan(&m.RequestID, &m.Kind, &m.Reference, &m.ProviderRef, &m.Amount.Amount, &m.Amount.Currency, &m.At)
		m.At = m.At.UTC()
		return &m, err
	})
}

// ── Earnings (pages.md B9) ──────────────────────────────────────────────

// Earnings derives a designer's balance, pending escrow, frozen escrow and
// history from stored payments and payouts. A held payment counts as pending
// until the order is disputed, then as frozen; a dispute settled in part
// counts only what is left for the designer after the refund.
func Earnings(ctx context.Context, tx pgx.Tx, designerID string, releaseAfter time.Duration) (*model.Earnings, error) {
	e := &model.Earnings{Transactions: []model.EarningsEntry{}}
	rows, err := tx.Query(ctx, `SELECT r.id, r.order_number, p.state, p.currency, p.amount_cents - p.shipping_cents, p.platform_fee_cents,
			po.provider_transfer_ref, po.state,
			coalesce(po.transfer_status = 'otp', false),
			coalesce((SELECT max(created_at) FROM order_event ev WHERE ev.request_id = r.id AND ev.kind = 'paid'), p.created_at),
			coalesce(po.updated_at, p.updated_at), r.status, coalesce(r.carrier_delivered_at, r.shipped_at), r.refund_cents, p.refunded_cents, p.chargeback
		FROM payment p JOIN request r ON r.id = p.request_id LEFT JOIN payout po ON po.request_id = r.id
		WHERE r.designer_id = $1 AND p.state IN ('held', 'released')`, designerID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	type line struct {
		id, number, state, currency, status, chargeback, payoutState string
		otpHeld                                                      bool
		amount, net, fee, refunded                                   int64
		transferRef                                                  *string
		paidAt, releasedAt                                           time.Time
		shippedAt                                                    *time.Time
	}
	var lines []line
	for rows.Next() {
		var l line
		var payoutState *string
		var agreed int64
		var chargebackState *string
		if err := rows.Scan(&l.id, &l.number, &l.state, &l.currency, &l.amount, &l.fee, &l.transferRef, &payoutState, &l.otpHeld, &l.paidAt, &l.releasedAt,
			&l.status, &l.shippedAt, &agreed, &l.refunded, &chargebackState); err != nil {
			return nil, err
		}
		if chargebackState != nil {
			l.chargeback = *chargebackState
		}
		if payoutState != nil {
			l.payoutState = *payoutState
		}
		if l.state == "held" {
			// Not paid out yet: what the designer will get is the charge less
			// what a settlement already gave back, less the fee on the rest.
			agreed = max(agreed, l.refunded)
			if agreed > 0 && agreed < l.amount {
				l.fee = l.fee * (l.amount - agreed) / l.amount
				l.refunded = agreed
			}
		}
		l.net = l.amount - l.refunded - l.fee
		lines = append(lines, l)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	// The headline totals are in the currency of the designer's newest
	// payment; a ledger row in another currency keeps its own currency and
	// joins no total.
	var newest time.Time
	for _, l := range lines {
		if l.paidAt.After(newest) {
			newest, e.Currency = l.paidAt, l.currency
		}
	}
	for _, l := range lines {
		ref := "#" + l.number
		if l.state == "held" {
			entry := model.EarningsEntry{ID: "txn-held-" + l.id, Kind: "escrow_held", AmountCents: l.net,
				Currency: l.currency, OrderNumber: ref, CreatedAt: l.paidAt}
			frozen := l.status == "disputed" || l.chargeback == "open"
			if frozen {
				entry.ID, entry.Kind = "txn-frozen-"+l.id, "escrow_frozen"
			} else if l.status == "shipped" && l.shippedAt != nil {
				at := l.shippedAt.Add(releaseAfter)
				entry.ReleaseAt = &at
			}
			if l.currency == e.Currency {
				if frozen {
					e.FrozenCents += l.net
				} else {
					e.PendingCents += l.net
				}
			}
			e.Transactions = append(e.Transactions, entry)
			continue
		}
		// Paid out once the provider accepts the transfer (live payouts land the next working day): the money is
		// in the balance and the entry says it was sent. Only a transfer held for an OTP is not sent: it stays
		// pending, and reads Processing, until a person finishes it.
		held := l.payoutState == "pending" && l.otpHeld
		failed := l.payoutState == "failed"
		if l.currency == e.Currency && !failed {
			if held {
				e.PendingCents += l.net
			} else {
				e.BalanceCents += l.net
			}
		}
		payout := model.EarningsEntry{ID: "txn-payout-" + l.id, Kind: "payout", AmountCents: l.net, Currency: l.currency, OrderNumber: ref,
			ProviderRef: l.transferRef, CreatedAt: l.releasedAt}
		switch {
		case held:
			payout.State = "pending"
		case failed:
			// No money left: it is not in the balance, and staff resend it.
			payout.State = "failed"
		case l.payoutState == "pending":
			payout.State = "sent"
		}
		e.Transactions = append(e.Transactions, payout,
			model.EarningsEntry{ID: "txn-fee-" + l.id, Kind: "fee_line", AmountCents: -l.fee, Currency: l.currency, OrderNumber: ref,
				CreatedAt: l.releasedAt})
		if l.refunded > 0 {
			e.Transactions = append(e.Transactions, model.EarningsEntry{ID: "txn-refund-" + l.id, Kind: "refund", AmountCents: -l.refunded,
				Currency: l.currency, OrderNumber: ref, CreatedAt: l.releasedAt})
		}
	}
	sortEntries(e.Transactions)
	return e, nil
}

func sortEntries(list []model.EarningsEntry) {
	for i := 1; i < len(list); i++ {
		for j := i; j > 0 && list[j].CreatedAt.After(list[j-1].CreatedAt); j-- {
			list[j], list[j-1] = list[j-1], list[j]
		}
	}
}

// PaymentByProviderRef finds the order a provider's transaction id (a Paystack
// transaction, a Stripe payment intent) or a checkout reference belongs to.
func PaymentByProviderRef(ctx context.Context, tx pgx.Tx, providerRef, reference string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT request_id::text FROM payment WHERE (provider_ref = $1 AND $1 <> '') OR (reference = $2 AND $2 <> '') LIMIT 1`,
		providerRef, reference).Scan(&id)
	return id, translate(err)
}

// SetChargeback records where a card dispute stands on a payment.
func SetChargeback(ctx context.Context, tx pgx.Tx, requestID, state string) error {
	_, err := tx.Exec(ctx, `UPDATE payment SET chargeback = $2, chargeback_at = now(), updated_at = now() WHERE request_id = $1`, requestID, state)
	return err
}

// BeginPayoutResend moves a failed payout to a new attempt in one guarded update: only a payout that failed for a
// reason that sent no money begins one, and only once, so a double click begins none. It returns the attempt number n
// (the transfer reference is po_<request>_<n>) and the reference of the attempt that failed. ambiguous reports a failed
// payout whose failure may have gone out (staff check at the provider first).
func BeginPayoutResend(ctx context.Context, tx pgx.Tx, requestID string) (attempt int, previous string, ok bool, err error) {
	err = tx.QueryRow(ctx, `UPDATE payout y SET state = 'pending', failure_reason = NULL, transfer_status = 'resend', resend_count = y.resend_count + 1,
			transfer_reference = 'po_' || replace(y.request_id::text, '-', '') || '_' || (y.resend_count + 1), updated_at = now()
		FROM (SELECT coalesce(transfer_reference, 'po_' || replace(request_id::text, '-', '')) AS previous FROM payout WHERE request_id = $1) old
		WHERE y.request_id = $1 AND y.state = 'failed' AND y.failure_reason IN `+definitiveFailures+` RETURNING y.resend_count, old.previous`, requestID).Scan(&attempt, &previous)
	if err == pgx.ErrNoRows {
		return 0, "", false, nil
	}
	return attempt, previous, err == nil, err
}

// PayoutFailure is a payout's state and why it failed ("" when it did not, or the reason is unknown).
func PayoutFailure(ctx context.Context, tx pgx.Tx, requestID string) (state, reason string, resends int, err error) {
	var r *string
	err = tx.QueryRow(ctx, `SELECT state, failure_reason, resend_count FROM payout WHERE request_id = $1`, requestID).Scan(&state, &r, &resends)
	if err == pgx.ErrNoRows {
		return "", "", 0, nil
	}
	if r != nil {
		reason = *r
	}
	return state, reason, resends, err
}

// ReasonBalanceInsufficient is a payout Stripe refused because the card money behind it is not available yet: nothing was
// sent, and asking again later is the cure.
const ReasonBalanceInsufficient = "balance_insufficient"

// PayoutWait says how a payout refused for want of available money stands: young, its delivery is more recent than
// tellAfter; told, staff already have an open item for the order's failed payout besides this outcome.
func PayoutWait(ctx context.Context, tx pgx.Tx, requestID, outcomeID string, tellAfter time.Duration) (young, told bool, err error) {
	err = tx.QueryRow(ctx, `SELECT coalesce(r.terminal_at > now() - make_interval(secs => $3), false),
			EXISTS (SELECT 1 FROM payment_outcome o WHERE o.request_id = r.id AND o.kind = 'payout_failed'
				AND o.resolved_at IS NULL AND o.outcome_id <> $2)
		FROM request r WHERE r.id = $1`, requestID, outcomeID, tellAfter.Seconds()).Scan(&young, &told)
	return young, told, translate(err)
}

// PayoutAskPending reports whether commerce has yet to answer the newest request for the order's payout, made within
// the window: it may still pay, so staff must not settle or send it beside it. An answer names the request's event.
func PayoutAskPending(ctx context.Context, tx pgx.Tx, requestID string, window time.Duration) (bool, error) {
	var pending bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM order_event e WHERE e.request_id = $1 AND e.kind IN ('payout_retry', 'payout_resend')
		AND e.created_at > now() - make_interval(secs => $2)
		AND NOT EXISTS (SELECT 1 FROM payment_outcome o WHERE o.request_id = e.request_id AND o.kind IN ('payout_failed', 'payout_released', 'refund_failed')
			AND o.payload->>'transition_id' = e.id::text))`, requestID, window.Seconds()).Scan(&pending)
	return pending, err
}

// settledByHand is true of an order (r) whose failed payout staff closed with a note: they settled it another way, so
// nothing asks for it again but their own later resend.
const settledByHand = `EXISTS (SELECT 1 FROM payment_outcome o WHERE o.request_id = r.id AND o.kind = 'payout_failed' AND o.resolved_note IS NOT NULL
	AND NOT EXISTS (SELECT 1 FROM order_event e WHERE e.request_id = r.id AND e.kind = 'payout_resend' AND e.created_at >= o.resolved_at))`

// PayoutSettledByHand reports whether staff settled the order's failed payout another way.
func PayoutSettledByHand(ctx context.Context, tx pgx.Tx, requestID string) (bool, error) {
	var settled bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM request r WHERE r.id = $1 AND `+settledByHand+`)`, requestID).Scan(&settled)
	return settled, err
}

// MovedAfterFailure reports whether a payment that went through is news although its request was first answered with a
// failure: that answer is stored, and no stored outcome names this payment at the provider yet (a later request may
// have found and booked it already).
func MovedAfterFailure(ctx context.Context, tx pgx.Tx, kind, failedKind string, transitionID, campaignID, reference, providerRef *string) (bool, error) {
	if providerRef == nil || *providerRef == "" {
		return false, nil
	}
	var news bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM payment_outcome WHERE kind = $1
			AND (payload->>'transition_id' = $2 OR (campaign_id::text = $3 AND payload->>'reference' = $4)))
		AND NOT EXISTS (SELECT 1 FROM payment_outcome WHERE kind = $5 AND payload->>'provider_ref' = $6)`,
		failedKind, transitionID, campaignID, reference, kind, *providerRef).Scan(&news)
	return news, err
}

// RefundBooked reports whether an outcome already names this refund at the provider.
func RefundBooked(ctx context.Context, tx pgx.Tx, outcomeID string, providerRef *string) (bool, error) {
	var booked bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM payment_outcome WHERE kind = 'refund_issued' AND outcome_id <> $1
		AND payload->>'provider_ref' = NULLIF($2::text, ''))`, outcomeID, providerRef).Scan(&booked)
	return booked, err
}

// SettleFailedPayoutItems closes the order's other open failed-payout items as the one staff just closed: each failed
// try left its own, and one still open could be resent on top of the payment made by hand.
func SettleFailedPayoutItems(ctx context.Context, tx pgx.Tx, requestID, staffID, note string) error {
	_, err := tx.Exec(ctx, `UPDATE payment_outcome SET resolved_at = now(), resolved_note = $2, resolved_by = $3
		WHERE request_id = $1 AND resolved_at IS NULL AND (kind = 'payout_failed' OR (kind = 'mismatch' AND reason = 'transfer_failed'))`,
		requestID, note, staffID)
	return err
}

// CloseFailuresNowPaid closes the open items of an order's or ad charge's failed payout or refund once the money did
// move, so nobody sends it again by hand.
func CloseFailuresNowPaid(ctx context.Context, tx pgx.Tx, failedKind string, requestID, campaignID, reference *string) error {
	_, err := tx.Exec(ctx, `UPDATE payment_outcome SET resolved_at = now()
		WHERE kind = $1 AND resolved_at IS NULL AND (request_id::text = $2 OR (campaign_id::text = $3 AND payload->>'reference' = $4))`,
		failedKind, requestID, campaignID, reference)
	return err
}

// IsDefinitiveFailure says a payout failed for a reason that sent no money.
func IsDefinitiveFailure(reason string) bool {
	switch reason {
	case "provider_refused", "account_invalid", "currency_mismatch", "transfer_failed", ReasonBalanceInsufficient:
		return true
	}
	return false
}

// PayoutAttempt is the attempt number of an order's payout: 0 for the first transfer, n for the nth resend.
func PayoutAttempt(ctx context.Context, tx pgx.Tx, requestID string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT resend_count FROM payout WHERE request_id = $1`, requestID).Scan(&n)
	if err == pgx.ErrNoRows {
		return 0, nil
	}
	return n, err
}

// ReversePayoutLedger appends, under a payout_reversed outcome of its own, the compensating entries of the newest
// payout_released outcome of the failed attempt, found by its transfer reference (the same lines, negated), so the failed attempt nets to nothing and the ledger
// stays append-only. The outcome id derives from the outcome it reverses, so it is stored once. It reports false when
// there was nothing to reverse or it was reversed already.
func ReversePayoutLedger(ctx context.Context, tx pgx.Tx, requestID, failedReference, staffID string, attempt int) (bool, error) {
	var released string
	err := tx.QueryRow(ctx, `SELECT outcome_id::text FROM payment_outcome WHERE request_id = $1 AND kind = 'payout_released'
		AND payload->>'reference' = $2 ORDER BY created_at DESC, outcome_id LIMIT 1`, requestID, failedReference).Scan(&released)
	if err == pgx.ErrNoRows {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	rows, err := tx.Query(ctx, `SELECT account, amount, currency FROM ledger_entry WHERE outcome_id = $1 ORDER BY id`, released)
	if err != nil {
		return false, err
	}
	type line struct {
		account, currency string
		amount            int64
	}
	var lines []line
	for rows.Next() {
		var l line
		if err := rows.Scan(&l.account, &l.amount, &l.currency); err != nil {
			rows.Close()
			return false, err
		}
		lines = append(lines, l)
	}
	rows.Close()
	if err := rows.Err(); err != nil || len(lines) == 0 {
		return false, err
	}
	reversal := uuid.NewSHA1(uuid.NameSpaceURL, []byte("apparule:payout_reversed:"+released)).String()
	payload, _ := json.Marshal(map[string]any{"request_id": requestID, "reverses": released, "staff_id": staffID, "attempt": attempt})
	reason := "payout_resend"
	fresh, err := RecordOutcome(ctx, tx, reversal, "payout_reversed", &requestID, nil, &reason, payload)
	if err != nil || !fresh {
		return false, err
	}
	negated := make([]LedgerLine, len(lines))
	for i, l := range lines {
		negated[i] = LedgerLine{Account: l.account, Amount: -l.amount}
	}
	return true, AppendLedger(ctx, tx, reversal, requestID, lines[0].currency, negated)
}

// CloseFailedPayoutItems closes, with a note and the staff member, the money-queue items of a payout that is being
// resent: its failed outcomes and the flag on the attempt that died.
func CloseFailedPayoutItems(ctx context.Context, tx pgx.Tx, requestID, staffID, note string) error {
	_, err := tx.Exec(ctx, `UPDATE payment_outcome SET resolved_at = now(), resolved_note = $2, resolved_by = $3
		WHERE request_id = $1 AND resolved_at IS NULL
			AND (kind = 'payout_failed' OR (kind = 'mismatch' AND reason = 'transfer_failed') OR attention = 'transfer_pending')`, requestID, note, staffID)
	return err
}

// RefundIssued reports whether a refund Apparule made carries this Paystack refund id: commerce records each refund
// it makes as a refund_issued outcome whose provider_ref is that id.
func RefundIssued(ctx context.Context, tx pgx.Tx, refundID string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM payment_outcome WHERE kind IN ('refund_issued', 'ad_refund_issued') AND payload->>'provider_ref' = $1)`,
		refundID).Scan(&ok)
	return ok && refundID != "", err
}

// ChargeIDKnown says whether a Paystack transaction id belongs to a charge this platform made: an order's payment
// or an ad charge. Ticket orders keep only their own reference, so a ticket's charge is known by that alone.
func ChargeIDKnown(ctx context.Context, tx pgx.Tx, id string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM payment WHERE provider_ref = $1) OR EXISTS (SELECT 1 FROM ad_charge WHERE provider_ref = $1)`, id).Scan(&ok)
	return ok && id != "", err
}

// PayoutReferenceKnown says whether a transfer reference (po_<request id without dashes>[_<attempt>]) names a payout
// this platform holds.
func PayoutReferenceKnown(ctx context.Context, tx pgx.Tx, reference string) (bool, error) {
	rest, ok := strings.CutPrefix(reference, "po_")
	if !ok || len(rest) < 32 {
		return false, nil
	}
	id, err := uuid.Parse(rest[:32])
	if err != nil || len(rest) > 32 && rest[32] != '_' {
		return false, nil
	}
	var known bool
	err = tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM payout WHERE request_id = $1)`, id).Scan(&known)
	return known, err
}
