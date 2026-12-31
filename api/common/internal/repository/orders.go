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

// OrderRow is an order with the ids the service layer needs.
type OrderRow struct {
	model.Order
	CustomerAccountID string
	DesignerAccountID string
	QuotedAt          *time.Time
	ShippedAt         *time.Time
	// CarrierDeliveredAt is a tracked delivery (the shipping work records it); nil until then.
	CarrierDeliveredAt *time.Time
	Reference          *string
	ProviderRef        *string
	RecipientCode      *string
	// The designer's Connect account and the country of their profile, which picks the payout route.
	StripeAccountID *string
	StripeState     string
	// PaymentUpdatedAt is when the checkout was last started; PaymentAbandoned says the provider reported it failed or expired.
	PaymentUpdatedAt *time.Time
	PaymentAbandoned bool
	DesignerCountry  string
	// DesignerKYC is the designer's kyc_state: none, pending, verified or lapsed.
	DesignerKYC string
	// PostThumbKey is the frozen post image; the service signs it into Post.ThumbURL.
	PostThumbKey string
	// shipment is what GetOrderWithShipment read with the order.
	shipment *model.Shipment
}

const orderCols = `r.id, r.order_number, r.post_id, r.post_caption, r.post_thumb_key,
	r.customer_account_id, ca.username, ca.avatar_url,
	r.designer_id, r.designer_account_id, da.username, da.avatar_url,
	r.status, r.notes, r.budget_cents, r.quote_cents, r.currency, r.due_at, to_char(r.target_date, 'YYYY-MM-DD'),
	r.tracking, r.decline_reason, r.dispute_reason, r.dispute_detail, r.delivery, r.snapshot, r.snapshot_id,
	r.quoted_at, r.shipped_at, r.created_at,
	pay.id, pay.provider, pay.state, pay.currency, pay.amount_cents, pay.platform_fee_cents, pay.reference, pay.provider_ref,
	d.recipient_code, r.fabric, r.colour, d.stripe_account_id, d.stripe_state, coalesce(da.profile_location->>'country', ''),
	r.refund_cents, pay.refunded_cents, pay.chargeback, r.carrier_delivered_at, EXISTS (SELECT 1 FROM review rv WHERE rv.request_id = r.id),
	coalesce(pay.shipping_cents, 0), coalesce(pay.insurance_cents, 0), pay.updated_at, pay.abandoned_at IS NOT NULL, d.kyc_state`

const orderFrom = ` FROM request r
	JOIN account ca ON ca.id = r.customer_account_id
	JOIN account da ON da.id = r.designer_account_id
	JOIN designer_profile d ON d.id = r.designer_id
	LEFT JOIN payment pay ON pay.request_id = r.id`

func scanOrder(r pgx.Row) (*OrderRow, error) {
	var o OrderRow
	var postID *string
	var delivery, snapshot []byte
	var snapshotID string
	var disputeReason *string
	var disputeDetail *string
	var payID, payProvider, payState, payCurrency *string
	var payAmount, payFee, payRefunded *int64
	var payChargeback *string
	var payShipping, payInsurance int64
	err := r.Scan(&o.ID, &o.OrderNumber, &postID, &o.Post.Caption, &o.PostThumbKey,
		&o.Customer.ID, &o.Customer.Username, &o.Customer.AvatarURL,
		&o.Designer.ID, &o.DesignerAccountID, &o.Designer.Username, &o.Designer.AvatarURL,
		&o.Status, &o.Notes, &o.BudgetCents, &o.QuoteCents, &o.Currency, &o.DueAt, &o.TargetDate,
		&o.Tracking, &o.DeclineReason, &disputeReason, &disputeDetail, &delivery, &snapshot, &snapshotID,
		&o.QuotedAt, &o.ShippedAt, &o.CreatedAt,
		&payID, &payProvider, &payState, &payCurrency, &payAmount, &payFee, &o.Reference, &o.ProviderRef,
		&o.RecipientCode, &o.Fabric, &o.Colour, &o.StripeAccountID, &o.StripeState, &o.DesignerCountry,
		&o.RefundCents, &payRefunded, &payChargeback, &o.CarrierDeliveredAt, &o.Reviewed,
		&payShipping, &payInsurance, &o.PaymentUpdatedAt, &o.PaymentAbandoned, &o.DesignerKYC)
	if err != nil {
		return nil, translate(err)
	}
	o.CustomerAccountID = o.Customer.ID
	if postID != nil {
		o.Post.ID = *postID
	}
	_ = json.Unmarshal(delivery, &o.Delivery)
	o.Snapshot = model.Snapshot{ID: snapshotID, RequestID: o.ID, CreatedAt: o.CreatedAt}
	_ = json.Unmarshal(snapshot, &o.Snapshot.Values)
	if disputeReason != nil {
		o.Dispute = &model.Dispute{Reason: *disputeReason, Detail: disputeDetail}
	}
	if payID != nil {
		o.Payment = &model.Payment{ID: *payID, RequestID: o.ID, Provider: *payProvider, State: *payState,
			Currency: *payCurrency, AmountCents: *payAmount, PlatformFeeCents: *payFee, ShippingCents: payShipping, InsuranceCents: payInsurance}
		if payRefunded != nil {
			o.Payment.RefundedCents = *payRefunded
		}
		if payChargeback != nil {
			o.Payment.Chargeback = *payChargeback
		}
	}
	o.Events = []model.OrderEvent{}
	return &o, nil
}

