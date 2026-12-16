package repository

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

// ShipFrom is a designer's pickup address; nil when none is set.
func ShipFrom(ctx context.Context, tx pgx.Tx, designerID string) (*shipping.Address, error) {
	var raw []byte
	if err := tx.QueryRow(ctx, `SELECT ship_from FROM designer_profile WHERE id = $1`, designerID).Scan(&raw); err != nil {
		return nil, translate(err)
	}
	if raw == nil {
		return nil, nil
	}
	var a shipping.Address
	if err := json.Unmarshal(raw, &a); err != nil {
		return nil, err
	}
	return &a, nil
}

func SetShipFrom(ctx context.Context, tx pgx.Tx, accountID string, a shipping.Address) error {
	tag, err := tx.Exec(ctx, `UPDATE designer_profile SET ship_from = $2 WHERE account_id = $1`, accountID, mustJSON(a))
	if err == nil && tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return err
}

// UpdateDelivery replaces an order's delivery address.
func UpdateDelivery(ctx context.Context, tx pgx.Tx, requestID string, d model.Delivery) error {
	_, err := tx.Exec(ctx, `UPDATE request SET delivery = $2 WHERE id = $1`, requestID, mustJSON(d))
	return err
}

type shipmentCols struct {
	from, to, parcel, customs, rates, selected []byte
}

// GetShipment reads an order's shipment with its tracking events; nil when no
// quote was asked for. Both reads go out as one batch.
func GetShipment(ctx context.Context, tx pgx.Tx, requestID string) (*model.Shipment, error) {
	b := &pgx.Batch{}
	queueShipment(b, requestID)
	br := tx.SendBatch(ctx, b)
	defer br.Close()
	sh, err := readShipment(br)
	if err != nil {
		return nil, err
	}
	return sh, br.Close()
}

const shipmentSQL = `SELECT ship_from, ship_to, parcel, customs, rates, selected, international, currency, carrier, tracking_number, label_url, status,
			adapter, invoice_url, tracking_url, label_format, contents_type, incoterm
		FROM shipment WHERE request_id = $1`

const shipmentEventsSQL = `SELECT event_key, status, description, location, occurred_at FROM shipment_event
		WHERE request_id = $1 ORDER BY occurred_at, id`

// queueShipment queues the two reads of an order's shipment; readShipment takes their answers.
func queueShipment(b *pgx.Batch, requestID string) {
	b.Queue(shipmentSQL, requestID)
	b.Queue(shipmentEventsSQL, requestID)
}

func readShipment(br pgx.BatchResults) (*model.Shipment, error) {
	var c shipmentCols
	var sh model.Shipment
	err := br.QueryRow().
		Scan(&c.from, &c.to, &c.parcel, &c.customs, &c.rates, &c.selected, &sh.International, &sh.Currency, &sh.Carrier, &sh.TrackingNumber, &sh.LabelURL, &sh.Status,
			&sh.Adapter, &sh.InvoiceURL, &sh.TrackingURL, &sh.LabelFormat, &sh.ContentsType, &sh.Incoterm)
	rows, qerr := br.Query() // the events read is answered either way, so the batch stays in step
	if errors.Is(err, pgx.ErrNoRows) {
		if qerr == nil {
			rows.Close()
		}
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if qerr != nil {
		return nil, qerr
	}
	for raw, dst := range map[*[]byte]any{&c.from: &sh.ShipFrom, &c.to: &sh.ShipTo, &c.parcel: &sh.Parcel, &c.customs: &sh.Customs, &c.rates: &sh.Rates} {
		if err := json.Unmarshal(*raw, dst); err != nil {
			rows.Close()
			return nil, err
		}
	}
	if c.selected != nil {
		sh.Selected = new(shipping.Rate)
		if err := json.Unmarshal(c.selected, sh.Selected); err != nil {
			rows.Close()
			return nil, err
		}
	}
	sh.Events = []shipping.Event{}
	defer rows.Close()
	for rows.Next() {
		var e shipping.Event
		if err := rows.Scan(&e.Key, &e.Status, &e.Description, &e.Location, &e.OccurredAt); err != nil {
			return nil, err
		}
		e.OccurredAt = e.OccurredAt.UTC()
		sh.Events = append(sh.Events, e)
	}
	return &sh, rows.Err()
}

// QuoteShipment stores a fresh set of rates; a chosen rate is dropped, since
// it belongs to the rates it came from. Once a label exists the shipment is
// no longer quotable.
func QuoteShipment(ctx context.Context, tx pgx.Tx, requestID string, sh *model.Shipment) error {
	tag, err := tx.Exec(ctx, `INSERT INTO shipment (request_id, ship_from, ship_to, parcel, customs, international, currency, rates, contents_type, incoterm)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
		ON CONFLICT (request_id) DO UPDATE SET ship_from = EXCLUDED.ship_from, ship_to = EXCLUDED.ship_to, parcel = EXCLUDED.parcel,
			customs = EXCLUDED.customs, international = EXCLUDED.international, currency = EXCLUDED.currency, rates = EXCLUDED.rates,
			contents_type = EXCLUDED.contents_type, incoterm = EXCLUDED.incoterm, selected = NULL, status = 'quoted', updated_at = now()
		WHERE shipment.status IN ('quoted', 'selected')`,
		requestID, mustJSON(sh.ShipFrom), mustJSON(sh.ShipTo), mustJSON(sh.Parcel), mustJSON(sh.Customs), sh.International, sh.Currency, mustJSON(sh.Rates),
		sh.ContentsType, sh.Incoterm)
	if err == nil && tag.RowsAffected() == 0 {
		return ErrConflict
	}
	return err
}

func SelectRate(ctx context.Context, tx pgx.Tx, requestID string, r shipping.Rate) error {
	_, err := tx.Exec(ctx, `UPDATE shipment SET selected = $2, status = 'selected', updated_at = now()
		WHERE request_id = $1 AND status IN ('quoted', 'selected')`, requestID, mustJSON(r))
	return err
}

// SetParcel and SetCustoms record what the designer measured and declared.
func SetParcel(ctx context.Context, tx pgx.Tx, requestID string, p shipping.Parcel) error {
	_, err := tx.Exec(ctx, `UPDATE shipment SET parcel = $2, updated_at = now() WHERE request_id = $1 AND status IN ('quoted', 'selected', 'label_created')`, requestID, mustJSON(p))
	return err
}

func SetCustoms(ctx context.Context, tx pgx.Tx, requestID string, items []shipping.Item, contentsType, incoterm string) error {
	_, err := tx.Exec(ctx, `UPDATE shipment SET customs = $2, contents_type = coalesce($3, contents_type), incoterm = coalesce($4, incoterm), updated_at = now()
		WHERE request_id = $1 AND status IN ('quoted', 'selected', 'label_created')`, requestID, mustJSON(items), nullIfEmpty(contentsType), nullIfEmpty(incoterm))
	return err
}

// RecordLabel stores the bought label and moves the shipment to label_created.
func RecordLabel(ctx context.Context, tx pgx.Tx, requestID string, l shipping.Label) error {
	tag, err := tx.Exec(ctx, `UPDATE shipment SET carrier = $2, carrier_ref = $3, tracking_number = $4, label_url = $5, label_cents = $6,
		adapter = $7, invoice_url = $8, tracking_url = $9, label_format = $10,
		status = 'label_created', labelled_at = now(), updated_at = now() WHERE request_id = $1 AND status = 'selected'`,
		requestID, l.Carrier, l.CarrierRef, l.TrackingNumber, l.LabelURL, l.CostCents,
		nullIfEmpty(l.Adapter), nullIfEmpty(l.InvoiceURL), nullIfEmpty(l.TrackingURL), nullIfEmpty(l.LabelFormat))
	if err != nil {
		return err
	}
	if tag.RowsAffected() != 1 {
		// Not saved by this call. Another call may have saved it already; any other case is an error, and the
		// intent keeps its copy, which may be the only one of a bought label.
		var holds bool
		if err := tx.QueryRow(ctx, `SELECT coalesce(tracking_number IS NOT NULL, false) FROM shipment WHERE request_id = $1`, requestID).Scan(&holds); err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return err
		}
		if !holds {
			return ErrConflict
		}
	}
	// The shipment holds the label now (checked in this transaction; no CHECK can look across tables): the
	// intent keeps only that the purchase was made.
	_, err = tx.Exec(ctx, `UPDATE shipment_label_intent SET state = 'bought', label = NULL, tried = '{}', updated_at = now() WHERE request_id = $1`, requestID)
	return err
}