// GetOrder reads one order (party only, by RLS) with its timeline: both in one round trip.
func GetOrder(ctx context.Context, tx pgx.Tx, id string) (*OrderRow, error) {
	return readOrder(ctx, tx, id, false, false)
}

// LockOrder reads an order FOR UPDATE (of the request row). The lock, the order and its timeline go out as one batch,
// the lock first, so the reads see what the lock waited for.
func LockOrder(ctx context.Context, tx pgx.Tx, id string) (*OrderRow, error) {
	return readOrder(ctx, tx, id, true, false)
}

// GetOrderWithShipment is GetOrder and the order's shipment (nil when none was quoted) in one round trip.
func GetOrderWithShipment(ctx context.Context, tx pgx.Tx, id string) (*OrderRow, *model.Shipment, error) {
	o, err := readOrder(ctx, tx, id, false, true)
	if err != nil {
		return nil, nil, err
	}
	return o, o.shipment, nil
}

const eventsOfSQL = `SELECT id, request_id, kind, actor, created_at FROM order_event WHERE request_id::text = ANY($1) ORDER BY created_at, id`

func readOrder(ctx context.Context, tx pgx.Tx, id string, lock, withShipment bool) (*OrderRow, error) {
	b := &pgx.Batch{}
	if lock {
		b.Queue(`SELECT 1 FROM request WHERE id = $1 FOR UPDATE`, id)
	}
	b.Queue(`SELECT `+orderCols+orderFrom+` WHERE r.id = $1`, id)
	b.Queue(eventsOfSQL, []string{id})
	if withShipment {
		queueShipment(b, id)
	}
	br := tx.SendBatch(ctx, b)
	defer br.Close()
	if lock {
		if _, err := br.Exec(); err != nil {
			return nil, err
		}
	}
	o, err := scanOrder(br.QueryRow())
	if err != nil {
		return nil, err
	}
	rows, err := br.Query()
	if err != nil {
		return nil, err
	}
	if err := attachEvents(rows, []*OrderRow{o}); err != nil {
		return nil, err
	}
	if withShipment {
		if o.shipment, err = readShipment(br); err != nil {
			return nil, err
		}
	}
	return o, br.Close()
}

// OrderByReference finds the order any of its checkout references belongs to.
func OrderByReference(ctx context.Context, tx pgx.Tx, reference string) (*OrderRow, error) {
	return scanOrder(tx.QueryRow(ctx, `SELECT `+orderCols+orderFrom+`
		WHERE r.id = (SELECT a.request_id FROM payment_attempt a WHERE a.reference = $1)`, reference))
}

func ListOrders(ctx context.Context, tx pgx.Tx, accountID, role string, offset, limit int) ([]*OrderRow, error) {
	col := "r.customer_account_id"
	if role == "designer" {
		col = "r.designer_account_id"
	}
	rows, err := tx.Query(ctx, `SELECT `+orderCols+orderFrom+` WHERE `+col+` = $1 ORDER BY r.created_at DESC, r.id OFFSET $2 LIMIT $3`,
		accountID, offset, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []*OrderRow
	for rows.Next() {
		o, err := scanOrder(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, o)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return out, loadEvents(ctx, tx, out)
}

func loadEvents(ctx context.Context, tx pgx.Tx, orders []*OrderRow) error {
	if len(orders) == 0 {
		return nil
	}
	ids := make([]string, len(orders))
	for i, o := range orders {
		ids[i] = o.ID
	}
	rows, err := tx.Query(ctx, eventsOfSQL, ids)
	if err != nil {
		return err
	}
	return attachEvents(rows, orders)
}

func attachEvents(rows pgx.Rows, orders []*OrderRow) error {
	byID := map[string]*OrderRow{}
	for _, o := range orders {
		byID[o.ID] = o
	}
	events, err := collect(rows, func(r pgx.Row) (*model.OrderEvent, error) {
		var e model.OrderEvent
		return &e, r.Scan(&e.ID, &e.RequestID, &e.Kind, &e.Actor, &e.CreatedAt)
	})
	for _, e := range events {
		byID[e.RequestID].Events = append(byID[e.RequestID].Events, e)
	}
	return err
}

type NewOrder struct {
	PostID            string
	PostCaption       string
	PostThumbKey      string
	CustomerAccountID string
	DesignerID        string
	DesignerAccountID string
	Notes             string
	Fabric            string
	Colour            string
	BudgetCents       *int64
	TargetDate        *string
	Delivery          model.Delivery
	Snapshot          model.SnapshotValues
	// Currency is ISO 4217: the quote, the budget and the payment are in it.
	Currency string
}

const postPricingSQL = `SELECT coalesce(p.currency, ''), coalesce(a.profile_location->>'country', '')
		FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.id = $1 AND d.kind = 'designer'`

// PostPricing is a post's own currency ("" when it has no price) and its
// designer's profile country ("" when none is named).
func PostPricing(ctx context.Context, tx pgx.Tx, postID string) (postCurrency, designerCountry string, err error) {
	err = tx.QueryRow(ctx, postPricingSQL, postID).Scan(&postCurrency, &designerCountry)
	return strings.TrimSpace(postCurrency), designerCountry, translate(err)
}

func InsertOrder(ctx context.Context, tx pgx.Tx, o NewOrder) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO request (`+insertOrderCols+`) VALUES (`+insertOrderVals+`) RETURNING id`, o.args()...).Scan(&id)
	return id, err
}

const (
	insertOrderCols = `post_id, post_caption, post_thumb_key, customer_account_id, designer_id,
				designer_account_id, notes, budget_cents, target_date, delivery, snapshot, currency, fabric, colour`
	insertOrderVals = `$1, $2, $3, $4, $5, $6, $7, $8, $9::date, $10, $11, $12, $13, $14`
)

func (o NewOrder) args() []any {
	return []any{o.PostID, o.PostCaption, o.PostThumbKey, o.CustomerAccountID, o.DesignerID, o.DesignerAccountID,
		o.Notes, o.BudgetCents, o.TargetDate, mustJSON(o.Delivery), mustJSON(o.Snapshot), o.Currency, o.Fabric, o.Colour}
}

// OpenOrders counts the customer's non-terminal orders, and whether one is
// for this post (flows/request.md: duplicate_request, 10 open at most).
func OpenOrders(ctx context.Context, tx pgx.Tx, customerID, postID string) (total int, forPost bool, err error) {
	err = tx.QueryRow(ctx, `SELECT count(*), coalesce(bool_or(post_id = $2), false) FROM request
		WHERE customer_account_id = $1 AND status IN ('requested', 'quoted', 'paid', 'in_progress', 'shipped', 'disputed')`,
		customerID, postID).Scan(&total, &forPost)
	return total, forPost, err
}

func CountOrdersToday(ctx context.Context, tx pgx.Tx, customerID string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM request WHERE customer_account_id = $1 AND created_at > now() - interval '1 day'`,
		customerID).Scan(&n)
	return n, err
}

// OrderChange is the column updates that go with a transition.
type OrderChange struct {
	QuoteCents    *int64
	DueAt         *time.Time
	Tracking      *string
	DeclineReason *string
	DisputeReason *string
	DisputeDetail *string
	// RefundCents is the part of a held payment a dispute settlement gives back.
	RefundCents *int64
}

// Transition moves an order and appends its event. The caller checked the
// edge (order-lifecycle.md §1). It returns the event id, which commerce
// uses as its idempotency reference.
func Transition(ctx context.Context, tx pgx.Tx, id, from, to, actor string, c OrderChange) (string, time.Time, error) {
	// The move and its event are one statement: an order that is no longer in from moves nothing and adds no event.
	var eventID string
	var at time.Time
	err := tx.QueryRow(ctx, `WITH moved AS (
			UPDATE request SET status = $3,
				quote_cents = coalesce($4, quote_cents), due_at = coalesce($5, due_at), tracking = coalesce($6, tracking),
				decline_reason = coalesce($7, decline_reason), dispute_reason = coalesce($8, dispute_reason),
				dispute_detail = coalesce($9, dispute_detail), refund_cents = coalesce($10, refund_cents),
				quoted_at = CASE WHEN $3 = 'quoted' THEN now() ELSE quoted_at END,
				shipped_at = CASE WHEN $3 = 'shipped' THEN now() ELSE shipped_at END,
				terminal_at = CASE WHEN $3 IN ('delivered', 'refunded', 'declined', 'cancelled') THEN now() ELSE terminal_at END
			WHERE id = $1 AND status = $2 RETURNING id
		)
		INSERT INTO order_event (request_id, kind, actor) SELECT id, $3, $11 FROM moved RETURNING id, created_at`,
		id, from, to, c.QuoteCents, c.DueAt, c.Tracking, c.DeclineReason, c.DisputeReason, c.DisputeDetail, c.RefundCents, actor).Scan(&eventID, &at)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", time.Time{}, ErrConflict
	}
	return eventID, at, err
}

// Requote replaces a quote without a transition (flows/designer.md §2). It leaves quoted_at alone: a requote does not restart the 7-day window.
func Requote(ctx context.Context, tx pgx.Tx, id string, quote int64, due time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE request SET quote_cents = $2, due_at = $3 WHERE id = $1 AND status = 'quoted'`, id, quote, due)
	return err
}

func AddOrderEvent(ctx context.Context, tx pgx.Tx, requestID, kind, actor string) (string, time.Time, error) {
	var id string
	var at time.Time
	err := tx.QueryRow(ctx, `INSERT INTO order_event (request_id, kind, actor) VALUES ($1, $2, $3) RETURNING id, created_at`,
		requestID, kind, actor).Scan(&id, &at)
	return id, at, err
}

func HasOrderEvent(ctx context.Context, tx pgx.Tx, requestID, kind string) (bool, error) {
	var on bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM order_event WHERE request_id = $1 AND kind = $2)`, requestID, kind).Scan(&on)
	return on, err
}