// AddShipmentEvents stores new tracking events (a repeated event key is
// skipped) and returns the shipment's status after them: the newest event's,
// never moving back from delivered. changed says the status moved.
func AddShipmentEvents(ctx context.Context, tx pgx.Tx, requestID string, events []shipping.Event) (status string, changed bool, err error) {
	for _, e := range events {
		if _, err := tx.Exec(ctx, `INSERT INTO shipment_event (request_id, event_key, status, description, location, occurred_at)
			VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (request_id, event_key) DO NOTHING`,
			requestID, e.Key, e.Status, e.Description, e.Location, e.OccurredAt); err != nil {
			return "", false, err
		}
	}
	var current string
	var newest *string
	if err := tx.QueryRow(ctx, `SELECT s.status, (SELECT e.status FROM shipment_event e WHERE e.request_id = s.request_id ORDER BY e.occurred_at DESC, e.id DESC LIMIT 1)
		FROM shipment s WHERE s.request_id = $1 FOR UPDATE`, requestID).Scan(&current, &newest); err != nil {
		return "", false, translate(err)
	}
	if newest == nil || current == shipping.StatusDelivered || *newest == current {
		return current, false, nil
	}
	if _, err := tx.Exec(ctx, `UPDATE shipment SET status = $2, updated_at = now() WHERE request_id = $1`, requestID, *newest); err != nil {
		return "", false, err
	}
	return *newest, true, nil
}