// ── Threads (order-lifecycle.md §5) ─────────────────────────────────────

type MessageRow struct {
	model.ThreadMessage
	MediaKey *string
	// AttachIDs and AttachKeys are the photos in order.
	AttachIDs  []string
	AttachKeys []string
	// AuthorAccountID is who wrote it, ThreadMessage.AuthorID being the designer's profile for a designer.
	AuthorAccountID string
}

func ListMessages(ctx context.Context, tx pgx.Tx, requestID string, offset, limit int, newestFirst bool) ([]MessageRow, error) {
	order := "t.created_at, t.id"
	if newestFirst {
		order = "t.created_at DESC, t.id DESC"
	}
	rows, err := tx.Query(ctx, `SELECT t.id, t.request_id,
			CASE WHEN t.author_is_staff THEN 'support' WHEN t.author_is_designer THEN r.designer_id::text ELSE t.author_account_id::text END,
			t.body, m.object_key, t.created_at, t.reply_to_id::text, t.author_account_id::text, t.author_is_staff,
			coalesce((SELECT array_agg(a.media_id::text ORDER BY a.position) FROM thread_message_attachment a WHERE a.message_id = t.id), '{}'),
			coalesce((SELECT array_agg(am.object_key ORDER BY a.position) FROM thread_message_attachment a JOIN media am ON am.id = a.media_id
				WHERE a.message_id = t.id), '{}')
		FROM thread_message t JOIN request r ON r.id = t.request_id LEFT JOIN media m ON m.id = t.media_id
		WHERE t.request_id = $1 ORDER BY `+order+` OFFSET $2 LIMIT $3`, requestID, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*MessageRow, error) {
		var m MessageRow
		return &m, r.Scan(&m.ID, &m.RequestID, &m.AuthorID, &m.Body, &m.MediaKey, &m.CreatedAt, &m.ReplyToID, &m.AuthorAccountID, &m.Staff, &m.AttachIDs, &m.AttachKeys)
	})
}

// NewThreadMessage is one message to add to an order's thread.
type NewThreadMessage struct {
	RequestID       string
	AuthorAccountID string
	ByDesigner      bool
	Body            string
	// MediaIDs are the photos in order; the first is thread_message.media_id.
	MediaIDs  []string
	ReplyToID *string
}

func InsertMessage(ctx context.Context, tx pgx.Tx, m NewThreadMessage) (string, time.Time, error) {
	var id string
	var at time.Time
	var first *string
	if len(m.MediaIDs) > 0 {
		first = &m.MediaIDs[0]
	}
	err := tx.QueryRow(ctx, `INSERT INTO thread_message (request_id, author_account_id, author_is_designer, body, media_id, reply_to_id)
		VALUES ($1, $2, $3, $4, $5, $6) RETURNING id, created_at`, m.RequestID, m.AuthorAccountID, m.ByDesigner, m.Body, first, m.ReplyToID).Scan(&id, &at)
	if err != nil {
		return "", time.Time{}, err
	}
	for i, media := range m.MediaIDs {
		if _, err := tx.Exec(ctx, `INSERT INTO thread_message_attachment (message_id, media_id, position) VALUES ($1, $2, $3)`, id, media, i); err != nil {
			return "", time.Time{}, err
		}
	}
	return id, at, nil
}

// PhotosInThreads counts how many of the media are already attached to a
// message of an order thread or of a conversation.
func PhotosInThreads(ctx context.Context, tx pgx.Tx, mediaIDs []string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT (SELECT count(*) FROM thread_message_attachment WHERE media_id::text = ANY($1))
		+ (SELECT count(*) FROM message_attachment WHERE media_id::text = ANY($1))`, mediaIDs).Scan(&n)
	return n, err
}

// ThreadQuoted is a message of an order thread as a reply quotes it.
type ThreadQuoted struct {
	ID              string
	AuthorAccountID string
	Body            string
	Photos          int
	// Staff marks support's message: AuthorAccountID is empty, never the staff member's account.
	Staff bool
}

// QuotedThreadMessages reads the messages of one order's thread that replies
// quote; an id that is not a message of that thread is absent.
func QuotedThreadMessages(ctx context.Context, tx pgx.Tx, requestID string, ids []string) (map[string]ThreadQuoted, error) {
	out := map[string]ThreadQuoted{}
	if len(ids) == 0 {
		return out, nil
	}
	rows, err := tx.Query(ctx, `SELECT t.id::text, CASE WHEN t.author_is_staff THEN '' ELSE t.author_account_id::text END, t.body,
			(SELECT count(*) FROM thread_message_attachment a WHERE a.message_id = t.id), t.author_is_staff
		FROM thread_message t WHERE t.request_id = $1 AND t.id::text = ANY($2)`, requestID, ids)
	if err != nil {
		return nil, err
	}
	list, err := collect(rows, func(r pgx.Row) (*ThreadQuoted, error) {
		var q ThreadQuoted
		return &q, r.Scan(&q.ID, &q.AuthorAccountID, &q.Body, &q.Photos, &q.Staff)
	})
	for _, q := range list {
		out[q.ID] = q
	}
	return out, err
}

// ── Sweeps (§6.7) ───────────────────────────────────────────────────────

// notSeeded keeps the sweeps off orders that involve a seeded account: their
// money is synthetic, so no refund, payout or reminder is ever sent for it.
const notSeeded = `NOT EXISTS (SELECT 1 FROM account a WHERE a.seed_set IS NOT NULL
	AND a.id IN (r.customer_account_id, r.designer_account_id))`

// DueOrders lists order ids in a status whose clock column is older than age.
func DueOrders(ctx context.Context, tx pgx.Tx, status, clock string, age time.Duration) ([]string, error) {
	col := map[string]string{"quoted_at": "r.quoted_at", "shipped_at": "r.shipped_at", "paid": "r.created_at",
		// The auto-release clock: a tracked delivery when there is one, else shipping.
		"release_clock": "coalesce(r.carrier_delivered_at, r.shipped_at)"}[clock]
	if status == "paid" {
		// Escrow timeout counts from the paid event.
		return ids(ctx, tx, `SELECT r.id::text FROM request r WHERE r.status = 'paid' AND `+notSeeded+`
			AND (SELECT max(e.created_at) FROM order_event e WHERE e.request_id = r.id AND e.kind = 'paid') < now() - make_interval(secs => $1)`,
			age.Seconds())
	}
	return ids(ctx, tx, `SELECT r.id::text FROM request r WHERE r.status = $1 AND `+notSeeded+` AND `+col+` < now() - make_interval(secs => $2)`, status, age.Seconds())
}

// OverdueOrders lists paid and in-progress orders whose due_at passed more than
// age ago (order-lifecycle.md §1: the due_at, due_at+7 and due_at+14 clocks).
func OverdueOrders(ctx context.Context, tx pgx.Tx, age time.Duration) ([]string, error) {
	return ids(ctx, tx, `SELECT r.id::text FROM request r WHERE r.status IN ('paid', 'in_progress') AND r.due_at IS NOT NULL AND `+notSeeded+`
		AND r.due_at < now() - make_interval(secs => $1) ORDER BY r.due_at`, age.Seconds())
}

// UnpaidDeliveries lists delivered orders whose payment is still held although
// the delivery is older than wait: the payout failed or never came back. An
// order is retried at most `tries` times, wait apart; one whose last answer was
// that the money is not available yet is retried until balanceFor after the
// delivery instead, through any outage on the way. Once staff close a failed
// payout they have settled it by hand, and only their own resend asks again.
func UnpaidDeliveries(ctx context.Context, tx pgx.Tx, wait time.Duration, tries int, balanceFor time.Duration) ([]string, error) {
	return ids(ctx, tx, `SELECT r.id::text FROM request r JOIN payment p ON p.request_id = r.id
		WHERE r.status = 'delivered' AND p.state = 'held' AND p.chargeback IS DISTINCT FROM 'open' AND p.chargeback IS DISTINCT FROM 'lost'
			AND `+notSeeded+` AND r.terminal_at < now() - make_interval(secs => $1)
			AND NOT EXISTS (SELECT 1 FROM order_event e WHERE e.request_id = r.id AND e.kind = 'payout_retry'
				AND e.created_at > now() - make_interval(secs => $1))
			AND ((SELECT count(*) FROM order_event e WHERE e.request_id = r.id AND e.kind = 'payout_retry') < $2
				OR (r.terminal_at > now() - make_interval(secs => $3) AND (SELECT o.reason FROM payment_outcome o
					WHERE o.request_id = r.id AND o.kind = 'payout_failed' ORDER BY o.created_at DESC LIMIT 1) IN ($4, 'provider_error')
					AND EXISTS (SELECT 1 FROM payment_outcome o WHERE o.request_id = r.id AND o.kind = 'payout_failed' AND o.reason = $4)))
			AND NOT `+settledByHand+`
		ORDER BY r.terminal_at LIMIT 50`, wait.Seconds(), tries, balanceFor.Seconds(), ReasonBalanceInsufficient)
}

// QueuePayout marks a delivered order's payment as waiting for the designer's
// payout account to be verified again; the first mark stands.
func QueuePayout(ctx context.Context, tx pgx.Tx, requestID string) error {
	_, err := tx.Exec(ctx, `UPDATE payment SET payout_queued_at = coalesce(payout_queued_at, now()) WHERE request_id = $1`, requestID)
	return err
}

// UnqueuePayout clears the mark once the payout is sent again.
func UnqueuePayout(ctx context.Context, tx pgx.Tx, requestID string) error {
	_, err := tx.Exec(ctx, `UPDATE payment SET payout_queued_at = NULL WHERE request_id = $1`, requestID)
	return err
}

// QueuedPayouts lists a designer's delivered orders whose payout was queued
// and is still held, under UnpaidDeliveries' limits (at most tries retries,
// wait apart). An open card dispute keeps its hold, and an order with a money
// outcome nobody has resolved waits for staff.
func QueuedPayouts(ctx context.Context, tx pgx.Tx, designerID string, wait time.Duration, tries int) ([]string, error) {
	return ids(ctx, tx, `SELECT r.id::text FROM request r JOIN payment p ON p.request_id = r.id
		WHERE r.designer_id = $1 AND r.status = 'delivered' AND p.state = 'held' AND p.payout_queued_at IS NOT NULL
			AND p.chargeback IS DISTINCT FROM 'open' AND p.chargeback IS DISTINCT FROM 'lost' AND `+notSeeded+`
			AND NOT EXISTS (SELECT 1 FROM order_event e WHERE e.request_id = r.id AND e.kind = 'payout_retry'
				AND e.created_at > now() - make_interval(secs => $2))
			AND (SELECT count(*) FROM order_event e WHERE e.request_id = r.id AND e.kind = 'payout_retry') < $3
			AND NOT EXISTS (SELECT 1 FROM payment_outcome o WHERE o.request_id = r.id AND o.resolved_at IS NULL
				AND (o.kind = ANY($4) OR o.attention IS NOT NULL))
		ORDER BY r.terminal_at`, designerID, wait.Seconds(), tries, MoneyNeedsAHuman)
}

// PruneWithdrawnSnapshots erases the measurement copy of every cancelled or
// declined order terminal for longer than age (flows/request.md §2), with
// the names of what it went without, which tell the buyer's list; the
// method and date it was measured stay.
func PruneWithdrawnSnapshots(ctx context.Context, tx pgx.Tx, age time.Duration) (int64, error) {
	tag, err := tx.Exec(ctx, `UPDATE request SET snapshot = jsonb_set(snapshot, '{measurements}', '[]') - 'missing'
		WHERE status IN ('cancelled', 'declined') AND terminal_at < now() - make_interval(secs => $1)
			AND coalesce(snapshot->'measurements', 'null') <> '[]'`, age.Seconds())
	return tag.RowsAffected(), err
}

// PruneThreads deletes messages of orders terminal for longer than age.
func PruneThreads(ctx context.Context, tx pgx.Tx, age time.Duration) (int64, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM thread_message t USING request r WHERE r.id = t.request_id
		AND r.terminal_at < now() - make_interval(secs => $1)`, age.Seconds())
	return tag.RowsAffected(), err
}