// RequestByTracking finds the order a tracking number was bought for.
func RequestByTracking(ctx context.Context, tx pgx.Tx, tracking string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT request_id FROM shipment WHERE tracking_number = $1`, tracking).Scan(&id)
	return id, translate(err)
}

// TrackedShipment is one open shipment the poller asks the carrier about.
type TrackedShipment struct {
	RequestID, Tracking, CarrierRef, Adapter string
}

// OpenShipments lists shipments still travelling that nothing touched for
// olderThan, the one polled longest ago first, so a batch never favours the
// same shipments. A shipment issued before the adapter was kept has its carrier's name as the adapter.
func OpenShipments(ctx context.Context, tx pgx.Tx, limit int, olderThan time.Duration) ([]TrackedShipment, error) {
	rows, err := tx.Query(ctx, `SELECT request_id, tracking_number, coalesce(carrier_ref, ''), coalesce(adapter, carrier, '') FROM shipment
		WHERE status IN ('label_created', 'in_transit', 'out_for_delivery', 'exception') AND tracking_number IS NOT NULL
			AND greatest(updated_at, polled_at) < now() - make_interval(secs => $2) ORDER BY coalesce(polled_at, updated_at), request_id LIMIT $1`, limit, olderThan.Seconds())
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []TrackedShipment
	for rows.Next() {
		var t TrackedShipment
		if err := rows.Scan(&t.RequestID, &t.Tracking, &t.CarrierRef, &t.Adapter); err != nil {
			return nil, err
		}
		out = append(out, t)
	}
	return out, rows.Err()
}

// TouchShipment marks a poll so the same shipment is not asked again at once.
func TouchShipment(ctx context.Context, tx pgx.Tx, requestID string) error {
	_, err := tx.Exec(ctx, `UPDATE shipment SET polled_at = now() WHERE request_id = $1`, requestID)
	return err
}

// SetPaymentShipping records the shipping inside a checkout, on the attempt
// and on the pending payment.
func SetPaymentShipping(ctx context.Context, tx pgx.Tx, requestID, reference string, cents, insurance int64) error {
	if _, err := tx.Exec(ctx, `UPDATE payment_attempt SET shipping_cents = $2, insurance_cents = $3 WHERE reference = $1`, reference, cents, insurance); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `UPDATE payment SET shipping_cents = $2, insurance_cents = $3 WHERE request_id = $1 AND state = 'pending'`, requestID, cents, insurance)
	return err
}

// PaymentAttemptShipping is the shipping, and the insurance inside it, of the
// checkout a reference started.
func PaymentAttemptShipping(ctx context.Context, tx pgx.Tx, reference string) (shipping, insurance int64, err error) {
	err = tx.QueryRow(ctx, `SELECT shipping_cents, insurance_cents FROM payment_attempt WHERE reference = $1`, reference).Scan(&shipping, &insurance)
	return shipping, insurance, translate(err)
}

// ShipFromOfOrder reads the pickup address of an order's designer; the shopper
// asking for a quote cannot read the designer's profile themselves.
func ShipFromOfOrder(ctx context.Context, tx pgx.Tx, requestID string) (*shipping.Address, error) {
	var raw []byte
	if err := tx.QueryRow(ctx, `SELECT d.ship_from FROM request r JOIN designer_profile d ON d.id = r.designer_id WHERE r.id = $1`, requestID).Scan(&raw); err != nil {
		return nil, translate(err)
	}
	if raw == nil {
		return nil, nil
	}
	var a shipping.Address
	return &a, json.Unmarshal(raw, &a)
}

// ResetShipment drops a quote that no longer fits the order; a shipment with
// a label stays.
func ResetShipment(ctx context.Context, tx pgx.Tx, requestID string) error {
	_, err := tx.Exec(ctx, `DELETE FROM shipment WHERE request_id = $1 AND status IN ('quoted', 'selected')`, requestID)
	return err
}

// MarkPaymentAbandoned records that the provider reported the order's current
// checkout failed or expired, which releases the hold it put on the rate and
// the address. A superseded reference changes nothing.
func MarkPaymentAbandoned(ctx context.Context, tx pgx.Tx, reference string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE payment SET abandoned_at = now() WHERE reference = $1 AND state = 'pending' AND abandoned_at IS NULL`, reference)
	return tag.RowsAffected() > 0, err
}

var varianceNamespace = uuid.MustParse("5b0e2d1c-7a43-4f9e-8c16-2d9a64b1f0e7")

// BookShippingVariance books what a label cost beyond (or under) the rate the
// shopper paid: shipping_payable owes the carrier the actual price, and
// shipping_variance carries the platform's cost. Once per order.
func BookShippingVariance(ctx context.Context, tx pgx.Tx, requestID, currency string, variance int64) error {
	if variance == 0 {
		return nil
	}
	outcome := uuid.NewSHA1(varianceNamespace, []byte(requestID)).String()
	payload, _ := json.Marshal(map[string]any{"variance_cents": variance, "currency": currency})
	inserted, err := RecordOutcome(ctx, tx, outcome, "shipping_variance", &requestID, nil, nil, payload)
	if err != nil || !inserted {
		return err
	}
	return AppendLedger(ctx, tx, outcome, requestID, currency, []LedgerLine{
		{Account: "shipping_payable", Amount: variance}, {Account: "shipping_variance", Amount: -variance}})
}

// ShippingVariance is one order's label cost against the rate paid.
type ShippingVariance struct {
	RequestID   string    `json:"request_id"`
	OrderNumber string    `json:"order_number"`
	Currency    string    `json:"currency"`
	PaidCents   int64     `json:"paid_cents"`
	LabelCents  int64     `json:"label_cents"`
	Variance    int64     `json:"variance_cents"`
	At          time.Time `json:"at"`
}

// ShippingVariances lists labels bought in [from, to) whose cost differed
// from the shipping paid, newest first.
func ShippingVariances(ctx context.Context, tx pgx.Tx, from, to time.Time, limit int) ([]ShippingVariance, error) {
	rows, err := tx.Query(ctx, `SELECT r.id, r.order_number, s.currency, p.shipping_cents, s.label_cents, s.label_cents - p.shipping_cents, s.labelled_at
		FROM shipment s JOIN request r ON r.id = s.request_id JOIN payment p ON p.request_id = r.id
		WHERE s.label_cents IS NOT NULL AND s.label_cents <> p.shipping_cents AND s.labelled_at >= $1 AND s.labelled_at < $2
		ORDER BY s.labelled_at DESC LIMIT $3`, from, to, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []ShippingVariance{}
	for rows.Next() {
		var v ShippingVariance
		if err := rows.Scan(&v.RequestID, &v.OrderNumber, &v.Currency, &v.PaidCents, &v.LabelCents, &v.Variance, &v.At); err != nil {
			return nil, err
		}
		out = append(out, v)
	}
	return out, rows.Err()
}

// RotatePaymentReference gives a pending payment a fresh reference no checkout
// uses, so a checkout opened under the old one can no longer settle the order:
// its late charge reads as a stale reference and goes to a human to refund.
// The payment is marked abandoned, not refreshed: no checkout is open under
// the new reference, so it must not hold the order for another hold period.
func RotatePaymentReference(ctx context.Context, tx pgx.Tx, requestID string) error {
	buf := make([]byte, 6)
	if _, err := rand.Read(buf); err != nil {
		return err
	}
	ref := "apr_" + strings.ReplaceAll(requestID, "-", "") + "_r" + hex.EncodeToString(buf)
	_, err := tx.Exec(ctx, `UPDATE payment SET reference = $2, last_verification_at = NULL, abandoned_at = now()
		WHERE request_id = $1 AND state = 'pending'`, requestID, ref)
	return err
}

// SetAttemptFingerprint records what a checkout was started for.
func SetAttemptFingerprint(ctx context.Context, tx pgx.Tx, reference, fingerprint string) error {
	_, err := tx.Exec(ctx, `UPDATE payment_attempt SET fingerprint = $2 WHERE reference = $1`, reference, fingerprint)
	return err
}

// AttemptFingerprint is what a checkout was started for; empty for one started
// before checkouts were fingerprinted.
func AttemptFingerprint(ctx context.Context, tx pgx.Tx, reference string) (string, error) {
	var fp *string
	err := tx.QueryRow(ctx, `SELECT fingerprint FROM payment_attempt WHERE reference = $1`, reference).Scan(&fp)
	if fp == nil {
		return "", translate(err)
	}
	return *fp, translate(err)
}

// InvalidateRates drops the quoted rates and the shopper's choice: what they
// were priced for (the parcel, the declared value to insure) has changed.
func InvalidateRates(ctx context.Context, tx pgx.Tx, requestID string) error {
	_, err := tx.Exec(ctx, `UPDATE shipment SET rates = '[]', selected = NULL, status = 'quoted', updated_at = now()
		WHERE request_id = $1 AND status IN ('quoted', 'selected')`, requestID)
	return err
}

// LabelIntent is the written-down purchase of one order's label.
type LabelIntent struct {
	RequestID, Key, Adapter, RateID, State string
	Tried                                  []string
	Label                                  *shipping.Label
	Attempts                               int
	// Stale says a pending intent was claimed longer ago than the lease: its try is presumed dead.
	Stale bool
}

const labelIntentCols = `request_id, idempotency_key, adapter, rate_id, state, tried, label, attempts, claimed_at < now() - make_interval(secs => $2)`

func scanIntent(row pgx.Row) (*LabelIntent, error) {
	var in LabelIntent
	var raw []byte
	if err := row.Scan(&in.RequestID, &in.Key, &in.Adapter, &in.RateID, &in.State, &in.Tried, &raw, &in.Attempts, &in.Stale); err != nil {
		return nil, translate(err)
	}
	if raw != nil {
		in.Label = new(shipping.Label)
		if err := json.Unmarshal(raw, in.Label); err != nil {
			return nil, err
		}
	}
	return &in, nil
}

// ClaimLabelIntent writes the purchase down before the carrier is asked. claimed says this caller may buy: it
// wrote the intent, or took over one that failed with a confirmed no-purchase. Otherwise the intent is another
// try's, pending or bought, and the caller reads what that try did.
func ClaimLabelIntent(ctx context.Context, tx pgx.Tx, requestID, key, adapter, rateID string, lease time.Duration) (*LabelIntent, bool, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO shipment_label_intent (request_id, idempotency_key, adapter, rate_id, state)
		VALUES ($1, $2, $3, $4, 'pending') ON CONFLICT (request_id) DO NOTHING`, requestID, key, adapter, rateID)
	if err != nil {
		return nil, false, err
	}
	claimed := tag.RowsAffected() == 1
	in, err := scanIntent(tx.QueryRow(ctx, `SELECT `+labelIntentCols+` FROM shipment_label_intent WHERE request_id = $1 FOR UPDATE`, requestID, lease.Seconds()))
	if err != nil {
		return nil, false, err
	}
	if !claimed && in.State == "failed" {
		if _, err := tx.Exec(ctx, `UPDATE shipment_label_intent SET state = 'pending', adapter = $2, rate_id = $3, attempts = attempts + 1, claimed_at = now(), updated_at = now() WHERE request_id = $1`,
			requestID, adapter, rateID); err != nil {
			return nil, false, err
		}
		in.State, in.Adapter, in.RateID, in.Stale, claimed = "pending", adapter, rateID, false, true
	}
	return in, claimed, nil
}

// ReclaimLabelIntent takes over a pending intent whose try is presumed dead; only one caller gets it.
func ReclaimLabelIntent(ctx context.Context, tx pgx.Tx, requestID string, lease time.Duration) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE shipment_label_intent SET attempts = attempts + 1, claimed_at = now(), updated_at = now()
		WHERE request_id = $1 AND state = 'pending' AND claimed_at < now() - make_interval(secs => $2)`, requestID, lease.Seconds())
	return tag.RowsAffected() == 1, err
}