// DisputedOrders lists orders under dispute, longest waiting first, for support.
func DisputedOrders(ctx context.Context, tx pgx.Tx, offset, limit int) ([]model.StaffDispute, error) {
	rows, err := tx.Query(ctx, `SELECT r.id, r.order_number, ca.username, da.username,
			coalesce((SELECT e.actor FROM order_event e WHERE e.request_id = r.id AND e.kind = 'disputed' ORDER BY e.created_at DESC LIMIT 1), 'card issuer'),
			coalesce(r.dispute_reason, 'card_dispute'), r.dispute_detail, r.currency, coalesce(p.amount_cents, 0), coalesce(p.platform_fee_cents, 0),
			coalesce(p.state, ''), coalesce(p.chargeback, ''),
			coalesce((SELECT max(e.created_at) FROM order_event e WHERE e.request_id = r.id AND e.kind = 'disputed'), p.chargeback_at, r.created_at),
			r.post_caption, r.post_thumb_key, r.status
		FROM request r JOIN account ca ON ca.id = r.customer_account_id JOIN account da ON da.id = r.designer_account_id
		LEFT JOIN payment p ON p.request_id = r.id
		WHERE r.status = 'disputed' OR p.chargeback = 'open' ORDER BY 13, r.id OFFSET $1 LIMIT $2`, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.StaffDispute, error) {
		var d model.StaffDispute
		var thumb string
		err := r.Scan(&d.OrderID, &d.OrderNumber, &d.Customer, &d.Designer, &d.DisputedBy, &d.Reason, &d.Detail, &d.Currency,
			&d.AmountCents, &d.FeeCents, &d.PaymentState, &d.Chargeback, &d.OpenedAt, &d.PostCaption, &thumb, &d.OrderStatus)
		if thumb != "" {
			d.PostThumbKey = &thumb
		}
		return &d, err
	})
}

// RecordCarrierDelivery stores the moment a carrier reports the parcel
// delivered; it moves the auto-release clock for an order still shipped, and a
// later report never moves it earlier.
func RecordCarrierDelivery(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE request SET carrier_delivered_at = $2
		WHERE id = $1 AND status = 'shipped' AND (carrier_delivered_at IS NULL OR carrier_delivered_at > $2)`, id, at)
	return err
}

// ── Designer strikes (flows/designer.md §3) ─────────────────────────────

// StrikesBeforePause is how many uncleared strikes inside StrikeWindowDays pause a designer.
const (
	StrikesBeforePause = 3
	StrikeWindowDays   = 90
)

// RecordDesignerStrike stores a strike for the order, once, and returns the
// designer's uncleared strikes of the last 90 days.
func RecordDesignerStrike(ctx context.Context, tx pgx.Tx, designerID, requestID string) (int, error) {
	if _, err := tx.Exec(ctx, `INSERT INTO designer_strike (designer_id, request_id) VALUES ($1, $2) ON CONFLICT (request_id) DO NOTHING`,
		designerID, requestID); err != nil {
		return 0, err
	}
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM designer_strike WHERE designer_id = $1 AND cleared_at IS NULL
		AND created_at > now() - make_interval(days => $2)`, designerID, StrikeWindowDays).Scan(&n)
	return n, err
}