// AddTriedDraft keeps the carrier's id of a draft a try bought from.
func AddTriedDraft(ctx context.Context, tx pgx.Tx, requestID, ref string) error {
	_, err := tx.Exec(ctx, `UPDATE shipment_label_intent SET tried = array_append(tried, $2), updated_at = now() WHERE request_id = $1 AND NOT ($2 = ANY(tried))`, requestID, ref)
	return err
}

// MarkLabelBought keeps the label the carrier issued, before it is recorded on the shipment.
func MarkLabelBought(ctx context.Context, tx pgx.Tx, requestID string, l shipping.Label) error {
	_, err := tx.Exec(ctx, `UPDATE shipment_label_intent SET state = 'bought', label = $2, updated_at = now() WHERE request_id = $1 AND state <> 'bought'`, requestID, mustJSON(l))
	return err
}

// MarkLabelFailed records a purchase the carrier confirmed it never made, so a later try may buy.
func MarkLabelFailed(ctx context.Context, tx pgx.Tx, requestID string) error {
	_, err := tx.Exec(ctx, `UPDATE shipment_label_intent SET state = 'failed', updated_at = now() WHERE request_id = $1 AND state = 'pending'`, requestID)
	return err
}

// AccountEmail is the email an account signed up with; empty when it has none.
func AccountEmail(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	var e string
	err := tx.QueryRow(ctx, `SELECT coalesce(email, '') FROM account WHERE id = $1`, accountID).Scan(&e)
	return e, translate(err)
}