// PauseDesigner opens a pause unless one is open; it reports whether it opened one.
func PauseDesigner(ctx context.Context, tx pgx.Tx, designerID string) (bool, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO designer_pause (designer_id) VALUES ($1) ON CONFLICT DO NOTHING`, designerID)
	return tag.RowsAffected() == 1, err
}

// DesignerPausedAt is when the open pause began, nil when the designer is not paused.
func DesignerPausedAt(ctx context.Context, tx pgx.Tx, designerID string) (*time.Time, error) {
	var at *time.Time
	err := tx.QueryRow(ctx, `SELECT (SELECT paused_at FROM designer_pause WHERE designer_id = $1 AND cleared_at IS NULL)`, designerID).Scan(&at)
	return at, err
}

// DesignerPausedAtByAccount is DesignerPausedAt for the designer profile of an account.
func DesignerPausedAtByAccount(ctx context.Context, tx pgx.Tx, accountID string) (*time.Time, error) {
	var at *time.Time
	err := tx.QueryRow(ctx, designerPausedByAccountSQL, accountID).Scan(&at)
	return at, err
}

const designerPausedByAccountSQL = `SELECT (SELECT p.paused_at FROM designer_pause p JOIN designer_profile d ON d.id = p.designer_id
		WHERE d.account_id = $1 AND d.kind = 'designer' AND p.cleared_at IS NULL)`

// ClearDesignerStrikes lifts the open pause and clears the uncleared strikes of
// the designer with this username; it reports false when the designer is not paused.
func ClearDesignerStrikes(ctx context.Context, tx pgx.Tx, username, staffAccountID string) (bool, error) {
	var designerID string
	if err := tx.QueryRow(ctx, `SELECT d.id FROM designer_profile d JOIN account a ON a.id = d.account_id
		WHERE lower(a.username) = lower($1) AND d.kind = 'designer'`, username).Scan(&designerID); err != nil {
		return false, translate(err)
	}
	tag, err := tx.Exec(ctx, `UPDATE designer_pause SET cleared_at = now(), cleared_by = $2 WHERE designer_id = $1 AND cleared_at IS NULL`,
		designerID, staffAccountID)
	if err != nil || tag.RowsAffected() == 0 {
		return false, err
	}
	_, err = tx.Exec(ctx, `UPDATE designer_strike SET cleared_at = now() WHERE designer_id = $1 AND cleared_at IS NULL`, designerID)
	return true, err
}

// PausedDesigners lists the paused designers for staff, longest paused first.
func PausedDesigners(ctx context.Context, tx pgx.Tx, offset, limit int) ([]model.PausedDesigner, error) {
	rows, err := tx.Query(ctx, `SELECT a.username, d.display_name, p.paused_at,
			(SELECT count(*) FROM designer_strike s WHERE s.designer_id = d.id AND s.cleared_at IS NULL)
		FROM designer_pause p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.cleared_at IS NULL ORDER BY p.paused_at, p.id OFFSET $1 LIMIT $2`, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.PausedDesigner, error) {
		var d model.PausedDesigner
		return &d, r.Scan(&d.Username, &d.DisplayName, &d.PausedAt, &d.Strikes)
	})
}

// RequestFacts is what a request for a look is checked against, read in one round trip. A piece that failed to read
// carries its error beside it, and the pieces after it are not read: the caller checks them in the order they were
// read, so it meets the same refusal the reads would have given one by one.
type RequestFacts struct {
	Designer    *DesignerRow
	DesignerErr error
	Paused      *time.Time
	PausedErr   error
	// Session is the picked session, nil when the request names none.
	Session    *SessionRow
	SessionErr error
	// Values is what the customer's own vault holds (OrderValues), Template the measure list they fill.
	Values    []OrderValue
	Template  *string
	ValuesErr error
	// Open is the customer's open orders, ForPost whether one is for this post, and Today the orders made in the last day.
	Open, Today     int
	ForPost         bool
	CountErr        error
	Currency, Place string
	CurrencyErr     error
	Garment         *model.TryOnGarment
	GarmentErr      error
}

// OrderValue is one value of a buyer's vault. Typed says a person typed it, TypedSet that it came with a whole typed session (a correction in one is typed on purpose); Method is
// the session's estimator, HeightCM the height it was read with and Template the measure list a capture was read against.
type OrderValue struct {
	SessionID  string
	Name       string
	ValueCM    float64
	Typed      bool
	TypedSet   bool
	Method     string
	HeightCM   *float64
	Template   *string
	ToFloor    bool
	MeasuredAt time.Time
}

// orderValuesSQL is every value in vault $1's saved sessions, oldest first. A typed session files its rows as "pipeline" too, so its method
// says they were typed. Rows written together share a time: the later position stands.
const orderValuesSQL = `SELECT s.id, m.name, m.value_cm::float8, s.method = 'manual' OR m.source = 'manual_correction', s.method = 'manual' AND m.source = 'pipeline',
		s.method, s.template, s.input_height_cm::float8, m.to_floor, m.created_at
	FROM measurement m JOIN measurement_session s ON s.id = m.session_id
	WHERE s.customer_id = $1 AND s.status = 'complete'
	ORDER BY m.created_at, m.position, m.id`

func scanOrderValues(rows pgx.Rows) ([]OrderValue, error) {
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (OrderValue, error) {
		var v OrderValue
		err := r.Scan(&v.SessionID, &v.Name, &v.ValueCM, &v.Typed, &v.TypedSet, &v.Method, &v.Template, &v.HeightCM, &v.ToFloor, &v.MeasuredAt)
		return v, err
	})
}

// OrderValues is what an order placed now by the owner of vault customerID is made from, and the measure list they fill (nil when not chosen).
func OrderValues(ctx context.Context, tx pgx.Tx, customerID string) (values []OrderValue, template *string, err error) {
	rows, err := tx.Query(ctx, orderValuesSQL, customerID)
	if err != nil {
		return nil, nil, err
	}
	if values, err = scanOrderValues(rows); err != nil {
		return nil, nil, err
	}
	template, err = CustomerTemplate(ctx, tx, customerID)
	return values, template, err
}

// ReadRequestFacts reads, in the order a request checks them, the designer of the post, whether they are paused, the
// measurement session, the customer's open and recent orders, the post's pricing and the options of its garment.
func ReadRequestFacts(ctx context.Context, tx pgx.Tx, customerID, vaultID, designerID, sessionID, postID string) *RequestFacts {
	var f RequestFacts
	b := &pgx.Batch{}
	b.Queue(`SELECT `+designerCols+` FROM designer_profile d JOIN account a ON a.id = d.account_id
		WHERE d.id = $1 AND d.kind = 'designer'`, designerID)
	b.Queue(`SELECT (SELECT paused_at FROM designer_pause WHERE designer_id = $1 AND cleared_at IS NULL)`, designerID)
	if sessionID != "" {
		b.Queue(`SELECT `+sessionCols+` FROM measurement_session s WHERE s.id = $1`, sessionID)
		b.Queue(sessionMeasurementsSQL, []string{sessionID})
		b.Queue(sessionPosesSQL, []string{sessionID})
	}
	b.Queue(orderValuesSQL, vaultID)
	b.Queue(customerTemplateSQL, vaultID)
	b.Queue(`SELECT count(*), coalesce(bool_or(post_id = $2), false) FROM request
		WHERE customer_account_id = $1 AND status IN ('requested', 'quoted', 'paid', 'in_progress', 'shipped', 'disputed')`, customerID, postID)
	b.Queue(`SELECT count(*) FROM request WHERE customer_account_id = $1 AND created_at > now() - interval '1 day'`, customerID)
	b.Queue(postPricingSQL, postID)
	b.Queue(`SELECT title, fabrics, colours, fit_points, size_label, size_note FROM post_garment WHERE post_id = $1`, postID)
	br := tx.SendBatch(ctx, b)
	defer br.Close()

	if f.Designer, f.DesignerErr = scanDesigner(br.QueryRow()); f.DesignerErr != nil {
		return &f
	}
	if f.PausedErr = br.QueryRow().Scan(&f.Paused); f.PausedErr != nil {
		return &f
	}
	if sessionID != "" {
		if f.Session, f.SessionErr = scanSession(br.QueryRow()); f.SessionErr != nil {
			return &f
		}
		byID := map[string]*SessionRow{f.Session.ID: f.Session}
		f.Session.Measurements = []model.Measurement{}
		rows, err := br.Query()
		if err == nil {
			err = attachMeasurements(rows, byID)
		}
		if err == nil {
			if rows, err = br.Query(); err == nil {
				err = attachPoses(rows, byID)
			}
		}
		if f.SessionErr = err; err != nil {
			return &f
		}
	}
	rows, err := br.Query()
	if err == nil {
		f.Values, err = scanOrderValues(rows)
	}
	if err == nil {
		err = br.QueryRow().Scan(&f.Template)
	}
	if f.ValuesErr = err; err != nil {
		return &f
	}
	if f.CountErr = br.QueryRow().Scan(&f.Open, &f.ForPost); f.CountErr != nil {
		return &f
	}
	if f.CountErr = br.QueryRow().Scan(&f.Today); f.CountErr != nil {
		return &f
	}
	var own string
	if f.CurrencyErr = translate(br.QueryRow().Scan(&own, &f.Place)); f.CurrencyErr != nil {
		return &f
	}
	f.Currency = strings.TrimSpace(own)
	var g model.TryOnGarment
	var fabrics, colours, points []byte
	switch err := br.QueryRow().Scan(&g.Title, &fabrics, &colours, &points, &g.SizeLabel, &g.SizeNote); {
	case err == pgx.ErrNoRows:
	case err != nil:
		f.GarmentErr = err
	default:
		if f.GarmentErr = unmarshalAll(fabrics, &g.Fabrics, colours, &g.Colours, points, &g.FitPoints); f.GarmentErr == nil {
			f.Garment = &g
		}
	}
	return &f
}
